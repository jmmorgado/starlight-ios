#!/usr/bin/env python3
"""Fills in the App Store page of Starlight from appstore/ through the App Store Connect API.

  appstore_publish.py <key id> <issuer id> <.p8> <version> <submit: true|false> [build number]

With a build number (a deploy), waits up to 30 minutes for that build to finish processing and attaches it;
without one, attaches the newest processed build of the version. What's New (appstore/whats-new.txt) is only
sent once a version is live on the App Store: Apple refuses it on an app's first version.

Draft (submit false): texts, categories, age rating, price, screenshots, the version number and its build, for
each platform in metadata.json (iPhone and iPad, and Apple TV: one app, universal purchase).
Submit (true): the same, then sends the version to App Review. The workflow only allows that from starlight.
Each step says what it did; a step the API refuses is reported and the others still run, except the build
and the submission, which stop the run. Prints no secrets.
"""
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
KEY_ID, ISSUER_ID, KEY_PATH, VERSION, SUBMIT = sys.argv[1:6]
BUILD = sys.argv[6].strip() if len(sys.argv) > 6 else ""
SUBMIT = SUBMIT == "true"
ROOT = os.getcwd()
META = json.load(open(os.path.join(ROOT, "appstore/metadata.json")))
problems = []


def text(name):
    with open(os.path.join(ROOT, "appstore", name), encoding="utf-8") as f:
        return f.read().strip()


_token = {"value": None, "at": 0}


def auth():
    if time.time() - _token["at"] > 900:
        with open(KEY_PATH) as f:
            key = f.read()
        now = int(time.time())
        _token["value"] = jwt.encode({"iss": ISSUER_ID, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                                     key, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
        _token["at"] = time.time()
    return _token["value"]


class ApiError(Exception):
    pass


def call(method, path, body=None):
    url = path if path.startswith("https://") else f"{API}{path}"
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method,
                                     headers={"Authorization": f"Bearer {auth()}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        try:
            errors = json.loads(detail).get("errors", [])
            parts = []
            for e in errors:
                parts.append(f"{e.get('title')}: {e.get('detail')}")
                for group in (e.get("meta") or {}).get("associatedErrors", {}).values():
                    for inner in group:
                        parts.append(f"    · {inner.get('code')}: {inner.get('detail') or inner.get('title')}")
            detail = "\n".join(parts) or detail
        except ValueError:
            pass
        raise ApiError(f"{method} {path.split('?')[0]} → {error.code} {detail}")


def step(name, function):
    try:
        function()
        print(f"✓ {name}")
    except ApiError as error:
        problems.append(f"{name}: {error}")
        print(f"✗ {name}: {error}")


# The app
query = urllib.parse.urlencode({"filter[bundleId]": META["bundleId"]})
apps = [a for a in call("GET", f"/apps?{query}")["data"] if a["attributes"]["bundleId"] == META["bundleId"]]
if not apps:
    sys.exit(f"No app with the bundle ID {META['bundleId']}")
app = apps[0]
APP_ID = app["id"]
print(f"App: {app['attributes']['name']} ({META['bundleId']}), primary language {app['attributes'].get('primaryLocale')}")

# App information (the one still editable)
infos = call("GET", f"/apps/{APP_ID}/appInfos")["data"]
editable = [i for i in infos if i["attributes"].get("appStoreState") in
            ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW", None)
            or i["attributes"].get("state") in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED")]
info = (editable or infos)[0]
INFO_ID = info["id"]


def categories():
    call("PATCH", f"/appInfos/{INFO_ID}", {"data": {"type": "appInfos", "id": INFO_ID, "relationships": {
        "primaryCategory": {"data": {"type": "appCategories", "id": META["primaryCategory"]}},
        "secondaryCategory": {"data": {"type": "appCategories", "id": META["secondaryCategory"]}}}}})


def info_localization():
    localizations = call("GET", f"/appInfos/{INFO_ID}/appInfoLocalizations")["data"]
    attributes = {"name": META["name"], "subtitle": META["subtitle"], "privacyPolicyUrl": META["privacyPolicyUrl"]}
    # The Apple TV can't open a web page: its privacy policy is the text itself (appstore/privacy-policy.txt)
    if "TV_OS" in META.get("platforms", {}):
        attributes["privacyPolicyText"] = text("privacy-policy.txt")
    mine = [l for l in localizations if l["attributes"]["locale"] == META["locale"]]
    if mine:
        call("PATCH", f"/appInfoLocalizations/{mine[0]['id']}",
             {"data": {"type": "appInfoLocalizations", "id": mine[0]["id"], "attributes": attributes}})
    else:
        call("POST", "/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
             "attributes": {"locale": META["locale"], **attributes},
             "relationships": {"appInfo": {"data": {"type": "appInfos", "id": INFO_ID}}}}})


def age_rating():
    # Every question answered "none" / "no": a streaming client with no content of its own (4+)
    declaration = call("GET", f"/appInfos/{INFO_ID}/ageRatingDeclaration")["data"]
    current = declaration["attributes"]
    answers = {}
    for key, value in current.items():
        if key in ("kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
                   "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"):
            continue
        if isinstance(value, bool) or key.startswith("is") or key in ("gambling", "unrestrictedWebAccess",
                                                                        "lootBox", "messagingAndChat", "parentalControls",
                                                                        "userGeneratedContent", "advertising",
                                                                        "ageAssurance", "healthOrWellnessTopics"):
            answers[key] = False
        else:
            answers[key] = "NONE"
    # New questions appear over time: the API names any answer of the wrong type, so fix those and try again
    import re
    for _ in range(8):
        try:
            call("PATCH", f"/ageRatingDeclarations/{declaration['id']}",
                 {"data": {"type": "ageRatingDeclarations", "id": declaration["id"], "attributes": answers}})
            return
        except ApiError as error:
            wrong = re.findall(r"attribute '(\w+)'\. Expected a (BOOLEAN|STRING)", str(error))
            unsettable = re.findall(r"attribute '(\w+)' cannot be set", str(error))
            if not wrong and not unsettable:
                raise
            for key in unsettable:
                answers.pop(key, None)
            for key, kind in wrong:
                answers[key] = False if kind == "BOOLEAN" else "NONE"
    raise ApiError("age rating questions kept changing")


def price():
    """The price in the base territory; Apple works out the other countries from it."""
    territory, amount = META["priceTerritory"], float(META["price"])
    query = urllib.parse.urlencode({"filter[territory]": territory, "limit": "200"})
    path = f"/apps/{APP_ID}/appPricePoints?{query}"
    match = None
    while path and not match:
        page = call("GET", path)
        match = next((p for p in page["data"] if float(p["attributes"].get("customerPrice") or 0) == amount), None)
        path = page.get("links", {}).get("next")
    if not match:
        raise ApiError(f"no price point of {META['price']} in {territory}")
    call("POST", "/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": APP_ID}},
            "baseTerritory": {"data": {"type": "territories", "id": territory}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${price}"}]}}},
        "included": [{"type": "appPrices", "id": "${price}",
                      "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": match["id"]}}}}]})


