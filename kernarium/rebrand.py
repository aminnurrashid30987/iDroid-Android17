# SPDX-License-Identifier: GPL-2.0-or-later
"""Turn a Kernarium source tree into iDroid: name, icon, English only.

usage: rebrand.py KERNARIUM-TREE

iDroid is a modified version of Andarium (https://github.com/imxieyi/Kernarium,
GPL-2.0-or-later). This script is the whole change; the app's Info screen keeps
the credit, the link to the original project and its acknowledgements.
"""
import base64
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

# 6. Edges: the navigation bar at the bottom, and one small side key with Power and Settings.
# The strip Android keeps free under its navigation bar: a point, not the home indicator's 34, so that
# Android's own handle is level with it.
replace_once(
    ROOT / "Andarium/AndariumCore/Sources/AndariumCore/GuestEdges.swift",
    "width: (guest.width * share).rounded(), height: strip)",
    "width: (guest.width * share).rounded(), height: min(strip, 1))")
keys = ROOT / "Andarium/Andarium/Shared/SideKeys.swift"
replace_once(keys, """        VStack(spacing: 6) {
            key(height: 30)
                .matchedGeometryEffect(id: "power", in: space)
            key(height: 58)
                .matchedGeometryEffect(id: "rocker", in: space)
        }
""", """        key(height: 34)
            .matchedGeometryEffect(id: "power", in: space)
""")
# The touch area follows the one key, and leaves the rest of the edge to Android's Back.
replace_once(keys, """            width: ClosedKeysPlacement.size.width, height: ClosedKeysPlacement.size.height,
            alignment: leading ? .leading : .trailing)
        .contentShape(Rectangle())
""", """            width: ClosedKeysPlacement.size.width, height: 60,
            alignment: leading ? .leading : .trailing)
        .contentShape(Rectangle())
""")
# Recovery has no touch: its Up and Down stay.
replace_once(keys, """            KeyPair(
                top: (recovery ? "chevron.up" : "plus", recovery ? String(localized: "Up") : String(localized: "Volume up"), volumeUp),
                bottom: (recovery ? "chevron.down" : "minus", recovery ? String(localized: "Down") : String(localized: "Volume down"), volumeDown)
            )
            .matchedGeometryEffect(id: "rocker", in: space)
""", """            if recovery {
                KeyPair(
                    top: ("chevron.up", String(localized: "Up"), volumeUp),
                    bottom: ("chevron.down", String(localized: "Down"), volumeDown)
                )
            }
""")
replace_once(keys, """            SettingsKey(action: settings)

            KeyPair(
                top: ("arrowtriangle.backward.fill", String(localized: "Back"), back),
                bottom: ("circle.fill", String(localized: "Home"), home),
                glyphSize: 16
            )
""", """            SettingsKey(action: settings)
""")
replace_once(keys, '"Opens Power, volume, Back, Home and Settings"', '"Opens Power and Settings"')
replace_once(keys, '"Tap for Back, Home and Settings. Hold Power', '"Tap for Power and Settings. Hold Power')

# 7. "Keep Android online": Android runs on behind other apps, and iOS shows its notifications.
CORE = ROOT / "Andarium/AndariumCore/Sources/AndariumCore"
TESTS = ROOT / "Andarium/AndariumCore/Tests/AndariumCoreTests"
LIVE = ROOT / "Andarium/Andarium/Live"
SHARED = ROOT / "Andarium/Andarium/Shared"
shutil.copy(HERE / "AndroidNotificationList.swift", CORE / "AndroidNotificationList.swift")
shutil.copy(HERE / "AndroidNotificationListTests.swift", TESTS / "AndroidNotificationListTests.swift")
shutil.copy(HERE / "BackgroundApps.swift", CORE / "BackgroundApps.swift")
shutil.copy(HERE / "AndroidHelper.swift", CORE / "AndroidHelper.swift")
shutil.copy(HERE / "AndroidHelperTests.swift", TESTS / "AndroidHelperTests.swift")
helper = base64.b64encode((HERE / "helper/iDroidHelper.apk").read_bytes()).decode()
version = re.search(r'versionCode="(\d+)"', read(HERE / "helper/AndroidManifest.xml"))[1]
write(LIVE / "IDroidHelperApk.swift",
      "// SPDX-License-Identifier: GPL-2.0-or-later\n\n"
      "/// helper/iDroidHelper.apk, written here by rebrand.py.\n"
      "enum IDroidHelperApk {\n"
      f"    static let version = {version}\n"
      f'    static let base64 = "{helper}"\n'
      "}\n")
