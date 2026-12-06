#!/usr/bin/env python3
"""Temporary App Store signing material for one CI run, through the App Store Connect API.

  asc_signing.py create  <bundle id> <key id> <issuer id> <.p8> <out dir> <name>
      Makes a private key and an Apple Distribution certificate for it, and an App Store provisioning
      profile for the bundle ID with that certificate. Writes key.pem, cert.der, profile.mobileprovision
      and ids.json (the certificate and profile IDs) to <out dir>. The private key never leaves the runner.
  asc_signing.py cleanup <key id> <issuer id> <.p8> <out dir>
      Deletes that profile and revokes that certificate (builds already uploaded aren't affected).

Prints no secrets.
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

API = "https://api.appstoreconnect.apple.com/v1"


def token(key_id, issuer_id, key_path):
    with open(key_path) as f:
        private_key = f.read()
    now = int(time.time())
    return jwt.encode({"iss": issuer_id, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                      private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})


def call(auth, method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(f"{API}{path}", data=data, method=method,
                                     headers={"Authorization": f"Bearer {auth}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        sys.exit(f"App Store Connect API {method} {path.split('?')[0]} failed: {error.code} {detail}")


def create(bundle_id, key_id, issuer_id, key_path, out_dir, name):
    auth = token(key_id, issuer_id, key_path)
    os.makedirs(out_dir, exist_ok=True)

    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    with open(os.path.join(out_dir, "key.pem"), "wb") as f:
        f.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL,
                                  serialization.NoEncryption()))
    csr = (x509.CertificateSigningRequestBuilder()
           .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)]))
           .sign(key, hashes.SHA256()))
    csr_pem = csr.public_bytes(serialization.Encoding.PEM).decode()

    certificate = call(auth, "POST", "/certificates", {"data": {
        "type": "certificates",
        "attributes": {"certificateType": "DISTRIBUTION", "csrContent": csr_pem}}})["data"]
    ids = {"certificate": certificate["id"]}
    with open(os.path.join(out_dir, "ids.json"), "w") as f:
        json.dump(ids, f)
    with open(os.path.join(out_dir, "cert.der"), "wb") as f:
        f.write(base64.b64decode(certificate["attributes"]["certificateContent"]))

    query = urllib.parse.urlencode({"filter[identifier]": bundle_id})
    bundles = [b for b in call(auth, "GET", f"/bundleIds?{query}")["data"]
               if b["attributes"]["identifier"] == bundle_id]
    if not bundles:
        sys.exit(f"Bundle ID {bundle_id} isn't registered in this team")

    profile = call(auth, "POST", "/profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundles[0]["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": certificate["id"]}]}}}})["data"]
    ids["profile"] = profile["id"]
    with open(os.path.join(out_dir, "ids.json"), "w") as f:
        json.dump(ids, f)
    with open(os.path.join(out_dir, "profile.mobileprovision"), "wb") as f:
        f.write(base64.b64decode(profile["attributes"]["profileContent"]))
    print(f"Created certificate and profile '{name}'")


def cleanup(key_id, issuer_id, key_path, out_dir):
    path = os.path.join(out_dir, "ids.json")
    if not os.path.exists(path):
        print("Nothing to clean up")
        return
    with open(path) as f:
        ids = json.load(f)
    auth = token(key_id, issuer_id, key_path)
    if "profile" in ids:
        call(auth, "DELETE", f"/profiles/{ids['profile']}")
        print("Deleted the temporary profile")
    if "certificate" in ids:
        call(auth, "DELETE", f"/certificates/{ids['certificate']}")
        print("Revoked the temporary certificate")


if __name__ == "__main__":
    if sys.argv[1] == "create":
        create(*sys.argv[2:8])
    elif sys.argv[1] == "cleanup":
        cleanup(*sys.argv[2:6])
    else:
        sys.exit("usage: asc_signing.py create|cleanup ...")
