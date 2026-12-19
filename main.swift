import AppKit
import CoreGraphics
import Foundation

struct ModeSpec: Equatable, Codable, Sendable {
    let width: Int
    let height: Int
    let hiDPI: Bool
    let refreshRate: Int

    var pixelWidth: Int { hiDPI ? width * 2 : width }
    var pixelHeight: Int { hiDPI ? height * 2 : height }

    var pixelsPerSecond: UInt64 {
        let w = UInt64(min(16384, max(1, width)))
        let h = UInt64(min(16384, max(1, height)))
        let hz = UInt64(min(480, max(1, refreshRate)))
        return (try? FariAppState.pixelsPerSecond(width: w, height: h, hiDpi: hiDPI, refreshHz: hz))
            ?? UInt64(max(pixelWidth, 1)) * UInt64(max(pixelHeight, 1)) * UInt64(max(refreshRate, 1))
    }

    var matchedPreset: FariAppState.MatchedPreset {
        let w = UInt64(min(16384, max(1, width)))
        let h = UInt64(min(16384, max(1, height)))
        let hz = UInt64(min(480, max(1, refreshRate)))
        return (try? FariAppState.classifyPreset(width: w, height: h, hiDpi: hiDPI, refreshHz: hz)) ?? .custom
    }

    var refreshTier: FariAppState.RefreshTier {
        let hz = UInt64(min(480, max(1, refreshRate)))
        return (try? FariAppState.classifyRefreshTier(refreshHz: hz)) ?? .standard
    }

    var thermalProfile: FariAppState.ThermalProfile {
        let w = UInt64(min(16384, max(1, width)))
        let h = UInt64(min(16384, max(1, height)))
        let hz = UInt64(min(480, max(1, refreshRate)))
        return (try? FariAppState.classifyThermalProfile(width: w, height: h, hiDpi: hiDPI, refreshHz: hz)) ?? .balanced
    }

    var modeKey: String {
        "\(width)x\(height)x\(hiDPI ? 1 : 0)x\(refreshRate)"
    }

    var shortLabel: String {
        let scale = hiDPI ? "HiDPI" : "1×"
        return "\(width)×\(height) \(scale) @ \(refreshRate) Hz"
    }

    func isQuiet(relativeTo quietPreset: ModeSpec) -> Bool {
        let w = UInt64(min(16384, max(1, width)))
        let h = UInt64(min(16384, max(1, height)))
        let hz = UInt64(min(480, max(1, refreshRate)))
        return (try? FariAppState.isQuietMode(
            matchesQuietPreset: self == quietPreset,
            width: w,
            height: h,
            hiDpi: hiDPI,
            refreshHz: hz
        )) ?? (self == quietPreset)
    }

    func matches(_ mode: CGDisplayMode) -> Bool {
        let modeHiDPI = mode.pixelWidth > mode.width
        return mode.width == width
            && mode.height == height
            && modeHiDPI == hiDPI
            && Int(mode.refreshRate.rounded()) == refreshRate
    }

    init(width: Int, height: Int, hiDPI: Bool, refreshRate: Int) {
        self.width = width
        self.height = height
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
    }

    init(fariSpec: FariAppState.PresetSpec) {
        self.width = Int(fariSpec.width)
        self.height = Int(fariSpec.height)
        self.hiDPI = fariSpec.hiDpi
        self.refreshRate = Int(fariSpec.refreshHz)
    }

    init(preset: FariAppState.PresetId) {
        if let fariSpec = try? FariAppState.presetSpec(preset: preset) {
            self.init(fariSpec: fariSpec)
        } else {
            self.init(width: 2560, height: 1440, hiDPI: true, refreshRate: 60)
        }
    }

    init(mode: CGDisplayMode) {
        self.width = mode.width
        self.height = mode.height
        self.hiDPI = mode.pixelWidth > mode.width
        self.refreshRate = Int(mode.refreshRate.rounded())
    }

