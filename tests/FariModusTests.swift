import AppKit
import Foundation

@MainActor
private var passedAssertions = 0
@MainActor
private var failedMessages: [String] = []

@MainActor
private func check(_ condition: @autoclosure () throws -> Bool, _ message: String, file: StaticString = #fileID, line: UInt = #line) {
    do {
        if try condition() {
            passedAssertions += 1
        } else {
            failedMessages.append("\(file):\(line): FAIL: \(message)")
        }
    } catch {
        failedMessages.append("\(file):\(line): FAIL (threw \(error)): \(message)")
    }
}

@MainActor
private func checkThrows<E: Error>(_ errorType: E.Type, _ message: String, file: StaticString = #fileID, line: UInt = #line, _ body: () throws -> Void) {
    do {
        try body()
        failedMessages.append("\(file):\(line): FAIL (expected throw \(errorType)): \(message)")
    } catch is E {
        passedAssertions += 1
    } catch {
        failedMessages.append("\(file):\(line): FAIL (unexpected error \(error)): \(message)")
    }
}

// MARK: - 1. FariAppState Tests

@MainActor
private func testAppStatePresetsAndClassification() throws {
    let crisp = try FariAppState.presetSpec(preset: .crisp)
    check(crisp.width == 3360 && crisp.height == 1890 && crisp.hiDpi == true && crisp.refreshHz == 100, "Crisp spec")

    let crisp60 = try FariAppState.presetSpec(preset: .crisp60)
    check(crisp60.width == 3360 && crisp60.height == 1890 && crisp60.hiDpi == true && crisp60.refreshHz == 60, "Crisp60 spec")

    let balanced = try FariAppState.presetSpec(preset: .balanced)
    check(balanced.width == 3008 && balanced.height == 1692 && balanced.hiDpi == true && balanced.refreshHz == 60, "Balanced spec")

    let quiet100 = try FariAppState.presetSpec(preset: .quiet100)
    check(quiet100.width == 2560 && quiet100.height == 1440 && quiet100.hiDpi == true && quiet100.refreshHz == 100, "Quiet100 spec")

    let quiet = try FariAppState.presetSpec(preset: .quiet)
    check(quiet.width == 2560 && quiet.height == 1440 && quiet.hiDpi == true && quiet.refreshHz == 60, "Quiet spec")

    let iceCold = try FariAppState.presetSpec(preset: .iceCold)
    check(iceCold.width == 1920 && iceCold.height == 1080 && iceCold.hiDpi == true && iceCold.refreshHz == 60, "IceCold spec")

    let native4K = try FariAppState.presetSpec(preset: .native4K)
    check(native4K.width == 3840 && native4K.height == 2160 && native4K.hiDpi == false && native4K.refreshHz == 60, "Native4K spec")

    check(try FariAppState.quietChoicePreset(choice: .quiet2560) == .quiet, "Quiet2560 -> Quiet")
    check(try FariAppState.quietChoicePreset(choice: .balanced3008) == .balanced, "Balanced3008 -> Balanced")
    check(try FariAppState.quietChoicePreset(choice: .crisp3360) == .crisp60, "Crisp3360 -> Crisp60")
    check(try FariAppState.quietChoicePreset(choice: .iceCold1920) == .iceCold, "IceCold1920 -> IceCold")

    check(try FariAppState.classifyPreset(width: 3360, height: 1890, hiDpi: true, refreshHz: 100) == .crisp, "classify Crisp")
    check(try FariAppState.classifyPreset(width: 3360, height: 1890, hiDpi: true, refreshHz: 60) == .crisp60, "classify Crisp60")
    check(try FariAppState.classifyPreset(width: 3008, height: 1692, hiDpi: true, refreshHz: 60) == .balanced, "classify Balanced")
    check(try FariAppState.classifyPreset(width: 2560, height: 1440, hiDpi: true, refreshHz: 100) == .quiet100, "classify Quiet100")
    check(try FariAppState.classifyPreset(width: 2560, height: 1440, hiDpi: true, refreshHz: 60) == .quiet, "classify Quiet")
    check(try FariAppState.classifyPreset(width: 1920, height: 1080, hiDpi: true, refreshHz: 60) == .iceCold, "classify IceCold")
    check(try FariAppState.classifyPreset(width: 3840, height: 2160, hiDpi: false, refreshHz: 60) == .native4K, "classify Native4K")
    check(try FariAppState.classifyPreset(width: 3840, height: 2160, hiDpi: true, refreshHz: 60) == .custom, "classify 4K HiDPI -> Custom")
    check(try FariAppState.classifyPreset(width: 2048, height: 1152, hiDpi: true, refreshHz: 60) == .custom, "classify unknown -> Custom")

    check(try FariAppState.classifyRefreshTier(refreshHz: 1) == .low, "1 Hz -> Low")
    check(try FariAppState.classifyRefreshTier(refreshHz: 60) == .low, "60 Hz -> Low")
    check(try FariAppState.classifyRefreshTier(refreshHz: 61) == .standard, "61 Hz -> Standard")
    check(try FariAppState.classifyRefreshTier(refreshHz: 90) == .standard, "90 Hz -> Standard")
    check(try FariAppState.classifyRefreshTier(refreshHz: 91) == .high, "91 Hz -> High")
    check(try FariAppState.classifyRefreshTier(refreshHz: 100) == .high, "100 Hz -> High")
    check(try FariAppState.classifyRefreshTier(refreshHz: 480) == .high, "480 Hz -> High")

    checkThrows(FariAppState.FariError.self, "0 Hz rejected") {
        _ = try FariAppState.classifyRefreshTier(refreshHz: 0)
    }
    checkThrows(FariAppState.FariError.self, "481 Hz rejected") {
        _ = try FariAppState.classifyRefreshTier(refreshHz: 481)
    }
}