step("Categories: Games, Entertainment", categories)
step(f"Name, subtitle and privacy policy ({META['locale']})", info_localization)
step("Age rating: 4+ (no objectionable content)", age_rating)
step(f"Price: {META['price']} in {META['priceTerritory']}", price)

LIVE_STATES = ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION", "REMOVED_FROM_SALE",
               "DEVELOPER_REMOVED_FROM_SALE", "PENDING_DEVELOPER_RELEASE", "PROCESSING_FOR_DISTRIBUTION")
OPEN_STATES = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY",
               "READY_FOR_REVIEW")
PLATFORM_NAMES = {"IOS": "iPhone and iPad", "TV_OS": "Apple TV"}


def upload_screenshots(localization_id, display_type, folder):
    files = sorted(f for f in os.listdir(os.path.join(ROOT, folder)) if f.lower().endswith(".png"))
    sets = call("GET", f"/appStoreVersionLocalizations/{localization_id}/appScreenshotSets?limit=50")["data"]
    target = [s for s in sets if s["attributes"]["screenshotDisplayType"] == display_type]
    if target:
        set_id = target[0]["id"]
        for old in call("GET", f"/appScreenshotSets/{set_id}/appScreenshots?limit=50")["data"]:
            call("DELETE", f"/appScreenshots/{old['id']}")
    else:
        set_id = call("POST", "/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                      "attributes": {"screenshotDisplayType": display_type},
                      "relationships": {"appStoreVersionLocalization": {"data": {
                          "type": "appStoreVersionLocalizations", "id": localization_id}}}}})["data"]["id"]
    ids = []
    for name in files:
        path = os.path.join(ROOT, folder, name)
        data = open(path, "rb").read()
        shot = call("POST", "/appScreenshots", {"data": {"type": "appScreenshots",
                    "attributes": {"fileName": name, "fileSize": len(data)},
                    "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
        for operation in shot["attributes"]["uploadOperations"]:
            chunk = data[operation["offset"]:operation["offset"] + operation["length"]]
            headers = {h["name"]: h["value"] for h in operation.get("requestHeaders", [])}
            request = urllib.request.Request(operation["url"], data=chunk, method=operation["method"], headers=headers)
            with urllib.request.urlopen(request) as response:
                response.read()
        call("PATCH", f"/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
             "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        ids.append(shot["id"])
    call("PATCH", f"/appScreenshotSets/{set_id}/relationships/appScreenshots",
         {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
    print(f"  {display_type}: {len(ids)} screenshots")


def platform_page(platform, screenshots):
    """One platform's App Store version (iPhone and iPad, or Apple TV): version, copyright, texts, screenshots
    and build. Returns the version's id and its localization's id."""
    print(f"\n— {PLATFORM_NAMES.get(platform, platform)} ({platform})")
    versions = call("GET", f"/apps/{APP_ID}/appStoreVersions?filter[platform]={platform}&limit=50")["data"]
    draft = [v for v in versions if (v["attributes"].get("appStoreState") or v["attributes"].get("appVersionState"))
             in OPEN_STATES]
    if draft:
        version = draft[0]
        if version["attributes"]["versionString"] != VERSION:
            call("PATCH", f"/appStoreVersions/{version['id']}", {"data": {"type": "appStoreVersions",
                 "id": version["id"], "attributes": {"versionString": VERSION}}})
    else:
        version = call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
                       "attributes": {"platform": platform, "versionString": VERSION},
                       "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
    version_id = version["id"]
    print(f"✓ App Store version {VERSION}")
    has_live = any((v["attributes"].get("appStoreState") or v["attributes"].get("appVersionState")) in LIVE_STATES
                   for v in versions if v["id"] != version_id)

    step("Copyright", lambda: call("PATCH", f"/appStoreVersions/{version_id}", {"data": {
        "type": "appStoreVersions", "id": version_id, "attributes": {"copyright": META["copyright"]}}}))

    localizations = call("GET", f"/appStoreVersions/{version_id}/appStoreVersionLocalizations")["data"]
    mine = [l for l in localizations if l["attributes"]["locale"] == META["locale"]]
    attributes = {"description": text("description.txt"), "keywords": META["keywords"],
                  "promotionalText": text("promotional-text.txt"), "supportUrl": META["supportUrl"],
                  "marketingUrl": META["marketingUrl"]}
    if has_live and os.path.exists(os.path.join(ROOT, "appstore", "whats-new.txt")):
        attributes["whatsNew"] = text("whats-new.txt")
    else:
        print("  What's New skipped: no version is live on the App Store yet")
    if mine:
        localization_id = mine[0]["id"]
        step("Description, keywords, promotional text, URLs", lambda: call(
            "PATCH", f"/appStoreVersionLocalizations/{localization_id}",
            {"data": {"type": "appStoreVersionLocalizations", "id": localization_id, "attributes": attributes}}))
    else:
        localization_id = call("POST", "/appStoreVersionLocalizations", {"data": {
            "type": "appStoreVersionLocalizations", "attributes": {"locale": META["locale"], **attributes},
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}})["data"]["id"]
        print("✓ Description, keywords, promotional text, URLs")

    for display_type, folder in screenshots.items():
        step(f"Screenshots {display_type}", lambda d=display_type, f=folder: upload_screenshots(localization_id, d, f))

    # The build: with a build number, that build (waiting for processing); otherwise the newest processed one.
    # iPhone/iPad and Apple TV builds share the version and build number
    def find_build():
        filters = {"filter[app]": APP_ID, "filter[preReleaseVersion.version]": VERSION,
                   "filter[preReleaseVersion.platform]": platform, "sort": "-uploadedDate", "limit": "1"}
        if BUILD:
            filters["filter[version]"] = BUILD
        else:
            filters["filter[processingState]"] = "VALID"
        found = call("GET", f"/builds?{urllib.parse.urlencode(filters)}")["data"]
        return found[0] if found else None

    build = find_build()
    for _ in range(60 if BUILD else 0):
        state = build["attributes"].get("processingState") if build else None
        if state == "VALID":
            break
        if state in ("FAILED", "INVALID"):
            sys.exit(f"Build {VERSION} ({BUILD}) for {platform} failed processing in App Store Connect")
        print(f"  waiting for build {VERSION} ({BUILD}) to finish processing ({state or 'not there yet'})…")
        time.sleep(30)
        build = find_build()
    if not build or build["attributes"].get("processingState") != "VALID":
        sys.exit(f"No processed {platform} build {VERSION}{f' ({BUILD})' if BUILD else ''} in TestFlight yet: "
                 "deploy it to starlight (or wait for processing) and run again")
    call("PATCH", f"/appStoreVersions/{version_id}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})
    print(f"✓ Build {VERSION} ({build['attributes']['version']})")
    return version_id, localization_id


pages = {}
for platform, screenshots in META["platforms"].items():
    pages[platform] = platform_page(platform, screenshots)

if problems:
    print("\nSteps to finish in App Store Connect:")
    for problem in problems:
        print(f"  - {problem}")
    if SUBMIT:
        sys.exit("Not submitted: fix the steps above first")

# Screenshots must have finished processing
for _ in range(30):
    pending = 0
    for _, localization_id in pages.values():
        for s_ in call("GET", f"/appStoreVersionLocalizations/{localization_id}/appScreenshotSets?limit=50")["data"]:
            for shot in call("GET", f"/appScreenshotSets/{s_['id']}/appScreenshots?limit=50")["data"]:
                state = (shot["attributes"].get("assetDeliveryState") or {}).get("state")
                if state != "COMPLETE":
                    pending += 1
    if not pending:
        break
    print(f"  waiting for {pending} screenshots to finish processing…")
    time.sleep(20)


def review_check(platform, version_id):
    """Adding the version to an open review submission is App Store Connect's own check that nothing is
    missing; in a draft run it's taken out again and nothing is submitted. Returns the submission and item."""
    query = urllib.parse.urlencode({"filter[app]": APP_ID, "filter[platform]": platform,
                                    "filter[state]": "READY_FOR_REVIEW"})
    open_submissions = call("GET", f"/reviewSubmissions?{query}")["data"]
    if open_submissions:
        submission = open_submissions[0]
        for item in call("GET", f"/reviewSubmissions/{submission['id']}/items")["data"]:
            call("DELETE", f"/reviewSubmissionItems/{item['id']}")
    else:
        submission = call("POST", "/reviewSubmissions", {"data": {"type": "reviewSubmissions",
                          "attributes": {"platform": platform},
                          "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
    try:
        item = call("POST", "/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": submission["id"]}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}})["data"]
    except ApiError as error:
        print(f"\n✗ {PLATFORM_NAMES.get(platform, platform)} not ready for review:\n{error}")
        try:
            v = call("GET", f"/appStoreVersions/{version_id}")["data"]["attributes"]
            print(f"  version: appStoreState={v.get('appStoreState')} appVersionState={v.get('appVersionState')} "
                  f"platform={v.get('platform')} releaseType={v.get('releaseType')}")
            b = call("GET", f"/appStoreVersions/{version_id}/build")["data"]
            if b:
                ba = b["attributes"]
                print(f"  build: {ba.get('version')} processingState={ba.get('processingState')} "
                      f"usesNonExemptEncryption={ba.get('usesNonExemptEncryption')} expired={ba.get('expired')} "
                      f"minOsVersion={ba.get('minOsVersion')} buildAudienceType={ba.get('buildAudienceType')}")
            q = urllib.parse.urlencode({"filter[app]": APP_ID, "limit": "10"})
            for sub in call("GET", f"/reviewSubmissions?{q}")["data"]:
                sa = sub["attributes"]
                print(f"  submission {sub['id'][:8]}: platform={sa.get('platform')} state={sa.get('state')}")
            for other in call("GET", f"/apps/{APP_ID}/appStoreVersions?limit=10")["data"]:
                oa = other["attributes"]
                print(f"  version {oa.get('versionString')} ({oa.get('platform')}): "
                      f"{oa.get('appStoreState')} / {oa.get('appVersionState')}")
        except ApiError as more:
            print(f"  (details unavailable: {more})")
        return None
    print(f"✓ {PLATFORM_NAMES.get(platform, platform)} ready for review: App Store Connect accepts this version")
    return submission, item


checks = {platform: review_check(platform, version_id) for platform, (version_id, _) in pages.items()}
if any(c is None for c in checks.values()):
    for platform, c in checks.items():
        if c is not None:
            call("DELETE", f"/reviewSubmissionItems/{c[1]['id']}")
    sys.exit(1)

if not SUBMIT:
    for submission, item in checks.values():
        call("DELETE", f"/reviewSubmissionItems/{item['id']}")
    print("\nDraft updated. Nothing was sent to App Review.")
    sys.exit(0)

for platform, (submission, _) in checks.items():
    call("PATCH", f"/reviewSubmissions/{submission['id']}", {"data": {"type": "reviewSubmissions",
         "id": submission["id"], "attributes": {"submitted": True}}})
    print(f"✓ {VERSION} for {PLATFORM_NAMES.get(platform, platform)} sent to App Review")