replace_once(SHARED / "AndariumApp.swift",
             "        MesaShaderCache.configureBeforeFirstUse()\n",
             "        MesaShaderCache.configureBeforeFirstUse()\n        IDroidOnline.prepare()\n")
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
             "                BackgroundModeRow(inForce: inForce)\n                IDroidOnlineRow()\n                IDroidLimitAppsRow()\n")
replace_once(SHARED / "Settings.swift",
             '                BackgroundModeRow(inForce: inForce, padded: false, identifier: "settings-background-menu")\n',
             '                BackgroundModeRow(inForce: inForce, padded: false, identifier: "settings-background-menu")\n'
             "                IDroidOnlineRow(padded: false)\n                IDroidLimitAppsRow(padded: false)\n")

# 8. Heat: Android is for everyday use here, so it slows down early: 60 frames a second once the
# device is warm, 30 once it is hot, and not only where iOS is about to close apps.
replace_once(CORE / "ThermalPolicy.swift",
             "        case .nominal, .fair, .serious: .none\n        case .critical: .critical\n",
             "        case .nominal: .none\n        case .fair: .moderate\n"
             "        case .serious: .severe\n        case .critical: .critical\n")

# 9. "Save battery": a guest in front that nobody touches and that shows nothing new rests on the
# efficiency cores. The loader keeps the time of the last input and ends the rest before passing it on.
shutil.copy(HERE / "RestPolicy.swift", CORE / "RestPolicy.swift")
shutil.copy(HERE / "RestPolicyTests.swift", TESTS / "RestPolicyTests.swift")
shutil.copy(HERE / "IDroidSaver.swift", LIVE / "IDroidSaver.swift")
shutil.copy(HERE / "IDroidSaverRow.swift", SHARED / "IDroidSaverRow.swift")
loader = ROOT / "GuestHost/Sources/KernariumRuntimeLoader.mm"
replace_once(ROOT / "GuestHost/Sources/KernariumRuntimeLoader.h",
             "int kernarium_runtime_loader_set_background_throttle(int enabled);\n",
             "int kernarium_runtime_loader_set_background_throttle(int enabled);\n"
             "/* The same policy for a guest in front that nobody uses: any input ends it at\n"
             " * once, and set_background_throttle replaces it. Returns the number of threads\n"
             " * changed, 0 when nothing was to change, or -1 when no runtime is loaded. */\n"
             "int kernarium_runtime_loader_set_idle_throttle(int enabled);\n"
             "/* Since the last touch, key, pointer, stylus or controller button. */\n"
             "double kernarium_runtime_loader_seconds_since_input(void);\n")
replace_once(loader, "std::mutex selectionMutex;\n",
             "std::mutex throttleMutex;\n"
             "/* Both change under throttleMutex. */\n"
             "std::atomic<bool> idleThrottled {false};\n"
             "bool backgroundThrottled {false};\n"
             "std::atomic<std::uint64_t> lastInputNs {0};\n\n"
             "std::mutex selectionMutex;\n")
replace_once(loader, 'extern "C" void kernarium_runtime_loader_send_touch(\n',
             "static void noteInput(const kernarium_runtime_api* runtime)\n"
             "{\n"
             "    lastInputNs.store(clock_gettime_nsec_np(CLOCK_UPTIME_RAW));\n"
             "    if (!idleThrottled.load())\n"
             "        return;\n"
             "    const std::scoped_lock lock(throttleMutex);\n"
             "    if (idleThrottled.exchange(false))\n"
             "        runtime->set_background_throttle(0);\n"
             "}\n\n"
             'extern "C" void kernarium_runtime_loader_send_touch(\n')