@MainActor
private func testAppStateThroughputAndThermalRules() throws {
    let crispPps = try FariAppState.pixelsPerSecond(width: 3360, height: 1890, hiDpi: true, refreshHz: 100)
    let crisp60Pps = try FariAppState.pixelsPerSecond(width: 3360, height: 1890, hiDpi: true, refreshHz: 60)
    let balancedPps = try FariAppState.pixelsPerSecond(width: 3008, height: 1692, hiDpi: true, refreshHz: 60)
    let quiet100Pps = try FariAppState.pixelsPerSecond(width: 2560, height: 1440, hiDpi: true, refreshHz: 100)
    let quietPps = try FariAppState.pixelsPerSecond(width: 2560, height: 1440, hiDpi: true, refreshHz: 60)
    let iceColdPps = try FariAppState.pixelsPerSecond(width: 1920, height: 1080, hiDpi: true, refreshHz: 60)
    let native4KPps = try FariAppState.pixelsPerSecond(width: 3840, height: 2160, hiDpi: false, refreshHz: 60)

    check(crispPps == 2_540_160_000, "Crisp pps exact")
    check(quietPps == 884_736_000, "Quiet pps exact")
    check(iceColdPps == 497_664_000, "IceCold pps exact")
    check(native4KPps == 497_664_000, "Native4K pps exact")

    check(try FariAppState.savingsPercent(modePps: crispPps, baselinePps: crispPps) == 0, "Crisp savings 0%")
    check(try FariAppState.savingsPercent(modePps: crisp60Pps, baselinePps: crispPps) == 40, "Crisp60 savings 40%")
    check(try FariAppState.savingsPercent(modePps: balancedPps, baselinePps: crispPps) == 52, "Balanced savings 52%")
    check(try FariAppState.savingsPercent(modePps: quiet100Pps, baselinePps: crispPps) == 42, "Quiet100 savings 42%")
    check(try FariAppState.savingsPercent(modePps: quietPps, baselinePps: crispPps) == 65, "Quiet savings 65%")
    check(try FariAppState.savingsPercent(modePps: iceColdPps, baselinePps: crispPps) == 80, "IceCold savings 80%")
    check(try FariAppState.savingsPercent(modePps: native4KPps, baselinePps: crispPps) == 80, "Native4K savings 80%")
    check(try FariAppState.savingsPercent(modePps: 500, baselinePps: 0) == 0, "Zero baseline -> 0%")
    check(try FariAppState.savingsPercent(modePps: 200, baselinePps: 100) == 0, "Mode > baseline -> 0%")
    check(try FariAppState.savingsPercent(modePps: 1, baselinePps: 3) == 67, "Odd baseline rounding")

    checkThrows(FariAppState.FariError.self, "savingsPercent upper bound enforced") {
        _ = try FariAppState.savingsPercent(modePps: 1_000_000_000_001, baselinePps: 1_000_000_000_000)
    }

    // Quiet mode detection
    check(try FariAppState.isQuietMode(matchesQuietPreset: true, width: 3360, height: 1890, hiDpi: true, refreshHz: 100) == true, "Explicit quiet preset match wins")
    check(try FariAppState.isQuietMode(matchesQuietPreset: false, width: 2560, height: 1440, hiDpi: true, refreshHz: 60) == true, "Default quiet threshold inclusive")
    check(try FariAppState.isQuietMode(matchesQuietPreset: false, width: 2560, height: 1440, hiDpi: true, refreshHz: 61) == false, "61 Hz not quiet")
    check(try FariAppState.isQuietMode(matchesQuietPreset: false, width: 3008, height: 1692, hiDpi: true, refreshHz: 60) == false, "Balanced > default quiet pps")
    check(try FariAppState.isQuietMode(matchesQuietPreset: false, width: 1920, height: 1080, hiDpi: true, refreshHz: 60) == true, "IceCold is quiet")
    check(try FariAppState.isQuietMode(matchesQuietPreset: false, width: 3840, height: 2160, hiDpi: false, refreshHz: 60) == true, "Native4K 1x @ 60 is quiet")

    // Thermal profile classification
    check(try FariAppState.classifyThermalProfile(width: 1920, height: 1080, hiDpi: true, refreshHz: 60) == .iceCold, "IceCold thermal profile")
    check(try FariAppState.classifyThermalProfile(width: 2560, height: 1440, hiDpi: true, refreshHz: 60) == .quiet, "Quiet thermal profile")
    check(try FariAppState.classifyThermalProfile(width: 3008, height: 1692, hiDpi: true, refreshHz: 60) == .balanced, "Balanced thermal profile")
    check(try FariAppState.classifyThermalProfile(width: 3360, height: 1890, hiDpi: true, refreshHz: 100) == .fullPerformance, "FullPerformance thermal profile")

    // All Modes width filter & Status icon selection
    check(try FariAppState.shouldIncludeAllMode(width: 1279) == false, "1279 excluded from All Modes")
    check(try FariAppState.shouldIncludeAllMode(width: 1280) == true, "1280 included in All Modes")
    check(try FariAppState.statusIconKind(connected: false, isQuiet: false) == .disconnected, "Disconnected icon")
    check(try FariAppState.statusIconKind(connected: false, isQuiet: true) == .disconnected, "Disconnected overrides quiet")
    check(try FariAppState.statusIconKind(connected: true, isQuiet: true) == .quietSnowflake, "Quiet snowflake icon")
    check(try FariAppState.statusIconKind(connected: true, isQuiet: false) == .activeDisplay, "Active display icon")
}

