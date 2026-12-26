import AppKit
import Carbon.HIToolbox

@MainActor
func checkGlobalShortcuts(_ desk: Desk) async throws {
    let suite = "io.github.moimksa.glidelingo.checks.keys." + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let defaults = ShortcutBindings.standard
    precondition(ShortcutBindings.load(from: store) == defaults)
    precondition(defaults[.input] == HotKey(kVK_ANSI_A, [.control, .shift]))
    precondition(defaults[.capture] == HotKey(kVK_ANSI_S, [.control, .shift]))
    precondition(defaults[.extract] == nil)
    precondition(HotKey(kVK_ANSI_K, []).problem != nil && HotKey(kVK_ANSI_K, [.shift]).problem != nil)
    precondition(HotKey(kVK_Return, [.command]).problem != nil)
    precondition(HotKey(kVK_F18, []).label == "F18" && HotKey(kVK_F18, []).problem == nil)
    let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    let codes = [kVK_ANSI_B, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_Y, kVK_ANSI_U]
    let keys = codes.map { HotKey($0, flags) }
    let editor = ShortcutRecorder(defaults)
    editor.begin(.extract, in: desk, window: desk.main)
    editor.receive(defaults[.capture]!)
    precondition(editor.recording == .extract && !editor.warning.isEmpty && editor.draft == defaults)
    editor.receive(HotKey(kVK_Escape, []))
    precondition(editor.recording == nil && desk.shortcutRecorder == nil && editor.draft == defaults)
    editor.begin(.input, in: desk, window: desk.main)
    editor.receive(HotKey(kVK_Delete, []))
    precondition(editor.draft[.input] == nil && desk.bindings == defaults)
    editor.reset()
    precondition(editor.draft == defaults)
    for (i, action) in TranslationShortcut.allCases.enumerated() {
        editor.begin(action, in: desk, window: desk.main)
        editor.receive(keys[i])
        precondition(editor.draft[action] == keys[i] && editor.recording == nil)
    }
    let chosen = editor.draft
    try desk.saveSettings(desk.preferences, shortcuts: chosen, store: store)
    precondition(desk.bindings == chosen && ShortcutBindings.load(from: store) == chosen)
    print("PASS record, clear, cancel, restore, duplicate and modifier validation, save and reload")

    for (i, action) in TranslationShortcut.allCases.enumerated() {
        let combo = keys[i]
        let local = NSEvent.keyEvent(
            with: .keyDown, location: .zero,
            modifierFlags: flags.union(.capsLock), timestamp: 0, windowNumber: desk.main.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
            keyCode: UInt16(combo.code))!
        precondition(desk.localShortcut(local) == action)
        precondition(desk.menuLabel(action).contains(combo.label))
        try await dispatchHotKey(combo)
        switch action {
        case .input: precondition(desk.main.isVisible && desk.capturesRequested == 0)
        case .capture: precondition(desk.capturesRequested == 1 && !desk.lastCaptureWasTextOnly)
        case .extract: precondition(desk.capturesRequested == 2 && desk.lastCaptureWasTextOnly)
        }
    }
    let original = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.control, .shift], timestamp: 0,
        windowNumber: desk.main.windowNumber, context: nil, characters: "A", charactersIgnoringModifiers: "A",
        isARepeat: false, keyCode: UInt16(kVK_ANSI_A))!
    precondition(desk.localShortcut(original) == nil)
    print("PASS all three custom shortcuts, foreground dispatch, menu labels and old mapping removal")

    var swapped = chosen
    swapped[.input] = chosen[.capture]
    swapped[.capture] = chosen[.input]
    try desk.saveSettings(desk.preferences, shortcuts: swapped, store: store)
    try await dispatchHotKey(keys[0])
    precondition(desk.capturesRequested == 3)
    var conflict = swapped
    conflict[.input] = keys[3]
    conflict[.capture] = keys[4]
    let blocker = HotKeyRegistry()
    var busy = defaults
    busy[.input] = keys[4]
    busy[.capture] = nil
    try blocker.replace(with: busy) {}
    do {
        try desk.saveSettings(desk.preferences, shortcuts: conflict, store: store)
        fatalError("Accepted a combination owned by another handler")
    } catch {
        precondition(desk.bindings == swapped && ShortcutBindings.load(from: store) == swapped)
        precondition(error.localizedDescription.contains(keys[4].label))
    }
    try await dispatchHotKey(keys[0])
    precondition(desk.capturesRequested == 4)
    blocker.stop()
    try desk.saveSettings(desk.preferences, shortcuts: conflict, store: store)
    print("PASS key swaps, failed registration rollback, retry and reuse")
    var cleared = chosen
    for action in TranslationShortcut.allCases { cleared[action] = nil }
    try desk.saveSettings(desk.preferences, shortcuts: cleared, store: store)
    try await dispatchHotKey(keys[4])
    precondition(desk.capturesRequested == 4 && ShortcutBindings.load(from: store) == cleared)
    precondition(desk.menuLabel(.input) == TranslationShortcut.input.title)
    // Another running copy may already own the stock shortcuts at launch.
    try defaults.save(to: store)
    desk.restoreShortcuts(from: store)
    precondition(desk.bindings == defaults)
    if !desk.unavailable.contains(.input) { precondition(desk.localShortcut(original) == .input) }
    desk.main.orderOut(nil)
    desk.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    print("PASS disabled shortcuts, stale event discard and default restoration")
    fflush(stdout)
}

/// Exercise the actual Carbon handler without generating a system keystroke.
@MainActor private func dispatchHotKey(_ combo: HotKey) async throws {
    var event: EventRef?
    precondition(
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event) == noErr)
    guard let event else { fatalError("Event not created") }
    defer { ReleaseEvent(event) }
    var key = EventHotKeyID(signature: HotKeyRegistry.signature, id: combo.eventID)
    precondition(
        SetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &key) == noErr)
    precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
    try await Task.sleep(nanoseconds: 50_000_000)
}
