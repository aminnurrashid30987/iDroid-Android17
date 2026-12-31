# SPDX-License-Identifier: GPL-2.0-or-later
"""usage: repack.py ORIGINAL.ipa app-kecil.zip OUTPUT.ipa

The built app, plus the Frameworks and the small system files of the official IPA. The system disk
stays out: the app downloads it once from the release that the workflow makes of it.
Modes are kept, as the sideloading tool signs what it finds.
"""
from contextlib import contextmanager
from pathlib import Path
import shutil
import sys
import tempfile
import zipfile

original, small, output = sys.argv[1:4]
APP = "Payload/Andarium.app/"
HEAVY = (APP + "Frameworks/", APP + "andarium-system/")
DISK = APP + "andarium-system/guest/system.img"


def copy(source, item, target):
    info = zipfile.ZipInfo(item.filename, item.date_time)
    info.external_attr = item.external_attr
    info.create_system = 3
    info.compress_type = zipfile.ZIP_STORED if item.is_dir() else zipfile.ZIP_DEFLATED
    info.file_size = item.file_size
    if item.is_dir():
        target.writestr(info, b"")
        return
    with source.open(item) as reader, target.open(info, "w", force_zip64=True) as writer:
        shutil.copyfileobj(reader, writer, 1 << 20)


@contextmanager
def staged_archive(destination):
    if destination.exists() and any(destination.samefile(src) for src in (original, small)):
        sys.exit("output must be different from both input archives")
    # Stage beside the destination so replacement stays on the same filesystem.
    with tempfile.TemporaryDirectory(dir=destination.parent) as folder:
        staged = Path(folder) / "app.ipa"
        with zipfile.ZipFile(staged, "w", compresslevel=1) as archive:
            yield archive
        staged.replace(destination)


with staged_archive(Path(output)) as target:
    seen = set()
    with zipfile.ZipFile(small) as source:
        for item in source.infolist():
            if item.filename.startswith(HEAVY):
                sys.exit(f"unexpected in the small app: {item.filename}")
            copy(source, item, target)
            seen.add(item.filename)
    with zipfile.ZipFile(original) as source:
        for item in source.infolist():
            if item.filename.startswith(HEAVY) and item.filename not in seen and item.filename != DISK:
                copy(source, item, target)
                seen.add(item.filename)
print(len(seen), "entries")