replace_once(loader,
             "    return runtime == nullptr ? -1 : runtime->set_background_throttle(enabled);\n}\n",
             "    if (runtime == nullptr)\n"
             "        return -1;\n"
             "    const std::scoped_lock lock(throttleMutex);\n"
             "    idleThrottled.store(false);\n"
             "    backgroundThrottled = enabled != 0;\n"
             "    return runtime->set_background_throttle(enabled);\n"
             "}\n\n"
             'extern "C" int kernarium_runtime_loader_set_idle_throttle(int enabled)\n'
             "{\n"
             "    const kernarium_runtime_api* runtime = api();\n"
             "    if (runtime == nullptr)\n"
             "        return -1;\n"
             "    const std::scoped_lock lock(throttleMutex);\n"
             "    const bool wanted = enabled != 0 && !backgroundThrottled;\n"
             "    if (idleThrottled.exchange(wanted) == wanted || backgroundThrottled)\n"
             "        return 0;\n"
             "    return runtime->set_background_throttle(wanted ? 1 : 0);\n"
             "}\n\n"
             'extern "C" double kernarium_runtime_loader_seconds_since_input(void)\n'
             "{\n"
             "    const std::uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);\n"
             "    return static_cast<double>(now - std::min(now, lastInputNs.load())) / 1e9;\n"
             "}\n")
replace_once(loader, "#include <array>\n", "#include <algorithm>\n#include <array>\n")
replace_once(loader, "#include <sys/sysctl.h>\n", "#include <sys/sysctl.h>\n#include <time.h>\n")
for call in ("send_touch(slot, x, y, pressed)", "cancel_touch(slot)", "send_stylus(sample)",
             "send_key(code, pressed)"):
    replace_once(loader, f"    if (runtime != nullptr)\n        runtime->{call};\n",
                 f"    if (runtime != nullptr) {{\n        noteInput(runtime);\n        runtime->{call};\n    }}\n")
replace_once(loader, "    if (runtime != nullptr && runtime->wake_for_input != nullptr)\n",
             "    if (runtime != nullptr)\n        noteInput(runtime);\n"
             "    if (runtime != nullptr && runtime->wake_for_input != nullptr)\n")
for call in ("        -ENODEV : runtime->send_keyboard_usage(", "        -ENODEV : runtime->send_pointer(",
             "        -ENODEV :\n        runtime->send_mouse("):
    text = read(loader)
    at = text.find(call)
    line = "    return runtime == nullptr ?\n"
    if text.count(call) != 1 or not text[:at].endswith(line):
        sys.exit(f"rebrand: loader: {call!r}")
    at -= len(line)
    write(loader, text[:at] + "    if (runtime != nullptr)\n        noteInput(runtime);\n" + text[at:])
replace_once(LIVE / "LiveRuntime.swift", "            if normalRun { IDroidOnlineBridge.shared.start(self) }\n",
             "            if normalRun {\n"
             "                IDroidOnlineBridge.shared.start(self)\n"
             "                IDroidSaver.shared.start(self)\n"
             "            }\n")
replace_once(LIVE / "LiveRuntime.swift", "        IDroidOnlineBridge.shared.stop()\n",
             "        IDroidOnlineBridge.shared.stop()\n        IDroidSaver.shared.stop()\n")
replace_once(SHARED / "PerformanceSection.swift",
             "        Section {\n            Menu {\n                choice(limit: true,",
             "        Section {\n            IDroidSaverRow()\n            Menu {\n                choice(limit: true,")

for name in ("AppTuneUp.swift", "AppTuneUpTests.swift", "GoogleSync.swift", "GoogleSyncTests.swift", "HostLook.swift", "HostLookTests.swift"):
    shutil.copy(HERE / name, (TESTS if "Tests" in name else CORE) / name)
shutil.copy(HERE / "IDroidTuneUp.swift", LIVE / "IDroidTuneUp.swift")
replace_once(LIVE / "LiveRuntime.swift", "                IDroidSaver.shared.start(self)\n",
             "                IDroidSaver.shared.start(self)\n                IDroidTuneUp.shared.start(self)\n")
replace_once(LIVE / "LiveRuntime.swift", "        IDroidSaver.shared.stop()\n",
             "        IDroidSaver.shared.stop()\n        IDroidTuneUp.shared.stop()\n")

