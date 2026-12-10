#!/usr/bin/env python3
"""Builds the Apple TV's Settings app page (Moonlight TV/Settings.bundle/Root.plist) from Starlight's settings
definition (Limelight/Core/Settings/StreamSettings.json), so it has the same options, names, groups and order as
Settings and the stream menu on every device.

    python3 tools/gen_tv_settings.py           write Root.plist
    python3 tools/gen_tv_settings.py --check   fail if Root.plist isn't what the definition gives

Options that need a touch screen are left out (the Apple TV has none). Values are stored under the keys
Moonlight's Apple TV code reads (TemporarySettings.m), given as "tv.key" in the definition.
"""
import json, plistlib, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = ROOT / "Limelight/Core/Settings/StreamSettings.json"
PLIST = ROOT / "Moonlight TV/Settings.bundle/Root.plist"


def mbps(kbps):
    return ("%g" % (kbps / 1000)) + " Mbps"


def choices(item):
    tv = item.get("tv", {})
    if "choices" in tv:
        return tv["choices"]
    if "steps" in item:
        s = item["steps"]
        through = tv.get("through", s["through"])
        values = [s["first"]] + list(range(s["from"], through + 1, s["by"]))
        return [[v, mbps(v)] for v in values]
    return item["choices"]


def specifier(item_id, item):
    tv = item["tv"]
    default = tv.get("default", item.get("default"))
    spec = {"Title": item["title"], "Key": tv["key"]}
    if item["type"] == "toggle":
        spec.update(Type="PSToggleSwitchSpecifier", DefaultValue=bool(default))
    else:
        options = choices(item)
        spec.update(Type="PSMultiValueSpecifier", DefaultValue=str(default),
                    Values=[str(v) for v, _ in options], Titles=[t for _, t in options])
    return spec


def extra(item):
    spec = {"Title": item["title"], "Key": item["key"]}
    if item["type"] == "toggle":
        spec.update(Type="PSToggleSwitchSpecifier", DefaultValue=bool(item["default"]))
    elif item["type"] == "choice":
        spec.update(Type="PSMultiValueSpecifier", DefaultValue=str(item["default"]),
                    Values=[str(v) for v, _ in item["choices"]], Titles=[t for _, t in item["choices"]])
    else:
        spec.update(Type="PSTitleValueSpecifier", DefaultValue=str(item["default"]))
    return spec


def build():
    schema = json.loads(SCHEMA.read_text())
    specs = []
    for section in schema["sections"]:
        items = [i for i in section["items"]
                 if schema["items"][i].get("needs") != "touch" and "tv" in schema["items"][i]]
        if not items:
            continue
        group = {"Type": "PSGroupSpecifier", "Title": section["title"]}
        if section.get("footer"):
            group["FooterText"] = section["footer"]
        specs.append(group)
        specs += [specifier(i, schema["items"][i]) for i in items]
    for section in schema.get("tvExtras", []):
        group = {"Type": "PSGroupSpecifier", "Title": section["title"]}
        if section.get("footer"):
            group["FooterText"] = section["footer"]
        specs.append(group)
        specs += [extra(i) for i in section["items"]]
    return {"StringsTable": "Root", "PreferenceSpecifiers": specs}


def main():
    data = plistlib.dumps(build(), sort_keys=True)
    if "--check" in sys.argv:
        if PLIST.read_bytes() != data:
            sys.exit("Moonlight TV/Settings.bundle/Root.plist is out of date: run python3 tools/gen_tv_settings.py")
        print("Root.plist is up to date")
    else:
        PLIST.write_bytes(data)
        print("Wrote", PLIST.relative_to(ROOT))


if __name__ == "__main__":
    main()
