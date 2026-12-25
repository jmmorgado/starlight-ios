#!/usr/bin/env python3
"""Creates the Starlight Pro in-app purchase (appstore/pro.json) through the App Store Connect API.

  appstore_pro.py <key id> <issuer id> <.p8>

A one-time purchase (non-consumable) with its texts, price and availability. Safe to run again: what's already
there is left as it is, and only what's missing is added. The product ID and Family Sharing can't be undone once
set. The review screenshot is added in App Store Connect, and nothing is submitted. Prints no secrets.
"""
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
KEY_ID, ISSUER_ID, KEY_PATH = sys.argv[1:4]
BUNDLE_ID = json.load(open("appstore/metadata.json", encoding="utf-8"))["bundleId"]
PRO = json.load(open("appstore/pro.json", encoding="utf-8"))

with open(KEY_PATH) as f:
    now = int(time.time())
    TOKEN = jwt.encode({"iss": ISSUER_ID, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                       f.read(), algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def call(method, path, body=None, missing_ok=False):
    url = path if path.startswith("https://") else API + path
    request = urllib.request.Request(url, data=json.dumps(body).encode() if body else None, method=method,
                                     headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        if error.code == 404 and missing_ok:
            return None
        sys.exit(f"✗ {method} {path.split('?')[0]} → {error.code}\n{error.read().decode(errors='replace')}")


def everything(path):
    items = []
    while path:
        page = call("GET", path)
        items += page["data"]
        path = page.get("links", {}).get("next")
    return items


def to(kind, identifier):
    return {"data": {"type": kind, "id": identifier}}


query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID})
apps = [a for a in call("GET", f"/v1/apps?{query}")["data"] if a["attributes"]["bundleId"] == BUNDLE_ID]
if not apps:
    sys.exit(f"No app with the bundle ID {BUNDLE_ID}")
APP_ID = apps[0]["id"]

# The product
found = [p for p in everything(f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=200")
         if p["attributes"]["productId"] == PRO["productId"]]
if found:
    product = found[0]
    print(f"✓ {PRO['productId']} is already there")
else:
    product = call("POST", "/v2/inAppPurchases", {"data": {
        "type": "inAppPurchases",
        "attributes": {"name": PRO["referenceName"], "productId": PRO["productId"],
                       "inAppPurchaseType": "NON_CONSUMABLE", "familySharable": PRO["familySharable"],
                       "reviewNote": PRO["reviewNote"]},
        "relationships": {"app": to("apps", APP_ID)}}})["data"]
    print(f"✓ Created {PRO['productId']}")
ID = product["id"]

# Name and description
languages = {l["attributes"]["locale"] for l in everything(f"/v2/inAppPurchases/{ID}/inAppPurchaseLocalizations?limit=50")}
for locale, texts in PRO["localizations"].items():
    if locale not in languages:
        call("POST", "/v1/inAppPurchaseLocalizations", {"data": {
            "type": "inAppPurchaseLocalizations", "attributes": {"locale": locale, **texts},
            "relationships": {"inAppPurchaseV2": to("inAppPurchases", ID)}}})
    print(f"✓ Name and description ({locale})")

# Price: set in the base territory, and Apple works out the others from it
schedule = call("GET", f"/v2/inAppPurchases/{ID}/iapPriceSchedule", missing_ok=True)
prices = call("GET", f"/v1/inAppPurchasePriceSchedules/{schedule['data']['id']}/manualPrices",
              missing_ok=True) if schedule and schedule.get("data") else None
if not (prices and prices["data"]):
    points = everything(f"/v2/inAppPurchases/{ID}/pricePoints?filter[territory]={PRO['baseTerritory']}&limit=200")
    match = [p for p in points if float(p["attributes"]["customerPrice"]) == float(PRO["price"])]
    if not match:
        sys.exit(f"✗ No price point of {PRO['price']} in {PRO['baseTerritory']}")
    call("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": to("inAppPurchases", ID),
            "baseTerritory": to("territories", PRO["baseTerritory"]),
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${price}"}]}}},
        "included": [{"type": "inAppPurchasePrices", "id": "${price}", "attributes": {"startDate": None},
                      "relationships": {"inAppPurchaseV2": to("inAppPurchases", ID),
                                        "inAppPurchasePricePoint": to("inAppPurchasePricePoints", match[0]["id"])}}]})
print(f"✓ Price ({PRO['price']} in {PRO['baseTerritory']})")

# Where it's sold: everywhere, new countries included
availability = call("GET", f"/v2/inAppPurchases/{ID}/inAppPurchaseAvailability", missing_ok=True)
if not (availability and availability.get("data")):
    territories = everything("/v1/territories?limit=200")
    call("POST", "/v1/inAppPurchaseAvailabilities", {"data": {
        "type": "inAppPurchaseAvailabilities", "attributes": {"availableInNewTerritories": True},
        "relationships": {"inAppPurchase": to("inAppPurchases", ID),
                          "availableTerritories": {"data": [{"type": "territories", "id": t["id"]} for t in territories]}}}})
print("✓ Available in every country")

attributes = call("GET", f"/v2/inAppPurchases/{ID}")["data"]["attributes"]
print(f"\n{attributes['name']} ({attributes['productId']}): {attributes['inAppPurchaseType']}, "
      f"Family Sharing {'on' if attributes.get('familySharable') else 'off'}, state {attributes['state']}")