# 10. iDroid's own version and notes, and where its updates are: release.json is the one place for both.
release = json.loads(read(HERE / "release.json"))
replace_once(project, '"CURRENT_PROJECT_VERSION": "20"', f'"CURRENT_PROJECT_VERSION": "{release["build"]}"')
text = read(project)
write(project, text.replace('"MARKETING_VERSION": "1.3"', f'"MARKETING_VERSION": "{release["version"]}"'))
notes = SHARED / "WhatsNew.json"
write(notes, json.dumps(release["whatsNew"] + json.loads(read(notes)), ensure_ascii=False, indent=2) + "\n")
write(ROOT / "GuestHost/Config/Update.local.xcconfig",
      "DEVELOPER_UPDATE_HOST = raw.githubusercontent.com\n"
      "DEVELOPER_UPDATE_PATH = /aminnurrashid30987/iDroid-Android17/main/source.json\n"
      "DEVELOPER_UPDATE_LINK_HOSTS = github.com\n")

# 11. Whole screen: one late answer from a busy Android no longer moves it below the camera. The question
# is asked again while the area stands, and after a failure it is asked again later.
link = CORE / "EdgesLink.swift"
replace_once(link, "    /// What `ticket` came to. Nothing happens unless it is the exchange in flight: this boot, this id.\n",
             "    /// The same question once more, under a new id, where `reply` is no answer of the helper's. The exchange\n"
             "    /// stays the one in flight, so what Android holds and the area stand meanwhile. Nil where the reply is to\n"
             "    /// be judged: an answer, another user, a trigger that overtook it, or an exchange that is not in flight.\n"
             "    public mutating func askAgain(\n"
             "        _ ticket: Ticket, after reply: Reply, makeID: () -> String = EdgesRequest.randomID\n"
             "    ) -> Ticket? {\n"
             "        guard let flight = sending, flight == ticket, !again, !goingDown else { return nil }\n"
             "        switch Self.failure(of: reply, for: flight.request) {\n"
             "        case .timedOut, .notWritten, .unexpected, .unreachable, .mismatch, .error: break\n"
             "        case .ineligible, .refused, nil: return nil\n"
             "        }\n"
             "        count += 1\n"
             "        guard let request = EdgesRequest(\n"
             "            id: makeID(), generation: (count - 1) % 99999 + 1, mode: .apply, payload: flight.request.payload)\n"
             "        else { return nil }\n"
             "        let next = Ticket(boot: boot, request: request)\n"
             "        sending = next\n"
             "        return next\n"
             "    }\n\n"
             "    /// The question stays without an answer while Android is taken to hold the shape it was about: that\n"
             "    /// stands, and nothing is announced. False where the reply is to be judged.\n"
             "    public mutating func letStand(_ ticket: Ticket, after reply: Reply) -> Bool {\n"
             "        guard let flight = sending, flight == ticket, !again, !goingDown,\n"
             "              outcome == .told || outcome == .boot, Self.covers(held, flight.request.payload),\n"
             "              Self.failure(of: reply, for: flight.request) != nil\n"
             "        else { return false }\n"
             "        sending = nil\n"
             "        return true\n"
             "    }\n\n"
             "    /// What `ticket` came to. Nothing happens unless it is the exchange in flight: this boot, this id.\n")
shutil.copy(HERE / "EdgesAskAgainTests.swift", TESTS / "EdgesAskAgainTests.swift")
edges = LIVE / "EdgesRuntime.swift"
replace_once(edges, "    private var exchange: Task<Void, Never>?\n",
             "    private var exchange: Task<Void, Never>?\n"
             "    /// Questions asked again in a row, and times a failure was looked at again in this boot.\n"
             "    private var repeats = 0\n"
             "    private var healings = 0\n"
             "    private var healing: Task<Void, Never>?\n")
replace_once(edges, "    func begin(told: EdgesPayload? = nil) {\n",
             "    func begin(told: EdgesPayload? = nil) {\n"
             "        repeats = 0\n        healings = 0\n        healing?.cancel()\n")
