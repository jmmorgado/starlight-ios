#!/usr/bin/env python3
"""Temporary App Store signing material for one CI run, through the App Store Connect API.

  asc_signing.py create  <bundle id> <key id> <issuer id> <.p8> <out dir> <name>
      Makes a private key and an Apple Distribution certificate for it, and an App Store provisioning
      profile for the bundle ID with that certificate. Writes key.pem, cert.der, profile.mobileprovision
      and ids.json (the certificate and profile IDs) to <out dir>. The private key never leaves the runner.
  asc_signing.py profile <bundle id> <key id> <issuer id> <.p8> <out dir> <name> <.p12>
      With the fixed certificate in <.p12> (password in DIST_CERT_PASSWORD): finds it in App Store Connect and makes
      an App Store provisioning profile with it. Writes cert.der, profile.mobileprovision and ids.json (the profile
      only: cleanup never revokes the fixed certificate). Exits with 3 when the certificate is missing, revoked or
      expired, so the workflow falls back to a temporary one.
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


def ensure_capabilities(auth, bundle_resource_id):
    """Turns on the App ID capabilities listed in CAPABILITIES (comma separated), so the new profile carries them"""
    wanted = [c.strip() for c in os.environ.get("CAPABILITIES", "").split(",") if c.strip()]
    if not wanted:
        return
    current = call(auth, "GET", f"/bundleIds/{bundle_resource_id}/bundleIdCapabilities")["data"]
    have = {c["attributes"]["capabilityType"] for c in current}
    for capability in wanted:
        if capability in have:
            continue
        call(auth, "POST", "/bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": capability},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_resource_id}}}}})
        print(f"Turned on {capability} for the App ID")


def extra_profiles(auth, main_bundle, certificate_id, out_dir, name, ids):
    """Profiles for the app's extensions: one per suffix in EXTRA_BUNDLE_SUFFIXES (".topshelf" makes
    <bundle id>.topshelf), registering the bundle ID the first time. Writes profile<suffix>.mobileprovision."""
    suffixes = [x.strip() for x in os.environ.get("EXTRA_BUNDLE_SUFFIXES", "").split(",") if x.strip()]
    for suffix in suffixes:
        identifier = main_bundle["attributes"]["identifier"] + suffix
        query = urllib.parse.urlencode({"filter[identifier]": identifier})
        found = [b for b in call(auth, "GET", f"/bundleIds?{query}")["data"]
                 if b["attributes"]["identifier"] == identifier]
        if found:
            bundle = found[0]
        else:
            bundle = call(auth, "POST", "/bundleIds", {"data": {
                "type": "bundleIds",
                "attributes": {"identifier": identifier, "name": "Starlight" + suffix.replace(".", " "),
                               "platform": main_bundle["attributes"].get("platform", "IOS")}}})["data"]
            print(f"Registered the bundle ID {identifier}")
        ensure_capabilities(auth, bundle["id"])
        profile = call(auth, "POST", "/profiles", {"data": {
            "type": "profiles",
            "attributes": {"name": f"{name}{suffix}", "profileType": os.environ.get("PROFILE_TYPE", "IOS_APP_STORE")},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
                "certificates": {"data": [{"type": "certificates", "id": certificate_id}]}}}})["data"]
        ids.setdefault("extra_profiles", []).append(profile["id"])
        with open(os.path.join(out_dir, "ids.json"), "w") as f:
            json.dump(ids, f)
        with open(os.path.join(out_dir, f"profile{suffix}.mobileprovision"), "wb") as f:
            f.write(base64.b64decode(profile["attributes"]["profileContent"]))
        print(f"Created the profile for {identifier}")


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

    ensure_capabilities(auth, bundles[0]["id"])
    profile = call(auth, "POST", "/profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": os.environ.get("PROFILE_TYPE", "IOS_APP_STORE")},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundles[0]["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": certificate["id"]}]}}}})["data"]
    ids["profile"] = profile["id"]
    with open(os.path.join(out_dir, "ids.json"), "w") as f:
        json.dump(ids, f)
    with open(os.path.join(out_dir, "profile.mobileprovision"), "wb") as f:
        f.write(base64.b64decode(profile["attributes"]["profileContent"]))
    extra_profiles(auth, bundles[0], certificate["id"], out_dir, name, ids)
    print(f"Created certificate and profile '{name}'")


def make_profile(auth, bundle_id, certificate_id, out_dir, name, ids):
    query = urllib.parse.urlencode({"filter[identifier]": bundle_id})
    bundles = [b for b in call(auth, "GET", f"/bundleIds?{query}")["data"]
               if b["attributes"]["identifier"] == bundle_id]
    if not bundles:
        sys.exit(f"Bundle ID {bundle_id} isn't registered in this team")
    ensure_capabilities(auth, bundles[0]["id"])
    profile = call(auth, "POST", "/profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": os.environ.get("PROFILE_TYPE", "IOS_APP_STORE")},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundles[0]["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": certificate_id}]}}}})["data"]
    ids["profile"] = profile["id"]
    with open(os.path.join(out_dir, "ids.json"), "w") as f:
        json.dump(ids, f)
    with open(os.path.join(out_dir, "profile.mobileprovision"), "wb") as f:
        f.write(base64.b64decode(profile["attributes"]["profileContent"]))
    extra_profiles(auth, bundles[0], certificate_id, out_dir, name, ids)


def profile_for_fixed(bundle_id, key_id, issuer_id, key_path, out_dir, name, p12_path):
    import datetime
    from cryptography.hazmat.primitives.serialization import pkcs12
    os.makedirs(out_dir, exist_ok=True)
    password = os.environ.get("DIST_CERT_PASSWORD", "").encode()
    with open(p12_path, "rb") as f:
        try:
            _, cert, _ = pkcs12.load_key_and_certificates(f.read(), password)
        except Exception:
            print("The fixed certificate couldn't be opened (wrong password?)")
            sys.exit(3)
    expires = getattr(cert, "not_valid_after_utc", None) or cert.not_valid_after.replace(tzinfo=datetime.timezone.utc)
    if expires <= datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1):
        print(f"The fixed certificate expired on {expires:%Y-%m-%d}")
        sys.exit(3)
    with open(os.path.join(out_dir, "cert.der"), "wb") as f:
        f.write(cert.public_bytes(serialization.Encoding.DER))

    auth = token(key_id, issuer_id, key_path)
    query = urllib.parse.urlencode({"filter[certificateType]": "DISTRIBUTION", "limit": "200"})
    match = [c for c in call(auth, "GET", f"/certificates?{query}")["data"]
             if int(c["attributes"]["serialNumber"], 16) == cert.serial_number]
    if not match:
        print("The fixed certificate isn't in App Store Connect any more (revoked?)")
        sys.exit(3)
    make_profile(auth, bundle_id, match[0]["id"], out_dir, name, {})
    print(f"Using the fixed certificate (valid until {expires:%Y-%m-%d}) with profile '{name}'")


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
    for extra in ids.get("extra_profiles", []):
        call(auth, "DELETE", f"/profiles/{extra}")
        print("Deleted an extension's temporary profile")
    if "certificate" in ids:
        call(auth, "DELETE", f"/certificates/{ids['certificate']}")
        print("Revoked the temporary certificate")


if __name__ == "__main__":
    if sys.argv[1] == "create":
        create(*sys.argv[2:8])
    elif sys.argv[1] == "profile":
        profile_for_fixed(*sys.argv[2:9])
    elif sys.argv[1] == "cleanup":
        cleanup(*sys.argv[2:6])
    else:
        sys.exit("usage: asc_signing.py create|cleanup ...")
