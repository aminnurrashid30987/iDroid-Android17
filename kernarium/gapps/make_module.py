# SPDX-License-Identifier: GPL-2.0-or-later
"""Make a Magisk module of the basic Google apps for iDroid's Android 17.

usage: make_module.py MINDTHEGAPPS.zip GMS-APEX-DIRECTORY OUTPUT.zip

Every app is the file Google signed, from the MindTheGapps release; nothing of
it is changed. Google Play services comes there in an APEX, which Android
reads before Magisk mounts a module: it goes in as the plain APK it holds
(GMS-APEX-DIRECTORY is what erofs_read.py took out of the APEX).
For the person's own device: the result is not published with iDroid.
"""
import pathlib
import sys
import zipfile

KEEP = [
    "system/product/app/GoogleCalendarSyncAdapter/",
    "system/product/app/GoogleContactsSyncAdapter/",
    "system/product/priv-app/GooglePartnerSetup/",
    "system/product/priv-app/Phonesky/",
    "system/product/etc/default-permissions/default-permissions-google.xml",
    "system/product/etc/permissions/privapp-permissions-google-product.xml",
    "system/product/etc/security/fsverity/gms_fsverity_cert.der",
    "system/product/etc/sysconfig/google-hiddenapi-package-allowlist.xml",
    "system/product/etc/sysconfig/google.xml",
    "system/product/etc/sysconfig/sysconfig-mtg.xml",
    "system/product/overlay/GmsOverlay.apk",
    "system/product/overlay/GmsSettingsOverlay.apk",
    "system/product/overlay/GmsSettingsProviderOverlay.apk",
    "system/system_ext/etc/permissions/privapp-permissions-google-system_ext.xml",
    "system/system_ext/priv-app/GoogleServicesFramework/",
]

PROP = """id=idroid_gapps
name=Google apps (basic) for iDroid
version=17.0.0-20261127
versionCode=20261127
author=Google apps from MindTheGapps
description=Google Play services, Play Store and account sync for Android 17 arm64.
"""

CUSTOMIZE = """[ "$ARCH" = arm64 ] || abort "! This is for arm64"
[ "$API" = 37 ] || abort "! This is for Android 17 (this is API $API)"
for package in com.google.android.gms com.android.vending com.google.android.gsf; do
  if pm path "$package" 2>/dev/null | grep -q '^package:/data/'; then
    abort "! Uninstall microG first: $package is installed"
  fi
done
ui_print "- Google Play services, Play Store, account sync"
set_perm_recursive "$MODPATH/system" 0 0 0755 0644
ui_print "- Restart Android. The first start takes longer."
"""

UPDATE_BINARY = """#!/sbin/sh
umask 022
ui_print() { echo "$1"; }
require_new_magisk() {
  ui_print "! Please install Magisk v20.4+"
  exit 1
}
OUTFD=$2
ZIPFILE=$3
mount /data 2>/dev/null
[ -f /data/adb/magisk/util_functions.sh ] || require_new_magisk
. /data/adb/magisk/util_functions.sh
[ $MAGISK_VER_CODE -lt 20400 ] && require_new_magisk
install_module
exit 0
"""


def main():
    source = zipfile.ZipFile(sys.argv[1])
    apex = pathlib.Path(sys.argv[2])
    files = {}
    for rule in KEEP:
        names = [n for n in source.namelist() if n == rule or (rule.endswith("/") and n.startswith(rule) and n != rule)]
        if not names:
            sys.exit(f"not in the release: {rule}")
        for name in names:
            files[name] = source.read(name)
    gms, = apex.glob("priv-app/*/PrebuiltGmsCoreVic.apk")
    files["system/product/priv-app/GmsCore/GmsCore.apk"] = gms.read_bytes()
    for path in sorted((apex / "etc").rglob("*.xml")):
        files["system/product/" + path.relative_to(apex).as_posix()] = path.read_bytes()
    with zipfile.ZipFile(sys.argv[3], "w", zipfile.ZIP_DEFLATED, compresslevel=6) as out:
        out.writestr("META-INF/com/google/android/update-binary", UPDATE_BINARY)
        out.writestr("META-INF/com/google/android/updater-script", "#MAGISK\n")
        out.writestr("module.prop", PROP)
        out.writestr("customize.sh", CUSTOMIZE)
        for name, data in sorted(files.items()):
            out.writestr(name, data)
    with zipfile.ZipFile(sys.argv[3]) as check:
        if check.testzip():
            sys.exit("the module is damaged")
        for info in check.infolist():
            print(f"{info.file_size:>10} {info.filename}")


main()