replace_once(edges, "            if link.sending == ticket { overtakeExchange() }\n",
             "            if link.sending == ticket { overtakeExchange() }\n"
             "            if repeats < 4, let next = link.askAgain(ticket, after: reply, makeID: makeID) {\n"
             "                repeats += 1\n"
             "                log(\"EDGES: no answer, asking again (\\(repeats))\")\n"
             "                publish()\n"
             "                await sleep(.seconds(3 * repeats))\n"
             "                // A trigger, a start or the end of the run took the place of the question meanwhile.\n"
             "                if Task.isCancelled { return }\n"
             "                if link.sending == next { run(next) }\n"
             "                return\n"
             "            }\n"
             "            repeats = 0\n"
             "            if link.letStand(ticket, after: reply) {\n"
             "                log(\"EDGES: the check failed; the area stands\")\n"
             "                publish()\n"
             "                healLater()\n"
             "                return\n"
             "            }\n")
replace_once(edges, "            run(done.next)\n",
             "            run(done.next)\n            if link.outcome == .failed { healLater() }\n")
replace_once(edges, "    /// Hands what the link stands for to the model.\n",
             "    /// The last exchange failed: the shape is stated once more in a minute, a few times in a boot, so that\n"
             "    /// the whole screen comes back without a restart.\n"
             "    private func healLater() {\n"
             "        guard healings < 5 else { return }\n"
             "        healing?.cancel()\n"
             "        healing = Task { @MainActor [weak self] in\n"
             "            try? await Task.sleep(for: .seconds(60))\n"
             "            guard let self, !Task.isCancelled, running, link.sending == nil else { return }\n"
             "            healings += 1\n"
             "            foreground()\n"
             "        }\n"
             "    }\n\n"
             "    /// Hands what the link stands for to the model.\n")

# Under Whole screen an iPhone's Android has every edge from its first frame to its last: no answer, lock or
# unlock moves it to the safe area (WholeScreenHold).
shutil.copy(HERE / "WholeScreenHold.swift", CORE / "WholeScreenHold.swift")
shutil.copy(HERE / "WholeScreenHoldTests.swift", TESTS / "WholeScreenHoldTests.swift")
model = SHARED / "Model.swift"
replace_once(model, "    var guestAreaKind: EdgesAreaRule.Area {\n        EdgesAreaRule.area(\n",
             "    var guestAreaKind: EdgesAreaRule.Area {\n"
             "        if holdsWholeScreen { return .whole }\n"
             "        return EdgesAreaRule.area(\n")
replace_once(model, "    var edgesNoticeKind: EdgesNotice.Kind? {\n        EdgesAreaRule.notice(\n",
             "    var edgesNoticeKind: EdgesNotice.Kind? {\n"
             "        if holdsWholeScreen { return nil }\n"
             "        return EdgesAreaRule.notice(\n")
replace_once(model, "    /// The rectangle the guest's display takes, in the window's coordinates, where\n",
             "    /// Android keeps the whole screen whatever the exchanges come to (`WholeScreenHold`).\n"
             "    var holdsWholeScreen: Bool {\n"
             "        let recovery = phase == .booting(.recovery) || phase == .running(.recovery)\n"
             "        return WholeScreenHold.holds(screen, area: areaInForce, recovery: recovery)\n"
             "            && sessionDefersBottomEdge && needForArea?.layout != nil\n"
             "    }\n\n"
             "    /// The rectangle the guest's display takes, in the window's coordinates, where\n")
root = SHARED / "AndariumHostingController.swift"
replace_once(root, "        if screen != model.screen { model.screen = screen }\n",
             "        if WholeScreenHold.keeps(model.screen, over: screen, inSession: model.phase.showsGuestDisplay) { return }\n"
             "        if screen != model.screen { model.screen = screen }\n")
replace_once(root, "            let defersBottom = SessionGestureDeferral.defersBottomEdge(\n"
             "                phase: inputs.phase, sceneSize: inputs.sceneSize, screenSize: inputs.screenSize)\n",
             "            let held = model.holdsWholeScreen && inputs.phase.showsGuestDisplay\n"
             "            let defersBottom = held || SessionGestureDeferral.defersBottomEdge(\n"
             "                phase: inputs.phase, sceneSize: inputs.sceneSize, screenSize: inputs.screenSize)\n")