@MainActor
private func testAppStateTransitionsAndPowerRules() throws {
    check(try FariAppState.resolveToggleVerb(atQuiet: false) == .switchToQuiet, "Not quiet -> SwitchToQuiet")
    check(try FariAppState.resolveToggleVerb(atQuiet: true) == .restore, "At quiet -> Restore")

    check(try FariAppState.resolveToggleTarget(atQuiet: false, restoreEqualsQuiet: false) == .quietPreset, "Toggle -> QuietPreset")
    check(try FariAppState.resolveToggleTarget(atQuiet: false, restoreEqualsQuiet: true) == .quietPreset, "Toggle -> QuietPreset even if restore==quiet")
    check(try FariAppState.resolveToggleTarget(atQuiet: true, restoreEqualsQuiet: false) == .restorePreset, "Restore -> RestorePreset")
    check(try FariAppState.resolveToggleTarget(atQuiet: true, restoreEqualsQuiet: true) == .defaultCrisp, "Restore fallback -> DefaultCrisp")

    check(try FariAppState.shouldSaveRestoreOnToggle(atQuiet: false, applySucceeded: true) == true, "Save restore when entering quiet succeeds")
    check(try FariAppState.shouldSaveRestoreOnToggle(atQuiet: false, applySucceeded: false) == false, "Do not save restore on failed apply")
    check(try FariAppState.shouldSaveRestoreOnToggle(atQuiet: true, applySucceeded: true) == false, "Do not overwrite restore when restoring")

    check(try FariAppState.shouldRememberRestoreOnApply(rememberRequested: true, targetIsQuiet: false, applySucceeded: true) == true, "Remember non-quiet manual pick")
    check(try FariAppState.shouldRememberRestoreOnApply(rememberRequested: true, targetIsQuiet: true, applySucceeded: true) == false, "Never remember quiet as restore")
    check(try FariAppState.shouldRememberRestoreOnApply(rememberRequested: false, targetIsQuiet: false, applySucceeded: true) == false, "Skip when remember not requested")

    check(try FariAppState.shouldResetRestoreToDefault(restoreEqualsNewQuiet: true) == true, "Reset restore when colliding with new quiet")
    check(try FariAppState.shouldResetRestoreToDefault(restoreEqualsNewQuiet: false) == false, "Keep restore when distinct")

    check(try FariAppState.quietPresetChangeEffect(autoLowPower: true, lowPowerEnabled: true) == .applyQuiet, "Re-apply quiet when Auto Low Power active")
    check(try FariAppState.quietPresetChangeEffect(autoLowPower: true, lowPowerEnabled: false) == .noOp, "No-op when Low Power off")
    check(try FariAppState.quietPresetChangeEffect(autoLowPower: false, lowPowerEnabled: true) == .noOp, "No-op when Auto Low Power off")

    // Exhaustive 16-case truth table for powerStateEffect
    for autoLow in [false, true] {
        for connected in [false, true] {
            for lowPower in [false, true] {
                for atQuiet in [false, true] {
                    let actual = try FariAppState.powerStateEffect(
                        autoLowPower: autoLow,
                        connected: connected,
                        lowPowerEnabled: lowPower,
                        atQuiet: atQuiet
                    )
                    let expected: FariAppState.PowerEffect
                    if !autoLow || !connected {
                        expected = .noOp
                    } else if lowPower && !atQuiet {
                        expected = .applyQuietAndSaveRestore
                    } else if !lowPower && atQuiet {
                        expected = .applyRestore
                    } else {
                        expected = .noOp
                    }
                    check(actual == expected, "powerStateEffect(\(autoLow), \(connected), \(lowPower), \(atQuiet))")
                }
            }
        }
    }

    // DisplayPhase state machine sequence
    var phase = FariAppState.DisplayPhase.disconnected
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .switchToQuiet)
    check(phase == .disconnected, "Disconnected ignores SwitchToQuiet")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .connectCrisp)
    check(phase == .activeCrisp, "ConnectCrisp -> ActiveCrisp")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .enterLowPowerAuto)
    check(phase == .activeQuiet, "EnterLowPowerAuto -> ActiveQuiet")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .exitLowPowerAuto)
    check(phase == .activeCrisp, "ExitLowPowerAuto -> ActiveCrisp")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .switchToQuiet)
    check(phase == .activeQuiet, "SwitchToQuiet -> ActiveQuiet")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .disconnect)
    check(phase == .disconnected, "Disconnect -> Disconnected")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .connectQuiet)
    check(phase == .activeQuiet, "ConnectQuiet -> ActiveQuiet")
    phase = try FariAppState.nextDisplayPhase(phase: phase, event: .switchToCrisp)
    check(phase == .activeCrisp, "SwitchToCrisp -> ActiveCrisp")
}

