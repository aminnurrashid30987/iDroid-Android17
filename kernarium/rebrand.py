# SPDX-License-Identifier: GPL-2.0-or-later
"""Turn a Kernarium source tree into iDroid: name, icon, English only.

usage: rebrand.py KERNARIUM-TREE

iDroid is a modified version of Andarium (https://github.com/imxieyi/Kernarium,
GPL-2.0-or-later). This script is the whole change; the app's Info screen keeps
the credit, the link to the original project and its acknowledgements.
"""
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(sys.argv[1]).resolve()
HERE = pathlib.Path(__file__).resolve().parent
BUNDLE_ID = "com.idroid.android17"
# The word alone: not AndariumCore, not a path (Andarium/...), not a module member (Andarium.Foo).
WORD = re.compile(r"(?<![\w/])Andarium(?![\w/]|\.[A-Za-z_])")


def name(text):
    return WORD.sub("iDroid", text)


def read(path):
    return path.read_bytes().decode("utf-8").replace("\r\n", "\n")


def write(path, text):
    path.write_bytes(text.encode("utf-8"))


def replace_once(path, old, new):
    text = read(path)
    if text.count(old) != 1:
        sys.exit(f"rebrand: {path.name}: expected 1 of {old[:60]!r}, found {text.count(old)}")
    write(path, text.replace(old, new))


# 1. Text in code. Comment lines stay as their author wrote them.
changed = 0
for base in ("Andarium/Andarium", "Andarium/AndariumCore/Sources", "GuestHost/Sources",
             "GuestHost/UI", "GuestHost/Core/Sources"):
    for path in sorted((ROOT / base).rglob("*")):
        if path.suffix not in (".swift", ".mm") or path.is_symlink():
            continue
        before = read(path)
        after = "".join(
            line if line.lstrip().startswith("//") else name(line) for line in before.splitlines(True))
        if after != before:
            write(path, after)
            changed += 1
print(f"code files: {changed}")