replace_once(LIVE / "GuestLayer.swift",
             "                            .containerCornerOffset(SceneCoverage.cornerOffsetEdges(coversScreen: coversScreen), sizeToFit: true)\n",
             "                            .containerCornerOffset(\n"
             "                                SceneCoverage.cornerOffsetEdges(coversScreen: coversScreen || model.holdsWholeScreen),\n"
             "                                sizeToFit: true)\n")

# 12. Android's status bar follows this device: Wi-Fi or mobile data, and the battery to the percent.
shutil.copy(HERE / "HostNetwork.swift", CORE / "HostNetwork.swift")
shutil.copy(HERE / "BatteryEstimate.swift", CORE / "BatteryEstimate.swift")
shutil.copy(HERE / "HostStatusTests.swift", TESTS / "HostStatusTests.swift")
shutil.copy(HERE / "IDroidHostStatus.swift", LIVE / "IDroidHostStatus.swift")
shutil.copy(HERE / "IDroidBatteryIntent.swift", LIVE / "IDroidBatteryIntent.swift")
replace_once(LIVE / "LiveRuntime.swift", "                IDroidSaver.shared.start(self)\n",
             "                IDroidSaver.shared.start(self)\n                IDroidHostStatus.shared.start(self)\n")
replace_once(LIVE / "LiveRuntime.swift", "        IDroidSaver.shared.stop()\n",
             "        IDroidSaver.shared.stop()\n        IDroidHostStatus.shared.stop()\n")

shutil.copy(HERE / "IDroidCallWatch.swift", LIVE / "IDroidCallWatch.swift")
replace_once(LIVE / "LiveRuntime.swift", "                IDroidHostStatus.shared.start(self)\n",
             "                IDroidHostStatus.shared.start(self)\n                IDroidCallWatch.shared.start(self)\n")
replace_once(LIVE / "LiveRuntime.swift", "        IDroidHostStatus.shared.stop()\n",
             "        IDroidHostStatus.shared.stop()\n        IDroidCallWatch.shared.stop()\n")

# 13. Small updates: the app comes without Android's system disk, downloads it once and keeps it.
shutil.copy(HERE / "AndroidSystemStore.swift", CORE / "AndroidSystemStore.swift")
shutil.copy(HERE / "AndroidSystemStoreTests.swift", TESTS / "AndroidSystemStoreTests.swift")
shutil.copy(HERE / "IDroidSystem.swift", SHARED / "IDroidSystem.swift")
replace_once(LIVE / "AppEntry.swift",
             "        let systemFolder = bundle.resourceURL?.appendingPathComponent(SystemFolder.name)\n",
             "        let systemFolder = IDroidSystem.folder(\n"
             "            bundled: bundle.resourceURL?.appendingPathComponent(SystemFolder.name))\n")
app = SHARED / "AndariumApp.swift"
replace_once(app, "    static let shared = AndariumProcess()\n",
             "    static let shared = AndariumProcess()\n"
             "    /// Whether the model stands: Shortcuts can ask for it before any scene does.\n"
             "    private(set) static var isMade = false\n")
replace_once(app, "    private init() {\n        entry = AppEntry.fromArguments()\n",
             "    private init() {\n        Self.isMade = true\n        entry = AppEntry.fromArguments()\n")
replace_once(app, "        guard window == nil else { return }\n        let process = AndariumProcess.shared\n",
             "        guard window == nil else { return }\n"
             "        if IDroidSystem.isMissing, let store = IDroidSystem.store {\n"
             "            let window = UIWindow(windowScene: scene)\n"
             "            window.rootViewController = UIHostingController(rootView: IDroidSystemView(store: store) { [weak self] in\n"
             "                guard !AndariumProcess.isMade else { return false }\n"
             "                self?.window = nil\n"
             "                self?.connect(scene)\n"
             "                return true\n"
             "            })\n"
             "            self.window = window\n"
             "            window.makeKeyAndVisible()\n"
             "            return\n"
             "        }\n"
             "        let process = AndariumProcess.shared\n")

# 14. Icon.
icon = ROOT / "Andarium/Andarium/Shared/DuskJade.icon"
shutil.rmtree(icon)
shutil.copytree(HERE / "iDroid.icon", icon)
print("icon: ok")