// MARK: - 2. FariMenu Surface, MachineStore, & AppKit NSMenu Tests

@MainActor
private func testMenuMachineAndCodecs() throws {
    check(FariMenu.fariTarget == "swift", "FariMenu target is swift")
    check(FariMenu.fariABI == "fari.html/2", "FariMenu ABI is fari.html/2")
    check(FariMenu.fariProfile == "dashboard-v1", "FariMenu profile is dashboard-v1")
    check(!FariMenu.sourceSHA256.isEmpty && !FariMenu.fariContractSHA256.isEmpty, "FariMenu digests populated")

    let store = FariMenu.MachineStore()
    check(store.state == .quiet2560, "Initial QuietPresetSelection is Quiet2560")

    check(store.send(.selectQuietChoice3008) == true, "SelectQuietChoice3008 accepted")
    check(store.state == .balanced3008, "State transitions to Balanced3008")

    // Non-quiet intents must preserve quiet selection state.
    check(store.send(.toggleQuietCrisp) == true, "ToggleQuietCrisp accepted")
    check(store.state == .balanced3008, "ToggleQuietCrisp preserves state")
    check(store.send(.selectPresetCrisp) == true, "SelectPresetCrisp accepted")
    check(store.state == .balanced3008, "SelectPresetCrisp preserves state")
    check(store.send(.selectDisplayMode(key: "3360x1890x1x100")) == true, "SelectDisplayMode accepted")
    check(store.state == .balanced3008, "SelectDisplayMode preserves state")
    check(store.send(.toggleAutoLowPower) == true, "ToggleAutoLowPower accepted")
    check(store.state == .balanced3008, "ToggleAutoLowPower preserves state")
    check(store.send(.openDisplaySettings) == true, "OpenDisplaySettings accepted")
    check(store.state == .balanced3008, "OpenDisplaySettings preserves state")
    check(store.send(.quitApp) == true, "QuitApp accepted")
    check(store.state == .balanced3008, "QuitApp preserves state")

    check(store.send(.selectQuietChoice3360) == true && store.state == .crisp3360, "Transition to Crisp3360")
    check(store.send(.selectQuietChoice1920) == true && store.state == .iceCold1920, "Transition to IceCold1920")
    store.reset()
    check(store.state == .quiet2560, "MachineStore.reset restores Quiet2560")

    // Strict JSON codec round-trips
    let encodedState = try FariMenu.encodeState(.crisp3360)
    check(try FariMenu.decodeState(encodedState) == .crisp3360, "QuietPresetSelection JSON round-trip")

    let modeIntent = FariMenu.DisplayMenuIntent.selectDisplayMode(key: "2560x1440x1x60")
    let encodedIntent = try FariMenu.encodeIntent(modeIntent)
    check(try FariMenu.decodeIntent(encodedIntent) == modeIntent, "DisplayMenuIntent JSON round-trip")
}

