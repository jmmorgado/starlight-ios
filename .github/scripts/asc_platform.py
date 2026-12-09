#!/usr/bin/env python3
"""Makes sure the App Store Connect app of a bundle ID has a platform (TV_OS, for the Apple TV app), so builds
for it can be uploaded: one app on the App Store, bought once for iPhone, iPad and Apple TV (universal purchase).

Usage: asc_platform.py <bundle id> <platform: TV_OS> <version, e.g. 0.70.0> <key id> <issuer id> <path to .p8>

Adding a platform in App Store Connect means giving the app a first version for it; that version stays in
"Prepare for Submission" until the Apple TV app is ready for the App Store. Prints no secrets.
"""
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
bundle_id, platform, version, key_id, issuer_id, key_path = sys.argv[1:7]
with open(key_path) as f:
    private_key = f.read()
now = int(time.time())
token = jwt.encode({"iss": issuer_id, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                   private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})


def call(method, path, body=None):
    request = urllib.request.Request(f"{API}{path}", method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        sys.exit(f"{method} {path.split('?')[0]}: HTTP {error.code}\n{detail}")


apps = call("GET", "/apps?" + urllib.parse.urlencode({"filter[bundleId]": bundle_id}))["data"]
apps = [a for a in apps if a["attributes"]["bundleId"] == bundle_id]
if not apps:
    sys.exit(f"No App Store Connect app for {bundle_id}")
app_id = apps[0]["id"]

existing = call("GET", f"/apps/{app_id}/appStoreVersions?" + urllib.parse.urlencode(
    {"filter[platform]": platform, "limit": "1"}))["data"]
if existing:
    print(f"{platform} is already a platform of the app ({existing[0]['attributes']['versionString']})")
    sys.exit(0)

call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
     "attributes": {"platform": platform, "versionString": version},
     "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
print(f"Added {platform} to the app, with version {version} in Prepare for Submission")
