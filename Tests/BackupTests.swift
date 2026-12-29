import AppKit

@MainActor func checkScreenshotBackup(_ desk: Desk, blocks: [Block]) async throws {
    let saved = desk.preferences
    defer {
        desk.shot?.close()
        desk.preferences = saved
    }
    func config(_ mode: String) -> Preferences {
        var data = Preferences.fixture(mode)
        data.selected.useQwenBackup = true
        data.selected.directConnection = true
        data[.qwen].key = "mock-backup"
        data[.qwen].model = "my-regular-model"
        data.glossary = "Sun = 太阳\nprivate = never-send"
        return data
    }

    var custom = Preferences(provider: .openai)
    custom.selected.key = "timeout"
    custom[.gemini].key = "test-gemini"
    custom.backupProvider = .gemini
    custom[backupFor: .gemini].directConnection = true
    custom[.gemini].model = "separate-primary"
    custom.switchSeconds = 8
    custom = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(custom.diskCopy))
    let alternate = try custom.backupConfiguration()
    precondition(alternate.directConnection && !custom.directConnection)
    precondition(alternate.model == Provider.gemini.defaultModel && alternate[.openai].key.isEmpty)
    let calls = TransportFixture.received
    let output = try await desk.client(for: desk.local, with: custom).translateBlocks(blocks, to: .zh)
    precondition(output.map(\.translation) == ["太阳", "光"] && TransportFixture.received == calls + 2)
    custom.backupProvider = .openai
    precondition(custom.backupDelay == nil)
    custom[backupFor: .openai].model = "other-model"
    let anotherModel = try custom.backupConfiguration()
    precondition(anotherModel.model == "other-model" && anotherModel.selected.key == custom.selected.key)
    custom.provider = .gemini
    precondition(custom.backupProvider == nil && custom.switchSeconds == 3)
    custom.provider = .openai
    precondition(custom.backupProvider == .openai && custom.switchSeconds == 8)
    print("PASS non-DeepSeek fallback, distinct key, independent model, connection and delay")

    var preferences = config("timeout")
    let reloaded = try JSONDecoder().decode(
        Preferences.self, from: JSONEncoder().encode(preferences.diskCopy))
    precondition(reloaded == preferences && reloaded.backupProvider == .qwen)
    // Profiles saved before switch times were introduced have no delay field.
    precondition(reloaded.switchSeconds == 3 && reloaded.backupDelay == 3)
    var adjustable = reloaded
    adjustable.switchSeconds = 42
    adjustable = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(adjustable.diskCopy))
    precondition(adjustable.backupDelay == 42)
    adjustable.backupProvider = nil
    precondition(adjustable.backupDelay == nil && adjustable.switchSeconds == 42)
    adjustable.backupProvider = .qwen
    adjustable.switchSeconds = 0
    precondition(adjustable.backupDelay == 1)
    adjustable.switchSeconds = 61
    precondition(adjustable.backupDelay == 60)
    adjustable[.qwen].key = ""
    precondition(adjustable.backupDelay == nil)
    adjustable[.qwen].key = adjustable.selected.key
    precondition(adjustable.backupDelay == nil)
    print("PASS backup delay defaults to 3 seconds, persists, clamps and requires valid opt-in")
    let primary = TranslationClient(preferences, local: desk.local, screenshot: true)
    let backup = primary.screenshotBackup()!
    precondition(backup.provider == .qwen && backup.key == "mock-backup")
    precondition(backup.preferences[.deepseek].key.isEmpty && backup.preferences.model == "qwen3.7-flash")
    precondition(
        backup.session !== primary.session && backup.session.configuration.connectionProxyDictionary == nil)
    precondition(backup.preferences.backupProvider == nil && backup.screenshotBackup() == nil)
    preferences.saveKeys = false
    precondition(
        preferences.diskCopy.backupProvider == nil
            && preferences.diskCopy.profiles.values.allSatisfy { $0.key.isEmpty })
    let testClient = desk.client(for: desk.local, with: try preferences.backupConfiguration())
    try await testClient.testBackup()
    print("PASS Qwen backup keeps separate credentials, models and system proxy settings")

    var test = config("ds-test")
    test.glossary = "Hello = never-send"
    test.switchSeconds = 1
    let countBeforeTest = TransportFixture.received
    let report = try await desk.client(for: desk.local, with: test).testDeepSeekScreenshot()
    precondition(report.contains("首段译文") && report.contains("直连") && report.contains("超过了 1 秒"))
    test.selected.wholeScreenshot = true
    test.selected.directConnection = false
    test.selected.key = "whole"
    let wholeReport = try await desk.client(for: desk.local, with: test).testDeepSeekScreenshot()
    precondition(wholeReport.contains("完整译文") && wholeReport.contains("跟随系统"))
    test.selected.key = "busy"
    do {
        _ = try await desk.client(for: desk.local, with: test).testDeepSeekScreenshot()
        fatalError("Backup masked a failed connection check")
    } catch let error as Issue { precondition(error.transient) }
    precondition(TransportFixture.received == countBeforeTest + 3)
    print(
        "PASS isolated DeepSeek screenshot check, no glossary, no backup, timings for streaming and whole modes"
    )

    for (mode, wait, whole) in [("keepalive", 3, false), ("no-header", 1, false), ("no-header", 1, true)] {
        let before = TransportFixture.received
        var settings = config(mode)
        if wait != 3 { settings.switchSeconds = wait }
        let api = desk.client(for: desk.local, with: settings)
        let start = ProcessInfo.processInfo.systemUptime
        var switchTime: TimeInterval?
        var cause: String?
        let output = try await api.translateBlocks(blocks, to: .zh, wholeResponse: whole) { update in
            if case .backupStarted(.qwen, let reason) = update {
                cause = reason
                switchTime = ProcessInfo.processInfo.systemUptime - start
            }
        }
        let expected = whole ? "等待完整译文" : (mode == "keepalive" ? "服务已响应" : "等待服务器响应")
        precondition(cause?.contains(expected) == true)
        guard let delay = switchTime else { throw Issue("Missed scheduled switch") }
        precondition(delay >= Double(wait) - 0.02 && delay < Double(wait) + 1)
        precondition(
            output.map(\.translation) == ["备用Sun", "备用Light"] && TransportFixture.received == before + 2)
        print("PASS switch at", delay, "seconds after dispatch", mode, "whole", whole)
    }
    var started = config("gradual")
    started.switchSeconds = 1
    let requests = TransportFixture.received
    let streaming = desk.client(for: desk.local, with: started)
    let onTime = try await streaming.translateBlocks(blocks, to: .zh) { _ in }
    precondition(onTime[0].translation == "译文第0段" && TransportFixture.received == requests + 1)
    print("PASS first value within the switch window keeps the original stream through a longer pause")
    for mode in ["timeout", "busy", "limited", "cut", "whole-failure"] {
        let before = TransportFixture.received
        var transitions = [String]()
        let whole = mode == "whole-failure"
        let api = desk.client(for: desk.local, with: config(whole ? "busy" : mode))
        let output = try await api.translateBlocks(blocks, to: .zh, wholeResponse: whole) { update in
            if case .backupStarted = update { transitions.append("start") }
            if case .backupFinished = update { transitions.append("finish") }
        }
        precondition(
            output.map(\.translation) == ["备用Sun", "备用Light"] && output.map(\.box) == blocks.map(\.box))
        precondition(transitions == ["start", "finish"] && TransportFixture.received == before + 2)
    }
    let batchStart = TransportFixture.received
    let batch = desk.client(for: desk.local, with: config("fail-second"))
    let many = try await batch.translateBlocks(Array(repeating: blocks[0], count: 37), to: .zh) { _ in }
    precondition(many.prefix(36).enumerated().allSatisfy { $1.translation == "译文第\($0)段" })
    precondition(many[36].translation == "备用Sun" && TransportFixture.received == batchStart + 3)
    print("PASS timeout, 503, 429, lost stream and whole mode, only the failed batch sent once to Qwen")

    for mode in [
        "offline", "proxy-auth", "deny", "payment", "limit", "missing", "disabled", "empty", "same",
        "backup-failed",
    ] {
        var p = config(mode)
        switch mode {
        case "disabled":
            p.selected.key = "timeout"
            p.backupProvider = nil
        case "empty":
            p.selected.key = "timeout"
            p[.qwen].key = ""
        case "same":
            p.selected.key = "timeout"
            p[.qwen].key = p.selected.key
        case "backup-failed":
            p.selected.key = "timeout"
            p[.qwen].key = "backup-failed"
        default: break
        }
        let count = TransportFixture.received
        do {
            _ = try await desk.client(for: desk.local, with: p).translateBlocks(blocks, to: .zh) { _ in }
            fatalError("Invalid fallback for \(mode)")
        } catch let issue as Issue {
            precondition(issue.message.contains("通义千问") == (mode == "backup-failed"))
        }
        precondition(TransportFixture.received == count + (mode == "backup-failed" ? 2 : 1))
    }
    let before = TransportFixture.received
    let healthy = desk.client(for: desk.local, with: config("fixture"))
    _ = try await healthy.translateBlocks(blocks, to: .zh) { _ in }
    let busy = desk.client(for: desk.local, with: config("busy"))
    do {
        _ = try await busy.translate("Hello", to: .zh)
        fatalError()
    } catch is Issue {}
    do {
        _ = try await busy.cloudOCR(Data(), size: .zero)
        fatalError()
    } catch is Issue {}
    precondition(TransportFixture.received == before + 3)
    print(
        "PASS no automatic retries on success, invalid settings, offline, authorization, billing, bad IDs, typed text or OCR"
    )

    let shot = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = shot
    desk.preferences = config("no-header")
    shot.blocks = blocks
    shot.launch(recognize: false)
    let count = TransportFixture.received
    shot.process()
    for _ in 0..<150 where TransportFixture.received == count { try await Task.sleep(for: .milliseconds(10)) }
    shot.stopTranslation()
    try await Task.sleep(for: .milliseconds(50))
    precondition(
        shot.stoppedByUser && shot.timings.backupStart == nil && TransportFixture.received == count + 1)
    desk.preferences = config("timeout")
    shot.process()
    for _ in 0..<200 where shot.active { try await Task.sleep(for: .milliseconds(10)) }
    precondition(shot.hasResult && shot.failure.isEmpty && shot.timings.backupStart != nil)
    precondition(shot.timings.recognition == nil && shot.timings.rows.contains { $0.contains("启用通义千问") })
    precondition(shot.timings.rows.contains { $0.contains("切换原因") && $0.contains("等待服务响应超时") })
    precondition(desk.preferences == config("timeout") && TransportFixture.received == count + 3)
    var stalled = config("busy")
    stalled[.qwen].key = "no-header"
    desk.preferences = stalled
    shot.process()
    for _ in 0..<200 where TransportFixture.received < count + 5 {
        try await Task.sleep(for: .milliseconds(10))
    }
    precondition(shot.progress.contains("通义千问") && shot.canStop && shot.canUseApple)
    shot.stopTranslation()
    try await Task.sleep(for: .milliseconds(100))
    precondition(
        shot.stoppedByUser && shot.hasResult && !shot.active && TransportFixture.received == count + 5)
    shot.close()
    print("PASS stopping an in-flight Qwen backup preserves the existing result without a third request")
    print("PASS stop never triggers Qwen, screenshot shows backup timing, no provider change or repeated OCR")
    fflush(stdout)
}
