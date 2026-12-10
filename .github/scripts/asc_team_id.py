#!/usr/bin/env python3
"""Prints the Apple team ID (the bundle ID's seed ID) for a bundle identifier, via the App Store Connect API.

Usage: asc_team_id.py <bundle id> <key id> <issuer id> <path to .p8>
Nothing secret is printed: only the team ID, which is public in every signed app.
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.error
import urllib.request

import jwt  # PyJWT, with cryptography for ES256

bundle_id, key_id, issuer_id, key_path = sys.argv[1:5]
with open(key_path) as f:
    private_key = f.read()

now = int(time.time())
token = jwt.encode({"iss": issuer_id, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                   private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})

query = urllib.parse.urlencode({"filter[identifier]": bundle_id, "fields[bundleIds]": "identifier,seedId"})
request = urllib.request.Request(f"https://api.appstoreconnect.apple.com/v1/bundleIds?{query}",
                                 headers={"Authorization": f"Bearer {token}"})
data = None
for attempt in range(4):
    try:
        with urllib.request.urlopen(request) as response:
            data = json.load(response)["data"]
        break
    except urllib.error.HTTPError as error:
        # App Store Connect sometimes answers 500 for a while: try again, then fall back to the known team
        print(f"App Store Connect answered {error.code} (attempt {attempt + 1})", file=sys.stderr)
        if error.code < 500:
            raise
        time.sleep(15 * (attempt + 1))
if data is None:
    fallback = os.environ.get("FALLBACK_TEAM_ID", "")
    if not fallback:
        sys.exit("App Store Connect didn't answer and there's no FALLBACK_TEAM_ID")
    print(f"Using the known team ID {fallback}", file=sys.stderr)
    print(fallback)
    sys.exit(0)

match = [item for item in data if item["attributes"]["identifier"] == bundle_id]
if not match:
    sys.exit(f"Bundle ID {bundle_id} isn't registered in this App Store Connect team")
print(match[0]["attributes"]["seedId"])
