#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Build the iDroid app (macOS, Xcode 27) around the frameworks and the system
# image of the official Andarium IPA.
# Output: out/app-kecil.zip, the app without the parts that are the IPA's own
# (Frameworks, andarium-system); repack.py puts those back on the PC.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
COMMIT=cd78628b3f52009833bd8ca50648be0bac635c8a
IPA_URL=https://github.com/imxieyi/Kernarium/releases/download/andarium-1.3/Andarium-1.3-20.ipa
IPA_SHA=d0dfe93f82909da7b3f108f9f07d0291e7c38641b8fa7be595ee626ca5663b0e
WORK=${WORK:-$PWD/kerja}
OUT=${OUT:-$PWD/out}
mkdir -p "$WORK" "$OUT"

curl -fsSL --retry 3 -o "$WORK/asal.ipa" "$IPA_URL"
echo "$IPA_SHA  $WORK/asal.ipa" | shasum -a 256 -c -
unzip -q "$WORK/asal.ipa" -d "$WORK/asal"
BASE="$WORK/asal/Payload/Andarium.app"

git init -q "$WORK/src"
git -C "$WORK/src" fetch -q --depth 1 https://github.com/imxieyi/Kernarium.git "$COMMIT"
git -C "$WORK/src" checkout -q FETCH_HEAD
python3 "$HERE/rebrand.py" "$WORK/src"

# The pause policy and the notification list, on the Mac itself.
swift test --package-path "$WORK/src/Andarium/AndariumCore" --filter 'PauseMedia|PauseOnline|PauseKept|MediaModel|MediaRule|AndroidNotificationList|RestPolicy|AndroidHelper|EdgesLinkTests|EdgesAskAgain|EdgesAreaRule|HostLook|GoogleSync|AppTuneUp|WholeScreenHold|HostNetwork|BatteryEstimate|AndroidSystemStore'

XC="$WORK/src/.build/kernarium-xcframeworks"
mkdir -p "$XC"
for f in "$BASE"/Frameworks/*.framework; do
  n=$(basename "$f" .framework)
  xcodebuild -create-xcframework -framework "$f" -output "$XC/$n.xcframework"
done
cp -R "$BASE/andarium-system" "$WORK/src/.build/andarium-system"
# The app has the rest of the system and downloads this once (AndroidSystemStore).
rm "$WORK/src/.build/andarium-system/guest/system.img"

xcodebuild -project "$WORK/src/Andarium/Andarium.xcodeproj" -scheme Andarium -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$WORK/dd" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

APP="$WORK/dd/Build/Products/Release-iphoneos/Andarium.app"
for n in $(ls "$BASE/Frameworks"); do
  cmp "$BASE/Frameworks/$n/${n%.framework}" "$APP/Frameworks/$n/${n%.framework}"
done
# Ad-hoc signature: sideloading tools read the wanted entitlements from it.
codesign --force --sign - --entitlements "$WORK/src/Andarium/Config/Andarium.entitlements" "$APP"
codesign -d --entitlements - "$APP"
plutil -p "$APP/Info.plist"
ls "$APP"

rm -rf "$WORK/kecil"
mkdir -p "$WORK/kecil/Payload"
rsync -a --exclude /Frameworks --exclude /andarium-system "$APP/" "$WORK/kecil/Payload/Andarium.app/"
(cd "$WORK/kecil" && zip -qry "$OUT/app-kecil.zip" Payload)
ls -lh "$OUT"