    init?(modeKey: String) {
        let parts = modeKey.split(separator: "x")
        guard parts.count == 4,
              let w = Int(parts[0]),
              let h = Int(parts[1]),
              let d = Int(parts[2]),
              let hz = Int(parts[3]),
              w >= 1, h >= 1, hz >= 0, (d == 0 || d == 1) else {
            return nil
        }
        self.init(width: w, height: h, hiDPI: d == 1, refreshRate: hz)
    }
}

private struct PresetMetadata {
    let id: FariAppState.PresetId
    let name: String
    let spec: ModeSpec
    let note: String?
}

private struct QuietChoiceMetadata {
    let id: FariAppState.QuietChoiceId
    let selection: FariMenu.QuietPresetSelection
    let name: String
    let spec: ModeSpec
    let note: String
}

private enum FariTextSanitizer {
    static func label(_ raw: String, maxBytes: Int = 160, fallback: String) -> String {
        let cleaned = clampUTF8(stripForbidden(raw), maxBytes: maxBytes)
        if cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fallback
        }
        return cleaned
    }

    static func optional(_ raw: String, maxBytes: Int = 160) -> String {
        clampUTF8(stripForbidden(raw), maxBytes: maxBytes)
    }

    private static func stripForbidden(_ s: String) -> String {
        String(s.unicodeScalars.filter { $0.value != 0 && $0.value != 13 })
    }

    private static func clampUTF8(_ s: String, maxBytes: Int) -> String {
        if s.utf8.count <= maxBytes { return s }
        var out = ""
        var used = 0
        for scalar in s.unicodeScalars {
            let cost = scalar.utf8.count
            if used + cost > maxBytes { break }
            out.unicodeScalars.append(scalar)
            used += cost
        }
        return out
    }
}

