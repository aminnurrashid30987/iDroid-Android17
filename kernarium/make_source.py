# SPDX-License-Identifier: GPL-2.0-or-later
"""usage: make_source.py IPA SOURCE.json

Puts the release that release.json names first in the AltStore source, which
iDroid itself reads for its update notice.
"""
import json
import pathlib
import sys

REPO = "aminnurrashid30987/iDroid-Android17"
RAW = f"https://raw.githubusercontent.com/{REPO}/main"
BUNDLE_ID = "com.idroid.android17"

ipa, target = map(pathlib.Path, sys.argv[1:3])
release = json.loads((pathlib.Path(__file__).resolve().parent / "release.json").read_text(encoding="utf-8"))
build = str(release["build"])
tag = f"idroid-{release['version']}-{build}"

versions, notes = [], {}
if target.exists():
    old = json.loads(target.read_text(encoding="utf-8"))
    versions = [v for v in old["apps"][0]["versions"] if v["buildVersion"] != build]
    notes = old["kernariumUpdates"]["apps"][BUNDLE_ID]["versions"]
if any(int(v["buildVersion"]) > int(build) for v in versions):
    sys.exit("a newer build is already published")
versions.insert(0, {
    "version": release["version"],
    "buildVersion": build,
    "date": release["date"],
    "localizedDescription": release["summary"],
    "downloadURL": f"https://github.com/{REPO}/releases/download/{tag}/iDroid-{release['version']}-{build}.ipa",
    "size": ipa.stat().st_size,
    "minOSVersion": "26.0",
})
notes = {build: {"notesURL": f"https://github.com/{REPO}/releases/tag/{tag}"}, **notes}
description = ("Runs Android (LineageOS 24) on iPhone and iPad. An unofficial modified version of Andarium by "
               "imxieyi, GPL-2.0-or-later.")
target.write_text(json.dumps({
    "name": "iDroid",
    "identifier": "com.idroid.android17.source",
    "sourceURL": f"{RAW}/source.json",
    "subtitle": "Android on iPhone and iPad",
    "description": description,
    "iconURL": f"{RAW}/icon.png",
    "website": f"https://github.com/{REPO}",
    "apps": [{
        "name": "iDroid",
        "bundleIdentifier": BUNDLE_ID,
        "developerName": "iDroid",
        "subtitle": "Android on iPhone and iPad",
        "localizedDescription": description,
        "iconURL": f"{RAW}/icon.png",
        "versions": versions,
    }],
    "news": [],
    "kernariumUpdates": {"format": 1, "apps": {BUNDLE_ID: {"versions": notes}}},
}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
print(tag)