# 2. String catalogs: the new name, and English only.
for base in ("Andarium", "GuestHost"):
    for path in sorted((ROOT / base).rglob("*.xcstrings")):
        if "Tests" in str(path.relative_to(ROOT)):
            continue
        catalog = json.loads(name(read(path)))
        for entry in catalog["strings"].values():
            if "localizations" in entry:
                entry["localizations"] = {k: v for k, v in entry["localizations"].items() if k == "en"}
                if not entry["localizations"]:
                    del entry["localizations"]
        write(path, json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")
        print(f"catalog: {path.name} {len(catalog['strings'])}")

# 3. What's New names its catalog keys in JSON.
for path in sorted((ROOT / "Andarium").rglob("WhatsNew*.json")):
    if "Tests" not in str(path.relative_to(ROOT)):
        write(path, name(read(path)))
        print(f"json: {path.name}")

# 4. Project: display name, usage texts, bundle identifier.
project = ROOT / "Andarium/Andarium.xcodeproj/project.xcproj"
lines = read(project).splitlines(True)
write(project, "".join(name(line) if '"INFOPLIST_KEY_' in line else line for line in lines))
replace_once(project, '"com.imxieyi.andarium$(BUNDLE_IDENTIFIER_SUFFIX)"', f'"{BUNDLE_ID}"')
replace_once(ROOT / "Andarium/Config/Info.plist", "<string>Andarium</string>", "<string>iDroid</string>")

# 5. Info: say what this is a modified version of.
replace_once(
    ROOT / "Andarium/Andarium/Shared/Sheets.swift",
    'Text("iDroid").font(.title3.weight(.semibold))\n',
    'Text("iDroid").font(.title3.weight(.semibold))\n'
    '                            Text(verbatim: "Modified version of Andarium by imxieyi, GPL-2.0-or-later")\n'
    '                                .font(.caption)\n'
    '                                .foregroundStyle(.secondary)\n')

# 6. Edges: buttons for Android's panels, and the navigation bar near the bottom.
shutil.copy(HERE / "IDroidGestures.swift", ROOT / "Andarium/Andarium/Live/IDroidGestures.swift")
# The strip Android keeps free under its navigation bar: 12 points, not the whole home indicator's 34.
replace_once(
    ROOT / "Andarium/AndariumCore/Sources/AndariumCore/GuestEdges.swift",
    "width: (guest.width * share).rounded(), height: strip)",
    "width: (guest.width * share).rounded(), height: min(strip, 12))")
replace_once(
    ROOT / "Andarium/Andarium/Live/SessionView.swift",
    "                .overlay(alignment: .top) {\n                    SessionNoticesOverlay()\n                }\n",
    "                .overlay(alignment: .top) {\n                    SessionNoticesOverlay()\n                }\n"
    "                .overlay(alignment: .top) {\n"
    "                    if model.session.sideKeysOpen, mode == .normal {\n"
    "                        IDroidPanelBar(\n"
    "                            notifications: {\n"
    "                                model.session.sideKeysOpen = false\n"
    "                                runtime?.statusBar(\"expand-notifications\")\n"
    "                            },\n"
    "                            quickSettings: {\n"
    "                                model.session.sideKeysOpen = false\n"
    "                                runtime?.statusBar(\"expand-settings\")\n"
    "                            })\n"
    "                    }\n"
    "                }\n")

# 7. "Keep Android online": Android runs on behind other apps, and iOS shows its notifications.
CORE = ROOT / "Andarium/AndariumCore/Sources/AndariumCore"
TESTS = ROOT / "Andarium/AndariumCore/Tests/AndariumCoreTests"
LIVE = ROOT / "Andarium/Andarium/Live"
SHARED = ROOT / "Andarium/Andarium/Shared"
shutil.copy(HERE / "AndroidNotificationList.swift", CORE / "AndroidNotificationList.swift")
shutil.copy(HERE / "AndroidNotificationListTests.swift", TESTS / "AndroidNotificationListTests.swift")
shutil.copy(HERE / "IDroidOnline.swift", SHARED / "IDroidOnline.swift")
shutil.copy(HERE / "IDroidOnlineBridge.swift", LIVE / "IDroidOnlineBridge.swift")
tests = TESTS / "PauseMediaTests.swift"
write(tests, read(tests) + read(HERE / "PauseOnlineTests.swift.part"))

rule = CORE / "MediaRule.swift"
replace_once(rule, "    public var shuttingDown: Bool\n",
             "    public var shuttingDown: Bool\n"
             "    /// The person wants Android kept running whether or not it plays.\n"
             "    public var staysOnline: Bool\n")
replace_once(rule, "pausedForSpace: Bool = false, shuttingDown: Bool = false\n",
             "pausedForSpace: Bool = false, shuttingDown: Bool = false, staysOnline: Bool = false\n")
replace_once(rule, "        self.shuttingDown = shuttingDown\n",
             "        self.shuttingDown = shuttingDown\n        self.staysOnline = staysOnline\n")

machine = CORE / "BackgroundMediaMachine.swift"
replace_once(machine, "        case .backgroundMedia, .backgroundKept, .backgroundWaking: .media\n",
             "        case .backgroundMedia where isOnlineInSilence: .paused\n"
             "        case .backgroundMedia, .backgroundKept, .backgroundWaking: .media\n")
replace_once(machine, "            if refused, media.cardIsKept(at: now) {\n",
             "            if env.run.staysOnline, effectiveRun.allowsMedia, !callStands {\n"
             "                emitAudio(.paused)\n"
             "                out.append(.armGPUHold(after: Self.gpuHoldBound))\n"
             "                turnScreenOff()\n"
             "                out.append(.holdGPUWhenIdle(quiet: Self.gpuIdleQuiet))\n"
             "                out.append(.flush(wait: true))\n"
             "                applyMeasures()\n"
             "                run = .backgroundMedia(grace: .keeping, resuming: resuming)\n"
             "                setMarker(true)\n"
             "                syncRecheckTimer()\n"
             "                return\n"
             "            }\n"
             "            if refused, media.cardIsKept(at: now) {\n")
replace_once(machine, "        guard case .backgroundMedia(_, let outstanding) = run else { return }\n",
             "        guard case .backgroundMedia(_, let outstanding) = run else { return }\n"
             "        if env.run.staysOnline, effectiveRun.allowsMedia, outstanding == 0, !callStands {\n"
             "            goOnInSilence()\n"
             "            return\n"
             "        }\n")
replace_once(machine, "    private mutating func syncBackgroundMedia() {\n"
             "        guard case .backgroundMedia(let grace, let resuming) = run else { return }\n",
             "    private mutating func syncBackgroundMedia() {\n"
             "        guard case .backgroundMedia(let grace, let resuming) = run else { return }\n"
             "        if isOnlineInSilence {\n"
             "            syncRecheckTimer()\n"
             "            return\n"
             "        }\n")
replace_once(machine, "        case .backgroundMedia(.keeping, _):\n            next =",
             "        case .backgroundMedia(.keeping, _) where !isOnlineInSilence:\n            next =")
replace_once(machine, "        case .backgroundMedia(.inGrace, _):\n", "        case .backgroundMedia:\n")
replace_once(machine, '            quiesceFromMedia(reason: "interruption", pause: owedPause, guarded: true)\n',
             '            quiesceFromMedia(reason: "interruption", pause: owedPause, guarded: true)\n'
             "            if isOnlineInSilence {\n"
             "                interruption = .none\n"
             "                return\n"
             "            }\n")
replace_once(machine, "        case .backgroundMedia(.inGrace(let lossAt, let duration, let restarted), let resuming):\n",
             "        case .backgroundMedia(.keeping, _) where isOnlineInSilence:\n"
             "            emitAudio(.media)\n"
             "            if lifts { liftThrottle() }\n"
             "        case .backgroundMedia(.inGrace(let lossAt, let duration, let restarted), let resuming):\n")
replace_once(machine, "    // MARK: Behind the edge\n",
             "    // MARK: Behind the edge\n\n"
             "    /// Kept running only because the person wants Android online: it makes\n"
             "    /// no sound and holds no audio session, so other apps play as they like.\n"
             "    var isOnlineInSilence: Bool {\n"
             "        guard case .backgroundMedia(.keeping, _) = run else { return false }\n"
             "        return env.run.staysOnline && effectiveRun.allowsMedia && audio == .paused\n"
             "    }\n\n"
             "    /// The media ended or lost the sound, and Android stays online.\n"
             "    private mutating func goOnInSilence() {\n"
             "        cancelTimer(.grace)\n"
             "        endAskedToEnd()\n"
             "        emitAudio(.paused)\n"
             "        endAssertion(.mediaGrace)\n"
             "        run = .backgroundMedia(grace: .keeping, resuming: 0)\n"
             "        syncRecheckTimer()\n"
             "    }\n")
replace_once(CORE / "Pause.swift", "    public var phase: Phase { machine.phase }\n",
             "    public var phase: Phase { machine.phase }\n"
             "    /// The guest runs behind the edge with no media to keep it.\n"
             "    public var isOnlineInSilence: Bool { machine.isOnlineInSilence }\n")

replace_once(LIVE / "LiveRuntime+Media.swift",
             "        return model.backgroundOffer.effective(model.guest?.background ?? .default)\n",
             "        if IDroidOnline.isOn { return .media }\n"
             "        return model.backgroundOffer.effective(model.guest?.background ?? .default)\n")
replace_once(LIVE / "LiveRuntime+Media.swift", "            shuttingDown: shuttingDown)\n",
             "            shuttingDown: shuttingDown, staysOnline: IDroidOnline.isOn)\n")
# A frozen app gets no messages.
replace_once(LIVE / "BackgroundMedia.swift", "        if freezing == nil { freezing = makeFreezing() }\n",
             "        if IDroidOnline.isOn { return }\n        if freezing == nil { freezing = makeFreezing() }\n")
replace_once(LIVE / "LiveRuntime.swift", "            edges.androidIsUp()\n            partialSweep?.guestBooted()\n",
             "            edges.androidIsUp()\n"
             "            if normalRun { IDroidOnlineBridge.shared.start(self) }\n"
             "            partialSweep?.guestBooted()\n")
replace_once(LIVE / "LiveRuntime.swift", "        endMedia()\n        runStop = nil\n",
             "        endMedia()\n        IDroidOnlineBridge.shared.stop()\n        runStop = nil\n")
replace_once(SHARED / "BackgroundSection.swift", "                BackgroundModeRow(inForce: inForce)\n",
             "                BackgroundModeRow(inForce: inForce)\n                IDroidOnlineRow()\n")
replace_once(SHARED / "Settings.swift",
             '                BackgroundModeRow(inForce: inForce, padded: false, identifier: "settings-background-menu")\n',
             '                BackgroundModeRow(inForce: inForce, padded: false, identifier: "settings-background-menu")\n'
             "                IDroidOnlineRow(padded: false)\n")

# 8. Heat: Android is for everyday use here, so it slows down early: 60 frames a second once the
# device is warm, 30 once it is hot, and not only where iOS is about to close apps.
replace_once(CORE / "ThermalPolicy.swift",
             "        case .nominal, .fair, .serious: .none\n        case .critical: .critical\n",
             "        case .nominal: .none\n        case .fair: .moderate\n"
             "        case .serious: .severe\n        case .critical: .critical\n")

# 9. Icon.
icon = ROOT / "Andarium/Andarium/Shared/DuskJade.icon"
shutil.rmtree(icon)
shutil.copytree(HERE / "iDroid.icon", icon)
print("icon: ok")
