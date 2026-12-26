import AppKit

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
    try await checkGlobalShortcuts(desk)
}
