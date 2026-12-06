#!/usr/bin/env python3
"""Neffs Health provisioning via the App Store Connect API. Idempotent.

Usage: ASC_KEY_ID=... ASC_ISSUER_ID=... python3 tools/asc_provision.py register|profiles|app
Needs PyJWT, cryptography and requests, an App Store Connect team key (Admin or App Manager) at
~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8, and the Apple Distribution certificate in the
login keychain.

  register  - bundle IDs for the app and the widget, with App Groups on both and HealthKit on the app
  profiles  - IOS_APP_STORE profiles for both (delete-and-recreate), installed locally
  app       - show the app record and its latest builds

The App Group itself (group.health.neffs.app) cannot be created or assigned through this API. It was
registered and assigned on 5 Dec 2026 by an automatic-signing archive in Xcode; the portal can do it too.
The key file is read only to sign the token; its contents are never printed.
"""
import base64, hashlib, json, os, pathlib, plistlib, subprocess, sys, time
import jwt, requests

KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
KEY = (pathlib.Path.home() / ".appstoreconnect/private_keys" / f"AuthKey_{KEY_ID}.p8").read_text()
API = "https://api.appstoreconnect.apple.com/v1"
TARGETS = [("health.neffs.app", "Neffs Health", "Neffs Health AppStore"),
           ("health.neffs.app.widgets", "Neffs Health Widgets", "Neffs Health Widgets AppStore")]
# Capabilities each bundle ID needs. The widget never touches Apple Health, so it has no HealthKit.
CAPABILITIES = {"health.neffs.app": ["APP_GROUPS", "HEALTHKIT"], "health.neffs.app.widgets": ["APP_GROUPS"]}
PROFILE_DIRS = [pathlib.Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles",
                pathlib.Path.home() / "Library/MobileDevice/Provisioning Profiles"]


def headers():
    now = int(time.time())
    tok = jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                     KEY, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})
    return {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}


def get(p, **q):
    r = requests.get(API + p, headers=headers(), params=q)
    if r.status_code >= 300:
        print("GET", p, r.status_code, r.text[:500], file=sys.stderr); r.raise_for_status()
    return r.json()


def post(p, d):
    r = requests.post(API + p, headers=headers(), data=json.dumps(d))
    if r.status_code not in (200, 201):
        print("POST", p, r.status_code, r.text[:600], file=sys.stderr); r.raise_for_status()
    return r.json()


def bundle(ident):
    for b in get("/bundleIds", **{"filter[identifier]": ident, "limit": "50"}).get("data", []):
        if b["attributes"]["identifier"] == ident:
            return b
    return None


def register():
    for ident, name, _ in TARGETS:
        b = bundle(ident)
        if not b:
            b = post("/bundleIds", {"data": {"type": "bundleIds",
                     "attributes": {"identifier": ident, "name": name, "platform": "IOS"}}})["data"]
            print("registered", ident, b["id"])
        else:
            print("exists", ident, b["id"])
        caps = get(f"/bundleIds/{b['id']}/bundleIdCapabilities").get("data", [])
        types = {c["attributes"]["capabilityType"] for c in caps}
        for capability in CAPABILITIES[ident]:
            if capability in types:
                print(f"  {capability} already on")
                continue
            post("/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities",
                 "attributes": {"capabilityType": capability},
                 "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": b["id"]}}}}})
            print(f"  enabled {capability}")
        # Profiles made before a capability was enabled lack it: run `profiles` after any change here.


def profiles():
    # Every Apple Distribution certificate in the keychain; the team's is the one App Store Connect also lists.
    pems = subprocess.check_output(["security", "find-certificate", "-a", "-c", "Apple Distribution", "-p"], text=True)
    local = set()
    for block in pems.split("-----END CERTIFICATE-----")[:-1]:
        der = subprocess.check_output(["openssl", "x509", "-outform", "DER"], input=(block + "-----END CERTIFICATE-----\n").encode())
        local.add(hashlib.sha1(der).hexdigest().upper())
    cert_id = None
    for c in get("/certificates", **{"filter[certificateType]": "DISTRIBUTION", "limit": "50"}).get("data", []):
        if hashlib.sha1(base64.b64decode(c["attributes"]["certificateContent"])).hexdigest().upper() in local:
            cert_id = c["id"]
    assert cert_id, "no matching distribution certificate"
    for ident, _, pname in TARGETS:
        b = bundle(ident)
        assert b, f"{ident} is not registered"
        for pr in get("/profiles", **{"filter[name]": pname, "limit": "50"}).get("data", []):
            if pr["attributes"]["name"] == pname:
                requests.delete(f"{API}/profiles/{pr['id']}", headers=headers())
                print("deleted old", pname)
        prof = post("/profiles", {"data": {"type": "profiles",
                    "attributes": {"name": pname, "profileType": "IOS_APP_STORE"},
                    "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": b["id"]}},
                                      "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}})["data"]
        content = base64.b64decode(prof["attributes"]["profileContent"])
        uuid = prof["attributes"].get("uuid") or prof["id"]
        for d in PROFILE_DIRS:
            d.mkdir(parents=True, exist_ok=True)
            remove_stale(d, pname, keep=uuid)
            (d / f"{uuid}.mobileprovision").write_bytes(content)
        print("installed", pname, uuid)


def remove_stale(folder, name, keep):
    # The profile just replaced was deleted on Apple's side; an old local copy with the same name could still
    # be picked by xcodebuild, so it goes.
    for f in folder.glob("*.mobileprovision"):
        if f.stem == keep:
            continue
        try:
            info = plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", str(f)], stderr=subprocess.DEVNULL))
        except (subprocess.CalledProcessError, plistlib.InvalidFileException):
            continue
        if info.get("Name") == name:
            f.unlink()
            print("  removed stale local copy", f.name)


def app():
    apps = get("/apps", **{"filter[bundleId]": "health.neffs.app"}).get("data", [])
    print("app record ->", [(a["id"], a["attributes"]["name"]) for a in apps] or "none")
    for a in apps:
        builds = get("/builds", **{"filter[app]": a["id"], "sort": "-uploadedDate", "limit": "5"}).get("data", [])
        for b in builds:
            at = b["attributes"]
            # VALID only means processed; IN_BETA_TESTING means testers can install it.
            beta = get(f"/builds/{b['id']}/buildBetaDetail").get("data", {}).get("attributes", {})
            print("  build", at["version"], at["processingState"], beta.get("internalBuildState"), at.get("uploadedDate"))
        # A build's groups can only be read from the group side.
        for g in get("/betaGroups", **{"filter[app]": a["id"]}).get("data", []):
            names = sorted(x["attributes"]["version"] for x in get(f"/betaGroups/{g['id']}/builds").get("data", []))
            print("  group", g["attributes"]["name"], "builds", names)


if __name__ == "__main__":
    {"register": register, "profiles": profiles, "app": app}[sys.argv[1]]()
