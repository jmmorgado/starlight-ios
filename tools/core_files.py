#!/usr/bin/env python3
"""The shared Core (Limelight/Core) is compiled by every app target: iPhone/iPad and Apple TV today, any new
Apple platform tomorrow. This keeps the Xcode project honest about it.

  python3 tools/core_files.py --check
      Fails if a Swift file under Limelight/Core isn't in the project, or isn't built by every app target.

  python3 tools/core_files.py add Limelight/Core/<Folder>/<File>.swift
      Adds a new Core file to the project, in its folder's group, built by every app target.
"""
import os
import re
import sys
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT = os.path.join(ROOT, "Moonlight.xcodeproj", "project.pbxproj")
CORE = os.path.join(ROOT, "Limelight", "Core")
# The app targets (not extensions): each one builds the whole Core
APP_TARGETS = ["Moonlight", "Moonlight TV"]


def read():
    with open(PROJECT) as f:
        return f.read()


def sources_phase(text, target):
    block = re.search(r"/\* %s \*/ = \{\n\t\t\tisa = PBXNativeTarget;.*?buildPhases = \((.*?)\);" % re.escape(target),
                      text, re.S)
    if not block:
        sys.exit(f"No target {target}")
    phase = re.search(r"(\w+) /\* Sources \*/", block.group(1)).group(1)
    files = re.search(r"\t\t%s /\* Sources \*/ = \{.*?files = \((.*?)\);" % phase, text, re.S).group(1)
    return phase, files


def core_files():
    out = []
    for folder, _, names in os.walk(CORE):
        out += [os.path.join(folder, n) for n in names if n.endswith(".swift")]
    return sorted(out)


def check():
    text = read()
    problems = []
    for path in core_files():
        name = os.path.basename(path)
        ref = re.search(r"\t\t(\w+) /\* %s \*/ = \{isa = PBXFileReference" % re.escape(name), text)
        if not ref:
            problems.append(f"{name}: not in the project")
            continue
        for target in APP_TARGETS:
            _, files = sources_phase(text, target)
            builds = re.findall(r"\t\t(\w+) /\* %s in Sources \*/ = \{isa = PBXBuildFile; fileRef = %s" %
                                (re.escape(name), ref.group(1)), text)
            if not any(b in files for b in builds):
                problems.append(f"{name}: not built by {target}")
    if problems:
        print("The shared Core must be built by every app target:\n  " + "\n  ".join(problems))
        sys.exit(1)
    print(f"Core: {len(core_files())} files, built by {', '.join(APP_TARGETS)}")


def new_id(text):
    while True:
        candidate = uuid.uuid4().hex[:24].upper()
        if candidate not in text:
            return candidate


def add(path):
    text = read()
    path = os.path.abspath(path)
    name = os.path.basename(path)
    if not path.startswith(CORE + os.sep) or not name.endswith(".swift"):
        sys.exit("Only Swift files under Limelight/Core")
    if not os.path.exists(path):
        sys.exit(f"{path} doesn't exist yet: write it first")
    if re.search(r"/\* %s \*/ = \{isa = PBXFileReference" % re.escape(name), text):
        sys.exit(f"{name} is already in the project")
    # The folder's group: the group that holds a sibling file
    siblings = [n for n in os.listdir(os.path.dirname(path)) if n.endswith(".swift") and n != name]
    group_entry = None
    for sibling in siblings:
        ref = re.search(r"\t\t(\w+) /\* %s \*/ = \{isa = PBXFileReference" % re.escape(sibling), text)
        if ref and text.count(f"\t\t\t\t{ref.group(1)} /* {sibling} */,\n") == 1:
            group_entry = f"\t\t\t\t{ref.group(1)} /* {sibling} */,\n"
            break
    if not group_entry:
        sys.exit("Add the folder's group in Xcode first (no sibling file found)")
    ref_id = new_id(text)
    text = text.replace("/* Begin PBXFileReference section */\n",
                        "/* Begin PBXFileReference section */\n\t\t%s /* %s */ = {isa = PBXFileReference; fileEncoding = 4; "
                        "lastKnownFileType = sourcecode.swift; path = %s; sourceTree = \"<group>\"; };\n"
                        % (ref_id, name, name), 1)
    text = text.replace(group_entry, group_entry + f"\t\t\t\t{ref_id} /* {name} */,\n", 1)
    for target in APP_TARGETS:
        phase, files = sources_phase(text, target)
        build_id = new_id(text)
        text = text.replace("/* Begin PBXBuildFile section */\n",
                            "/* Begin PBXBuildFile section */\n\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; "
                            "fileRef = %s /* %s */; };\n" % (build_id, name, ref_id, name), 1)
        new_files = files + f"\t\t\t\t{build_id} /* {name} in Sources */,\n"
        text = text.replace(files, new_files, 1)
    with open(PROJECT, "w") as f:
        f.write(text)
    print(f"Added {name} to {', '.join(APP_TARGETS)}")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
    elif len(sys.argv) == 3 and sys.argv[1] == "add":
        add(sys.argv[2])
    else:
        print(__doc__)
        sys.exit(2)
