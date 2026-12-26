import AppKit
import Carbon.HIToolbox

@MainActor private func editable(in root: NSView) -> NSTextView? {
    if let editor = root as? NSTextView, editor.isEditable && !editor.isFieldEditor { return editor }
    for child in root.subviews {
        if let editor = editable(in: child) { return editor }
    }
    return nil
}

@MainActor func checkEditorAndPin(_ d: Desk) async throws {
    let w = d.main as! BaseWindow
    let savedPin = d.pinned
    if savedPin { d.togglePin() }
    d.show()
    try await Task.sleep(nanoseconds: 160_000_000)
    guard let editor = editable(in: w.contentView!) else { fatalError("No editable NSTextView") }
    precondition(w.makeFirstResponder(editor))
    func enter(_ flags: NSEvent.ModifierFlags = [], key: Int = kVK_Return, repeated: Bool = false) -> NSEvent
    {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: w.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: repeated,
            keyCode: UInt16(key))!
    }
    d.preferences = .fixture("fixture")
    d.newTranslation()
    precondition(w.handleEditorReturn(enter()) && !d.busy)
    editor.setMarkedText(
        "ni", selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: 0, length: 0))
    precondition(editor.hasMarkedText())
    precondition(!w.handleEditorReturn(enter()) && !d.busy)
    editor.unmarkText()
    editor.insertText("Hello", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    try await Task.sleep(nanoseconds: 90_000_000)
    precondition(d.input == "Hello")
    w.sendEvent(enter(.shift))
    try await Task.sleep(nanoseconds: 110_000_000)
    precondition(d.input == "Hello\n" && !d.busy)
    w.sendEvent(enter(repeated: true))
    precondition(!d.busy)
    let prior = d.answerID
    w.sendEvent(enter())
    precondition(d.busy)
    w.sendEvent(enter())
    precondition(d.busy)
    for _ in 0..<50 where d.busy { try await Task.sleep(nanoseconds: 20_000_000) }
    precondition(d.output == "你好" && d.answerID == prior + 1 && d.input == "Hello\n")
    w.sendEvent(enter(key: kVK_ANSI_KeypadEnter))
    for _ in 0..<50 where d.busy { try await Task.sleep(nanoseconds: 20_000_000) }
    precondition(d.output == "你好" && d.answerID == prior + 2)
    print("PASS actual text editor, Return, Shift+Return, keypad, composition, request deduplication")
    d.hideMain()
    d.togglePin()
    precondition(d.pinned && w.level == .floating && w.collectionBehavior.contains(.canJoinAllSpaces))
    precondition(Desk().pinned)
    d.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: w))
    precondition(w.level == .floating && d.pinned)
    d.show()
    d.outsideClick(at: NSPoint(x: w.frame.maxX + 100, y: w.frame.maxY))
    precondition(w.isVisible && !d.output.isEmpty)
    d.hideMain()
    d.restorePinnedEditor()
    precondition(w.isVisible)
    d.togglePin()
    precondition(!d.pinned && w.level == .normal && w.collectionBehavior.contains(.moveToActiveSpace))
    d.outsideClick(at: NSPoint(x: w.frame.maxX + 100, y: w.frame.maxY))
    precondition(!w.isVisible && !Desk().pinned)
    d.newTranslation()
    d.preferences = Preferences()
    d.hideMain()
    if savedPin { d.togglePin() }
    print("PASS pin, window level, background, persisted preference, capture restore, unpin and dismiss")
}
