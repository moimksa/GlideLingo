import AppKit
import Carbon.HIToolbox

@MainActor func checkDraftAndShortcuts(_ desk: Desk) async throws {
    let store = LocalPreferences.standard
    defer { try? FileManager.default.removeItem(at: LocalPreferences.testFolder) }
    try store.save(.fixture("test-only"))
    let original = "  Keep the breaks.\n第二行，🪴  \n"
    desk.input = original
    desk.target = .zh
    desk.input += "!"
    desk.main.performClose(nil)
    let first = try store.lastTranslation()
    precondition(first?.input == original + "!" && first?.output == "")
    let reopened = Desk()
    reopened.restoreDraft()
    precondition(
        reopened.input == desk.input && reopened.target == .zh && reopened.output.isEmpty && !reopened.busy)
    let filename = LocalPreferences.testFolder.appendingPathComponent("last-translation.json")
    let attrs = try FileManager.default.attributesOfItem(atPath: filename.path)
    precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    desk.output = "译文\n例子"
    let relaunched = Desk()
    relaunched.restoreDraft()
    precondition(
        relaunched.input == desk.input && relaunched.output == desk.output && relaunched.target == .zh)
    desk.input = "After editing"
    try await Task.sleep(nanoseconds: 450_000_000)
    let edited = try store.lastTranslation()
    precondition(edited?.output == "" && edited?.input == desk.input && desk.output.isEmpty)
    desk.output = "编辑之后"
    desk.target = .en
    let switched = try store.lastTranslation()
    precondition(switched?.output == "" && switched?.language == Target.en.rawValue)
    desk.input = "quit immediately"
    desk.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    let quit = try store.lastTranslation()
    precondition(quit?.input == desk.input)
    desk.input = "not yet saved"
    desk.newTranslation()
    try await Task.sleep(nanoseconds: 400_000_000)
    let empty = try store.lastTranslation()
    let apiKey = try store.load().selected.key
    precondition(empty == nil && desk.input.isEmpty && desk.output.isEmpty && apiKey == "test-only")
    desk.target = .auto
    desk.main.orderOut(nil)
    print(
        "PASS draft autosave, immediate close/quit, restore, target mismatch, clear, key isolation and permissions"
    )
    precondition(TranslationShortcut.modifiers == UInt32(controlKey | shiftKey))
    precondition(
        TranslationShortcut.input.code == kVK_ANSI_A && TranslationShortcut.capture.code == kVK_ANSI_S)
    precondition(desk.installKeyHandler() == noErr)
    for hotKey in TranslationShortcut.allCases {
        var handle: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotKey.code, TranslationShortcut.modifiers,
            EventHotKeyID(signature: 0x594A_434B, id: hotKey.rawValue), GetApplicationEventTarget(), 0,
            &handle)
        if let handle { UnregisterEventHotKey(handle) }
        print("Shortcut registration", hotKey.keys, status)
        // Exercise the app's Carbon handler without generating a system keystroke.
        var event: EventRef?
        precondition(
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event) == noErr)
        guard let event else { fatalError("Event not created") }
        defer { ReleaseEvent(event) }
        var key = EventHotKeyID(signature: 0x594A_494E, id: hotKey.rawValue)
        precondition(
            SetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                MemoryLayout<EventHotKeyID>.size, &key) == noErr)
        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
        try await Task.sleep(nanoseconds: 50_000_000)
        switch hotKey {
        case .input: precondition(desk.main.isVisible && desk.capturesRequested == 0)
        case .capture: precondition(desk.capturesRequested == 1)
        }
        let letter = hotKey == .input ? "A" : "S"
        let local = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.control, .shift], timestamp: 0,
            windowNumber: desk.main.windowNumber, context: nil, characters: letter,
            charactersIgnoringModifiers: letter, isARepeat: false, keyCode: UInt16(hotKey.code))!
        precondition(TranslationShortcut.local(local) == hotKey)
    }
    desk.main.orderOut(nil)
    print("PASS global hotkey dispatch and foreground shortcut mapping")
    fflush(stdout)
}