private func makeConnectedModel(
    toggleDisabled: Bool,
    hasError: Bool,
    autoLowPower: Bool,
    allModes: [FariMenu.AllModeRow],
    quietAvailable: Bool = true
) -> FariMenu.DisplayMenuModel {
    let data = FariMenu.ConnectedMenuData(
        displayName: "Studio Display",
        nowSummary: "Now: 3360×1890 HiDPI @ 100 Hz (renders 6720×3780)",
        powerSummary: "Low Power Mode: Off  ·  ⌥-click icon to toggle",
        hasError: hasError,
        errorText: hasError ? "Last error: Mode unavailable" : "",
        toggleTitle: "Switch to Quiet: 2560×1440 @ 60 Hz",
        toggleDisabled: toggleDisabled,
        presetCrisp: FariMenu.PresetRow(available: true, selected: true, label: "Crisp — 3360×1890 @ 100 Hz"),
        presetCrisp60: FariMenu.PresetRow(available: true, selected: false, label: "Crisp (60 Hz) — 3360×1890 @ 60 Hz  (−40% px/s, same layout)"),
        presetBalanced: FariMenu.PresetRow(available: false, selected: false, label: "Balanced — 3008×1692 @ 60 Hz"),
        presetQuiet100: FariMenu.PresetRow(available: true, selected: false, label: "Quiet (100 Hz) — 2560×1440 @ 100 Hz  (−42% px/s)"),
        presetQuiet: FariMenu.PresetRow(available: true, selected: false, label: "Quiet — 2560×1440 @ 60 Hz  (−65% px/s)"),
        presetIceCold: FariMenu.PresetRow(available: false, selected: false, label: "Ice Cold — 1920×1080 @ 60 Hz"),
        presetNative4k: FariMenu.PresetRow(available: true, selected: false, label: "Native 4K — 3840×2160 @ 60 Hz  (−80% px/s, tiny UI)"),
        allModes: allModes,
        quiet2560: FariMenu.QuietChoiceRow(available: quietAvailable, selected: true, label: "2560×1440 @ 60 Hz (Quiet)"),
        quiet3008: FariMenu.QuietChoiceRow(available: quietAvailable, selected: false, label: "3008×1692 @ 60 Hz (Balanced)"),
        quiet3360: FariMenu.QuietChoiceRow(available: false, selected: false, label: "3360×1890 @ 60 Hz (no reflow)"),
        quiet1920: FariMenu.QuietChoiceRow(available: quietAvailable, selected: false, label: "1920×1080 HiDPI @ 60 Hz (Ice Cold)")
    )
    return FariMenu.DisplayMenuModel(connection: .connected(data: data), autoLowPower: autoLowPower)
}

