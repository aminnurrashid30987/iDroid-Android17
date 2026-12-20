# iDroid (Android 17)

A modified version of [Andarium](https://github.com/imxieyi/Kernarium) by imxieyi, which runs
Android (LineageOS 24) on iPhone and iPad. All of the engine is that project's work. This is an
unofficial build for personal use and is not supported or endorsed by its author: please do not
report problems of this version there.

## What is different

- Name, icon and English-only text
- "Keep Android online": Android runs on behind other apps, and iOS shows its notifications and calls, and takes
  replies (through `kernarium/helper`, a small app with notification access that iDroid installs in Android)
- Whole screen survives a moment in which Android is too busy to answer
- While Android is kept online, only the chat apps work in the background
- One small side key, with Power and Settings only
- Calls and text messages from Android go to the iPhone and its SIM (the Phone app of `kernarium/helper`)
- A navigation bar nearer to the bottom edge on iPhone
- A lower frame rate as soon as the device is warm (60) or hot (30)
- The device locks by itself while nothing plays
- "Save battery": Android's processors run on the efficiency cores while nobody touches a still screen
- Android's status bar shows mobile data or Wi-Fi as the device uses it, and a closer battery percentage
- A notice on Home when a newer version of iDroid is published here

`kernarium/rebrand.py` is the whole change to the source: it is applied to the Andarium 1.3 commit
named in `kernarium/build-app.sh`.

## Credit and contact

Thank you to imxieyi and everyone who worked on Andarium: iDroid would not exist without their work.

Questions about iDroid, or a concern about credit, the license or anything published here, from the author of
Andarium or from anyone else: please open an [issue](https://github.com/aminnurrashid30987/iDroid-Android17/issues)
in this repository, and we will look into it.

## Build

The workflow builds the app on macOS with Xcode 27.3, around the frameworks and the system image of
the official Andarium 1.3 IPA. `kernarium/repack.py` then puts those parts back:

    python kernarium/repack.py Andarium-1.3-20.ipa app-kecil.zip iDroid.ipa

The version, the build number and the notes of a release are in `kernarium/release.json`. Running the
workflow by hand with `publish` makes a GitHub release of the whole IPA and puts it in `source.json`,
the AltStore source that iDroid reads for its update notice.

## License

GPL-2.0-or-later, as the original.