private let displayReconfigCallback: CGDisplayReconfigurationCallBack = { _, flags, _ in
    guard !flags.contains(.beginConfigurationFlag) else { return }
    Task { @MainActor in
        AppDelegate.shared?.handleDisplayReconfiguration()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?

    private enum DefaultsKey {
        static let autoLowPower = "autoLowPower"
        static let quietPreset = "quietPreset"
        static let restorePreset = "restorePreset"
    }

    private let defaultCrisp = ModeSpec(preset: .crisp)
    private let defaultQuiet = ModeSpec(preset: .quiet)

    private let presets: [PresetMetadata] = [
        PresetMetadata(id: .crisp, name: "Crisp", spec: ModeSpec(preset: .crisp), note: nil),
        PresetMetadata(id: .crisp60, name: "Crisp (60 Hz)", spec: ModeSpec(preset: .crisp60), note: "same layout"),
        PresetMetadata(id: .balanced, name: "Balanced", spec: ModeSpec(preset: .balanced), note: nil),
        PresetMetadata(id: .quiet100, name: "Quiet (100 Hz)", spec: ModeSpec(preset: .quiet100), note: nil),
        PresetMetadata(id: .quiet, name: "Quiet", spec: ModeSpec(preset: .quiet), note: nil),
        PresetMetadata(id: .iceCold, name: "Ice Cold", spec: ModeSpec(preset: .iceCold), note: "native 2×"),
        PresetMetadata(id: .native4K, name: "Native 4K", spec: ModeSpec(preset: .native4K), note: "tiny UI"),
    ]

    private let quietChoices: [QuietChoiceMetadata] = [
        QuietChoiceMetadata(
            id: .quiet2560,
            selection: .quiet2560,
            name: "2560×1440 @ 60 Hz",
            spec: ModeSpec(preset: (try? FariAppState.quietChoicePreset(choice: .quiet2560)) ?? .quiet),
            note: "Quiet"
        ),
        QuietChoiceMetadata(
            id: .balanced3008,
            selection: .balanced3008,
            name: "3008×1692 @ 60 Hz",
            spec: ModeSpec(preset: (try? FariAppState.quietChoicePreset(choice: .balanced3008)) ?? .balanced),
            note: "Balanced"
        ),
        QuietChoiceMetadata(
            id: .crisp3360,
            selection: .crisp3360,
            name: "3360×1890 @ 60 Hz",
            spec: ModeSpec(preset: (try? FariAppState.quietChoicePreset(choice: .crisp3360)) ?? .crisp60),
            note: "no reflow"
        ),
        QuietChoiceMetadata(
            id: .iceCold1920,
            selection: .iceCold1920,
            name: "1920×1080 HiDPI @ 60 Hz",
            spec: ModeSpec(preset: (try? FariAppState.quietChoicePreset(choice: .iceCold1920)) ?? .iceCold),
            note: "Ice Cold"
        ),
    ]

    private var statusItem: NSStatusItem!
    private var powerObserver: NSObjectProtocol?
    private var lastError: String?
    private var displayPhase: FariAppState.DisplayPhase = .disconnected
    private var quietSelectionState: FariMenu.QuietPresetSelection = FariMenu.initialState()

    private var autoLowPower: Bool {
        get { UserDefaults.standard.bool(forKey: DefaultsKey.autoLowPower) }
        set { UserDefaults.standard.set(newValue, forKey: DefaultsKey.autoLowPower) }
    }

    private var quietPreset: ModeSpec {
        get { loadSpec(forKey: DefaultsKey.quietPreset) ?? defaultQuiet }
        set { saveSpec(newValue, forKey: DefaultsKey.quietPreset) }
    }

    private var restorePreset: ModeSpec {
        get { loadSpec(forKey: DefaultsKey.restorePreset) ?? defaultCrisp }
        set { saveSpec(newValue, forKey: DefaultsKey.restorePreset) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSApp.setActivationPolicy(.accessory)
        quietSelectionState = quietSelection(for: quietPreset)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(statusBarClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        CGDisplayRegisterReconfigurationCallback(displayReconfigCallback, nil)
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                AppDelegate.shared?.handlePowerStateChange()
            }
        }

        updateStatusButton()
    }

    func applicationWillTerminate(_ notification: Notification) {
        CGDisplayRemoveReconfigurationCallback(displayReconfigCallback, nil)
        if let powerObserver {
            NotificationCenter.default.removeObserver(powerObserver)
        }
    }

    // MARK: - Display Discovery & Switching

    private func targetExternalDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = Array(repeating: CGDirectDisplayID(0), count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return nil }
        return ids.first { CGDisplayIsBuiltin($0) == 0 && CGDisplayIsOnline($0) != 0 }
    }

    private func displayName(for id: CGDirectDisplayID) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let screen = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? CGDirectDisplayID) == id }) {
            return screen.localizedName
        }
        return "External Display"
    }

    private func usableModes(for id: CGDirectDisplayID) -> [CGDisplayMode] {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String: kCFBooleanTrue!] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode] else { return [] }
        return modes.filter { $0.isUsableForDesktopGUI() }
    }

    private func findMode(matching spec: ModeSpec, on id: CGDirectDisplayID) -> CGDisplayMode? {
        let matches = usableModes(for: id).filter { spec.matches($0) }
        guard !matches.isEmpty else { return nil }
        if let cur = CGDisplayCopyDisplayMode(id),
           let sameFlags = matches.first(where: { $0.ioFlags == cur.ioFlags }) {
            return sameFlags
        }
        return matches.first
    }

    @discardableResult
    private func apply(_ spec: ModeSpec, rememberAsRestore: Bool) -> Bool {
        guard let id = targetExternalDisplay() else {
            lastError = "No external display connected"
            updateStatusButton()
            return false
        }
        guard let mode = findMode(matching: spec, on: id) else {
            lastError = "Mode unavailable: \(spec.shortLabel)"
            updateStatusButton()
            return false
        }

        if let cur = CGDisplayCopyDisplayMode(id), spec.matches(cur) {
            lastError = nil
            updateStatusButton()
            return true
        }

        var config: CGDisplayConfigRef?
        let beginErr = CGBeginDisplayConfiguration(&config)
        guard beginErr == .success, let config else {
            lastError = "Could not start display change (\(beginErr.rawValue))"
            updateStatusButton()
            return false
        }

        let cfgErr = CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
        guard cfgErr == .success else {
            CGCancelDisplayConfiguration(config)
            lastError = "Could not configure mode (\(cfgErr.rawValue))"
            updateStatusButton()
            return false
        }

        let doneErr = CGCompleteDisplayConfiguration(config, .forSession)
        guard doneErr == .success else {
            lastError = "Could not apply mode (\(doneErr.rawValue))"
            updateStatusButton()
            return false
        }

        lastError = nil
        let shouldRemember = (try? FariAppState.shouldRememberRestoreOnApply(
            rememberRequested: rememberAsRestore,
            targetIsQuiet: spec == quietPreset,
            applySucceeded: true
        )) ?? false
        if shouldRemember {
            restorePreset = spec
        }
        updateStatusButton()
        return true
    }

    // MARK: - Status Item & Fari Menu

    private func statusSymbol(_ name: String) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Modus")?.withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        guard let id = targetExternalDisplay(), let cur = CGDisplayCopyDisplayMode(id) else {
            displayPhase = (try? FariAppState.nextDisplayPhase(phase: displayPhase, event: .disconnect)) ?? .disconnected
            let iconKind = (try? FariAppState.statusIconKind(connected: false, isQuiet: false)) ?? .disconnected
            button.image = statusSymbol(symbolName(for: iconKind))
            button.title = ""
            button.appearsDisabled = (iconKind == .disconnected)
            button.toolTip = "Modus — no external display connected"
            return
        }

        let spec = ModeSpec(mode: cur)
        let isQuiet = spec.isQuiet(relativeTo: quietPreset)
        let phaseEvent: FariAppState.DisplayEvent = isQuiet ? .connectQuiet : .connectCrisp
        displayPhase = (try? FariAppState.nextDisplayPhase(phase: displayPhase, event: phaseEvent))
            ?? (isQuiet ? .activeQuiet : .activeCrisp)
        let iconKind = (try? FariAppState.statusIconKind(connected: true, isQuiet: isQuiet)) ?? .activeDisplay

        button.appearsDisabled = false
        button.image = statusSymbol(symbolName(for: iconKind))
        button.title = " \(spec.refreshRate)Hz"
        button.toolTip = "\(displayName(for: id)) — \(spec.shortLabel) (renders \(cur.pixelWidth)×\(cur.pixelHeight))\nOption-click to toggle Quiet / Crisp"
    }

    private func symbolName(for kind: FariAppState.StatusIconKind) -> String {
        switch kind {
        case .disconnected, .activeDisplay:
            return "display"
        case .quietSnowflake:
            return "snowflake"
        }
    }

    private func quietSelection(for spec: ModeSpec) -> FariMenu.QuietPresetSelection {
        quietChoices.first(where: { $0.spec == spec })?.selection ?? FariMenu.initialState()
    }

    private func quietChoiceId(for selection: FariMenu.QuietPresetSelection) -> FariAppState.QuietChoiceId {
        switch selection {
        case .quiet2560: return .quiet2560
        case .balanced3008: return .balanced3008
        case .crisp3360: return .crisp3360
        case .iceCold1920: return .iceCold1920
        }
    }

    private func resolveToggleTargetSpec(for curSpec: ModeSpec) -> (verb: FariAppState.ToggleVerb, target: ModeSpec) {
        let atQuiet = (curSpec == quietPreset)
        let verb = (try? FariAppState.resolveToggleVerb(atQuiet: atQuiet))
            ?? (atQuiet ? .restore : .switchToQuiet)
        let targetKind = (try? FariAppState.resolveToggleTarget(
            atQuiet: atQuiet,
            restoreEqualsQuiet: restorePreset == quietPreset
        )) ?? (atQuiet ? .defaultCrisp : .quietPreset)
        let targetSpec: ModeSpec
        switch targetKind {
        case .quietPreset:
            targetSpec = quietPreset
        case .restorePreset:
            targetSpec = restorePreset
        case .defaultCrisp:
            targetSpec = defaultCrisp
        }
        return (verb, targetSpec)
    }

    private func buildMenuModel() -> FariMenu.DisplayMenuModel {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let id = targetExternalDisplay(), let cur = CGDisplayCopyDisplayMode(id) else {
            return FariMenu.DisplayMenuModel(
                connection: .disconnected,
                autoLowPower: autoLowPower
            )
        }

        let curSpec = ModeSpec(mode: cur)
        let modes = usableModes(for: id)
        let baselinePps = modes
            .filter { $0.pixelWidth > $0.width }
            .map { ModeSpec(mode: $0).pixelsPerSecond }
            .max() ?? curSpec.pixelsPerSecond

        let (toggleVerb, toggleTarget) = resolveToggleTargetSpec(for: curSpec)
        let toggleVerbText = (toggleVerb == .restore) ? "Restore" : "Switch to Quiet"
        let toggleTitle = FariTextSanitizer.label(
            "\(toggleVerbText): \(toggleTarget.width)×\(toggleTarget.height) @ \(toggleTarget.refreshRate) Hz",
            fallback: toggleVerbText
        )
        let toggleDisabled = findMode(matching: toggleTarget, on: id) == nil

        func presetRow(for id: FariAppState.PresetId) -> FariMenu.PresetRow {
            guard let meta = presets.first(where: { $0.id == id }) else {
                return FariMenu.PresetRow(available: false, selected: false, label: "Unavailable")
            }
            let available = modes.contains(where: { meta.spec.matches($0) })
            let clampedModePps = min(1_000_000_000_000, meta.spec.pixelsPerSecond)
            let clampedBasePps = min(1_000_000_000_000, baselinePps)
            let delta = (try? FariAppState.savingsPercent(modePps: clampedModePps, baselinePps: clampedBasePps)) ?? 0
            var tags: [String] = []
            if delta > 0 { tags.append("−\(delta)% px/s") }
            if let note = meta.note { tags.append(note) }
            let suffix = tags.isEmpty ? "" : "  (\(tags.joined(separator: ", ")))"
            let title = FariTextSanitizer.label(
                "\(meta.name) — \(meta.spec.width)×\(meta.spec.height) @ \(meta.spec.refreshRate) Hz\(suffix)",
                fallback: meta.name
            )
            return FariMenu.PresetRow(
                available: available,
                selected: meta.spec.matches(cur),
                label: title
            )
        }

        func quietRow(for id: FariAppState.QuietChoiceId) -> FariMenu.QuietChoiceRow {
            guard let choice = quietChoices.first(where: { $0.id == id }) else {
                return FariMenu.QuietChoiceRow(available: false, selected: false, label: "Unavailable")
            }
            let available = modes.contains(where: { choice.spec.matches($0) })
            let title = FariTextSanitizer.label("\(choice.name) (\(choice.note))", fallback: choice.name)
            return FariMenu.QuietChoiceRow(
                available: available,
                selected: choice.spec == quietPreset,
                label: title
            )
        }

        var seen = Set<String>()
        var allModeRows: [FariMenu.AllModeRow] = []
        let sortedModes = modes.sorted {
            if $0.width != $1.width { return $0.width > $1.width }
            if $0.pixelWidth != $1.pixelWidth { return $0.pixelWidth > $1.pixelWidth }
            return $0.refreshRate > $1.refreshRate
        }
        for mode in sortedModes {
            let clampedWidth = UInt64(min(16384, max(1, mode.width)))
            guard (try? FariAppState.shouldIncludeAllMode(width: clampedWidth)) == true else { continue }
            let spec = ModeSpec(mode: mode)
            let key = spec.modeKey
            guard seen.insert(key).inserted else { continue }
            let row = FariMenu.AllModeRow(
                key: key,
                label: FariTextSanitizer.label(
                    "\(spec.shortLabel)  [\(mode.pixelWidth)×\(mode.pixelHeight)]",
                    fallback: key
                ),
                selected: spec.matches(cur)
            )
            if allModeRows.count < 48 {
                allModeRows.append(row)
            } else if row.selected && !allModeRows.contains(where: { $0.selected }) {
                allModeRows[47] = row
            }
        }

        let connected = FariMenu.ConnectedMenuData(
            displayName: FariTextSanitizer.label(displayName(for: id), fallback: "External Display"),
            nowSummary: FariTextSanitizer.label(
                "Now: \(curSpec.shortLabel) (renders \(cur.pixelWidth)×\(cur.pixelHeight))",
                fallback: "Now: Active"
            ),
            powerSummary: FariTextSanitizer.label(
                "Low Power Mode: \(lowPower ? "On" : "Off")  ·  ⌥-click icon to toggle",
                fallback: "Low Power Mode"
            ),
            hasError: lastError != nil,
            errorText: lastError.map { FariTextSanitizer.optional("Last error: \($0)") } ?? "",
            toggleTitle: toggleTitle,
            toggleDisabled: toggleDisabled,
            presetCrisp: presetRow(for: .crisp),
            presetCrisp60: presetRow(for: .crisp60),
            presetBalanced: presetRow(for: .balanced),
            presetQuiet100: presetRow(for: .quiet100),
            presetQuiet: presetRow(for: .quiet),
            presetIceCold: presetRow(for: .iceCold),
            presetNative4k: presetRow(for: .native4K),
            allModes: allModeRows,
            quiet2560: quietRow(for: .quiet2560),
            quiet3008: quietRow(for: .balanced3008),
            quiet3360: quietRow(for: .crisp3360),
            quiet1920: quietRow(for: .iceCold1920)
        )
        return FariMenu.DisplayMenuModel(
            connection: .connected(data: connected),
            autoLowPower: autoLowPower
        )
    }

    private func buildMenu() -> NSMenu {
        let model = buildMenuModel()
        let frame = (try? FariMenu.render(model)) ?? FariMenu.Frame()
        let menu = FariMenu.buildNSMenu(from: frame, title: "Modus") { [weak self] intent in
            self?.handleMenuIntent(intent)
        }
        menu.delegate = self
        for item in menu.items {
            if item.title == "Open Display Settings..." {
                item.keyEquivalent = ","
            } else if item.title == "Quit Modus" {
                item.keyEquivalent = "q"
            }
        }
        return menu
    }

    // MARK: - Actions & Events

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            performToggleQuietCrisp()
            return
        }
        statusItem.menu = buildMenu()
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    private func handleMenuIntent(_ intent: FariMenu.DisplayMenuIntent) {
        if let nextSelection = try? FariMenu.update(quietSelectionState, intent) {
            quietSelectionState = nextSelection
        }
        switch intent {
        case .toggleQuietCrisp:
            performToggleQuietCrisp()
        case .selectPresetCrisp:
            apply(ModeSpec(preset: .crisp), rememberAsRestore: true)
        case .selectPresetCrisp60:
            apply(ModeSpec(preset: .crisp60), rememberAsRestore: true)
        case .selectPresetBalanced:
            apply(ModeSpec(preset: .balanced), rememberAsRestore: true)
        case .selectPresetQuiet100:
            apply(ModeSpec(preset: .quiet100), rememberAsRestore: true)
        case .selectPresetQuiet:
            apply(ModeSpec(preset: .quiet), rememberAsRestore: true)
        case .selectPresetIceCold:
            apply(ModeSpec(preset: .iceCold), rememberAsRestore: true)
        case .selectPresetNative4K:
            apply(ModeSpec(preset: .native4K), rememberAsRestore: true)
        case .selectDisplayMode(let key):
            if let spec = ModeSpec(modeKey: key) {
                apply(spec, rememberAsRestore: true)
            }
        case .toggleAutoLowPower:
            performToggleAutoLowPower()
        case .selectQuietChoice2560, .selectQuietChoice3008, .selectQuietChoice3360, .selectQuietChoice1920:
            performSelectQuietChoice(quietChoiceId(for: quietSelectionState))
        case .openDisplaySettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .quitApp:
            NSApp.terminate(nil)
        }
    }

    private func performToggleQuietCrisp() {
        guard let id = targetExternalDisplay(), let cur = CGDisplayCopyDisplayMode(id) else { return }
        let curSpec = ModeSpec(mode: cur)
        let atQuiet = (curSpec == quietPreset)
        let (_, targetSpec) = resolveToggleTargetSpec(for: curSpec)
        let succeeded = apply(targetSpec, rememberAsRestore: false)
        let shouldSaveRestore = (try? FariAppState.shouldSaveRestoreOnToggle(
            atQuiet: atQuiet,
            applySucceeded: succeeded
        )) ?? false
        if shouldSaveRestore {
            restorePreset = curSpec
        }
        if succeeded {
            let ev: FariAppState.DisplayEvent = atQuiet ? .switchToCrisp : .switchToQuiet
            displayPhase = (try? FariAppState.nextDisplayPhase(phase: displayPhase, event: ev)) ?? displayPhase
        }
    }

    private func performSelectQuietChoice(_ choice: FariAppState.QuietChoiceId) {
        let presetId = (try? FariAppState.quietChoicePreset(choice: choice)) ?? .quiet
        quietPreset = ModeSpec(preset: presetId)
        quietSelectionState = quietSelection(for: quietPreset)
        if (try? FariAppState.shouldResetRestoreToDefault(restoreEqualsNewQuiet: restorePreset == quietPreset)) == true {
            restorePreset = defaultCrisp
        }
        let effect = (try? FariAppState.quietPresetChangeEffect(
            autoLowPower: autoLowPower,
            lowPowerEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )) ?? .noOp
        switch effect {
        case .applyQuiet, .applyQuietAndSaveRestore:
            apply(quietPreset, rememberAsRestore: false)
        case .applyRestore:
            apply(restorePreset, rememberAsRestore: false)
        case .noOp:
            updateStatusButton()
        }
    }

    private func performToggleAutoLowPower() {
        autoLowPower.toggle()
        if autoLowPower {
            handlePowerStateChange()
        } else {
            updateStatusButton()
        }
    }

    func handleDisplayReconfiguration() {
        updateStatusButton()
    }

    func handlePowerStateChange() {
        updateStatusButton()
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let id = targetExternalDisplay(), let cur = CGDisplayCopyDisplayMode(id) else {
            _ = try? FariAppState.powerStateEffect(
                autoLowPower: autoLowPower,
                connected: false,
                lowPowerEnabled: lowPower,
                atQuiet: false
            )
            return
        }
        let curSpec = ModeSpec(mode: cur)
        let effect = (try? FariAppState.powerStateEffect(
            autoLowPower: autoLowPower,
            connected: true,
            lowPowerEnabled: lowPower,
            atQuiet: curSpec == quietPreset
        )) ?? .noOp
        switch effect {
        case .noOp:
            break
        case .applyQuiet:
            apply(quietPreset, rememberAsRestore: false)
        case .applyQuietAndSaveRestore:
            restorePreset = curSpec
            if apply(quietPreset, rememberAsRestore: false) {
                displayPhase = (try? FariAppState.nextDisplayPhase(phase: displayPhase, event: .enterLowPowerAuto)) ?? displayPhase
            }
        case .applyRestore:
            if apply(restorePreset, rememberAsRestore: false) {
                displayPhase = (try? FariAppState.nextDisplayPhase(phase: displayPhase, event: .exitLowPowerAuto)) ?? displayPhase
            }
        }
    }

    // MARK: - Persistence

    private func saveSpec(_ spec: ModeSpec, forKey key: String) {
        if let data = try? JSONEncoder().encode(spec) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func loadSpec(forKey key: String) -> ModeSpec? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ModeSpec.self, from: data)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