@MainActor
private func assertDisabledNodesHaveNoBindings(_ nodes: [FariMenu.Node]) {
    for node in nodes {
        if node.kind == .button && node.disabled {
            check(node.bindingSlot == nil, "Disabled button '\(node.label ?? node.key)' must have nil bindingSlot")
        }
        assertDisabledNodesHaveNoBindings(node.children)
    }
}

@MainActor
private func testMenuRenderAndBuildNSMenu() throws {
    _ = NSApplication.shared

    // 1. Disconnected menu structure, checkmarks, and intent dispatch
    let discModel = FariMenu.DisplayMenuModel(connection: .disconnected, autoLowPower: true)
    let discFrame = try FariMenu.render(discModel)
    assertDisabledNodesHaveNoBindings(discFrame.nodes)
    check(discFrame.bindings.count == 3, "Disconnected menu has exactly 3 action bindings")

    var discFired: [FariMenu.DisplayMenuIntent] = []
    let discMenu = FariMenu.buildNSMenu(from: discFrame, title: "Modus") { discFired.append($0) }
    check(discMenu.items.count == 6, "Disconnected NSMenu has 6 items")
    check(discMenu.items[0].title == "No external display connected" && !discMenu.items[0].isEnabled && discMenu.items[0].action == nil, "Disconnected header disabled")
    check(discMenu.items[1].isSeparatorItem, "Disconnected separator 1")
    check(discMenu.items[2].title == "Auto-switch with Low Power Mode" && discMenu.items[2].state == .on && discMenu.items[2].isEnabled, "Auto Low Power checked")
    check(discMenu.items[3].isSeparatorItem, "Disconnected separator 2")
    check(discMenu.items[4].title == "Open Display Settings..." && discMenu.items[4].isEnabled, "Open Display Settings enabled")
    check(discMenu.items[5].title == "Quit Modus" && discMenu.items[5].isEnabled, "Quit enabled")

    discMenu.performActionForItem(at: 2)
    discMenu.performActionForItem(at: 4)
    discMenu.performActionForItem(at: 5)
    check(discFired == [.toggleAutoLowPower, .openDisplaySettings, .quitApp], "Disconnected intents dispatched in order")

    // Disconnected with autoLowPower == false -> unchecked
    let discOffMenu = FariMenu.buildNSMenu(
        from: try FariMenu.render(FariMenu.DisplayMenuModel(connection: .disconnected, autoLowPower: false)),
        title: "Modus"
    ) { _ in }
    check(discOffMenu.items[2].state == .off, "Auto Low Power unchecked when false")

    // 2. Connected menu with disabled toggle + error banner + presets + submenus
    let sampleModes = [
        FariMenu.AllModeRow(key: "3360x1890x1x100", label: "3360×1890 HiDPI @ 100 Hz  [6720×3780]", selected: true),
        FariMenu.AllModeRow(key: "2560x1440x1x60", label: "2560×1440 HiDPI @ 60 Hz  [5120×2880]", selected: false),
    ]
    let disabledToggleModel = makeConnectedModel(
        toggleDisabled: true,
        hasError: true,
        autoLowPower: false,
        allModes: sampleModes
    )
    let encodedModel = try FariMenu.encodeModel(disabledToggleModel)
    check(try FariMenu.decodeModel(encodedModel) == disabledToggleModel, "Connected DisplayMenuModel JSON round-trip")

    let frame = try FariMenu.render(disabledToggleModel)
    assertDisabledNodesHaveNoBindings(frame.nodes)
    check(!frame.bindings.contains(where: { $0.intent == .toggleQuietCrisp }), "Disabled toggle emits ZERO ToggleQuietCrisp bindings")

    var fired: [FariMenu.DisplayMenuIntent] = []
    let menu = FariMenu.buildNSMenu(from: frame, title: "Modus") { fired.append($0) }

    // Error banner visible and disabled
    if let errItem = menu.items.first(where: { $0.title == "Last error: Mode unavailable" }) {
        check(!errItem.isEnabled && errItem.action == nil, "Error banner is non-interactive")
    } else {
        check(false, "Error banner missing when hasError == true")
    }

    // Disabled toggle item must have isEnabled == false and nil action
    if let toggleItem = menu.items.first(where: { $0.title.hasPrefix("Switch to Quiet:") }) {
        check(!toggleItem.isEnabled && toggleItem.action == nil, "Disabled toggle NSMenuItem has isEnabled=false and nil action")
    } else {
        check(false, "Toggle item missing")
    }

    // Unavailable presets omitted; selected preset checked (.on); unselected (.off)
    check(!menu.items.contains(where: { $0.title.hasPrefix("Balanced —") }), "Unavailable Balanced preset omitted")
    check(!menu.items.contains(where: { $0.title.hasPrefix("Ice Cold —") }), "Unavailable Ice Cold preset omitted")
    if let crispIdx = menu.items.firstIndex(where: { $0.title.hasPrefix("Crisp —") }) {
        check(menu.items[crispIdx].state == .on && menu.items[crispIdx].isEnabled, "Active Crisp preset checked & enabled")
        menu.performActionForItem(at: crispIdx)
        check(fired.last == .selectPresetCrisp, "Crisp preset dispatches .selectPresetCrisp")
    } else {
        check(false, "Crisp preset missing")
    }
    if let quietItem = menu.items.first(where: { $0.title.hasPrefix("Quiet —") }) {
        check(quietItem.state == .off && quietItem.isEnabled, "Inactive Quiet preset unchecked & enabled")
    } else {
        check(false, "Quiet preset missing")
    }

    // All Modes submenu checked/unchecked + SelectDisplayMode(key:)
    if let allItem = menu.items.first(where: { $0.title == "All Modes" }), let allSub = allItem.submenu {
        check(allItem.isEnabled, "Non-empty All Modes submenu enabled")
        check(allSub.items.count == 2, "All Modes submenu has 2 entries")
        check(allSub.items[0].state == .on, "Active All Modes entry checked")
        check(allSub.items[1].state == .off, "Inactive All Modes entry unchecked")
        allSub.performActionForItem(at: 1)
        check(fired.last == .selectDisplayMode(key: "2560x1440x1x60"), "All Modes dispatches exact mode key")
    } else {
        check(false, "All Modes submenu missing")
    }

    // Quiet Preset submenu checked/unchecked + SelectQuietChoice*
    if let quietRoot = menu.items.first(where: { $0.title == "Quiet Preset" }), let quietSub = quietRoot.submenu {
        check(quietRoot.isEnabled, "Non-empty Quiet Preset submenu enabled")
        check(quietSub.items.count == 3, "Quiet Preset submenu renders only 3 available choices")
        check(quietSub.items[0].state == .on, "Active Quiet choice checked")
        check(quietSub.items[1].state == .off, "Inactive Quiet choice unchecked")
        quietSub.performActionForItem(at: 1)
        check(fired.last == .selectQuietChoice3008, "Quiet Preset choice dispatches .selectQuietChoice3008")
    } else {
        check(false, "Quiet Preset submenu missing")
    }

    // 3. Connected menu with enabled toggle, no error, and empty submenus -> submenus disabled
    let enabledToggleModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: true,
        allModes: [],
        quietAvailable: false
    )
    let frame2 = try FariMenu.render(enabledToggleModel)
    check(frame2.bindings.contains(where: { $0.intent == .toggleQuietCrisp }), "Enabled toggle emits ToggleQuietCrisp binding")

    var fired2: [FariMenu.DisplayMenuIntent] = []
    let menu2 = FariMenu.buildNSMenu(from: frame2, title: "Modus") { fired2.append($0) }
    check(!menu2.items.contains(where: { $0.title.hasPrefix("Last error:") }), "No error banner when hasError == false")
    if let toggleIdx = menu2.items.firstIndex(where: { $0.title.hasPrefix("Switch to Quiet:") }) {
        check(menu2.items[toggleIdx].isEnabled && menu2.items[toggleIdx].action != nil, "Enabled toggle item clickable")
        menu2.performActionForItem(at: toggleIdx)
        check(fired2 == [.toggleQuietCrisp], "Enabled toggle dispatches .toggleQuietCrisp")
    } else {
        check(false, "Enabled toggle item missing")
    }
    if let allItem = menu2.items.first(where: { $0.title == "All Modes" }) {
        check(!allItem.isEnabled, "Empty All Modes submenu is automatically disabled")
    } else {
        check(false, "All Modes item missing")
    }
    if let quietRoot = menu2.items.first(where: { $0.title == "Quiet Preset" }) {
        check(!quietRoot.isEnabled, "Empty Quiet Preset submenu is automatically disabled")
    } else {
        check(false, "Quiet Preset item missing")
    }

    // 4. Strict Fari boundary & budget rejections
    let blankLabelModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: false,
        allModes: [FariMenu.AllModeRow(key: "1920x1080x1x60", label: "   ", selected: false)]
    )
    checkThrows(FariMenu.SurfaceError.self, "Blank accessible label rejected") {
        _ = try FariMenu.render(blankLabelModel)
    }

    let crLabelModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: false,
        allModes: [FariMenu.AllModeRow(key: "1920x1080x1x60", label: "Bad\rLabel", selected: false)]
    )
    checkThrows(FariMenu.SurfaceError.self, "Carriage return in label rejected") {
        _ = try FariMenu.render(crLabelModel)
    }

    let dupKeyModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: false,
        allModes: [
            FariMenu.AllModeRow(key: "dup-key", label: "Mode A", selected: false),
            FariMenu.AllModeRow(key: "dup-key", label: "Mode B", selected: false),
        ]
    )
    checkThrows(FariMenu.SurfaceError.self, "Duplicate AllModeRow key rejected") {
        _ = try FariMenu.render(dupKeyModel)
    }

    let reservedKeyModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: false,
        allModes: [FariMenu.AllModeRow(key: "@bad", label: "Mode A", selected: false)]
    )
    checkThrows(FariMenu.SurfaceError.self, "@-prefixed AllModeRow key rejected") {
        _ = try FariMenu.render(reservedKeyModel)
    }

    let overBudgetModes = (0..<49).map { idx in
        FariMenu.AllModeRow(key: "mode-\(idx)", label: "Mode \(idx)", selected: false)
    }
    let overBudgetModel = makeConnectedModel(
        toggleDisabled: false,
        hasError: false,
        autoLowPower: false,
        allModes: overBudgetModes
    )
    checkThrows(FariMenu.SurfaceError.self, "Window>48 AllModeRow entries rejected") {
        _ = try FariMenu.render(overBudgetModel)
    }
}

// MARK: - Runner

@main
enum FariModusTestRunner {
    @MainActor
    static func main() {
        do {
            try testAppStatePresetsAndClassification()
            try testAppStateThroughputAndThermalRules()
            try testAppStateTransitionsAndPowerRules()
            try testMenuMachineAndCodecs()
            try testMenuRenderAndBuildNSMenu()
        } catch {
            failedMessages.append("UNCAUGHT ERROR: \(error)")
        }

        if failedMessages.isEmpty {
            print("PASS: FariModusTests (\(passedAssertions) assertions)")
            exit(0)
        } else {
            for msg in failedMessages {
                fputs("\(msg)\n", stderr)
            }
            fputs("FAIL: \(failedMessages.count) failure(s), \(passedAssertions) passed\n", stderr)
            exit(1)
        }
    }
}
