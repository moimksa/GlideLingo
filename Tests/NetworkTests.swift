import AppKit

@MainActor func checkNetworkRecovery(
    _ desk: Desk, inspect: (Shot, String) async throws -> Void
) async throws {
    let original = desk.preferences
    defer {
        desk.shot?.close()
        desk.preferences = original
    }
    // A legacy profile with no networking preferences must follow the system.
    let old = Data(#"{"model":"","key":"","endpoint":""}"#.utf8)
    var config = Preferences.fixture("whole")
    config.selected = try JSONDecoder().decode(ServiceProfile.self, from: old)
    precondition(!config.directConnection && !config.wholeDeepSeek && config.backupProvider == nil)
    let system = TranslationClient(config, local: desk.local, screenshot: true)
    let retry = TranslationClient(config, local: desk.local, screenshot: true)
    precondition(
        system.session !== retry.session && system.session.configuration.connectionProxyDictionary == nil)
    config.selected.directConnection = true
    config.selected.wholeScreenshot = true
    config = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(config))
    precondition(config.directConnection && config.wholeDeepSeek)
    let direct = TranslationClient(config, local: desk.local, screenshot: true)
    let proxy = direct.session.configuration.connectionProxyDictionary
    precondition(proxy?.isEmpty == true)
    let directText = TranslationClient(config, local: desk.local)
    precondition(directText.session.configuration.connectionProxyDictionary?.isEmpty == true)
    precondition(system.session.configuration.connectionProxyDictionary == nil)
    config.provider = .openai
    precondition(!config.directConnection && !config.wholeDeepSeek)
    let other = TranslationClient(config, local: desk.local, screenshot: true)
    precondition(other.session.configuration.connectionProxyDictionary == nil)
    print("PASS old settings, independent screenshot sessions, per-service network options")
    fflush(stdout)
    for (mode, reason) in [
        ("no-header", "等待服务器响应超时"), ("keepalive", "迟迟没有返回译文"),
        ("silent", "等待首段译文超时"), ("json-only", "等待首段译文超时"),
        ("partial-stall", "译文接收超时"), ("proxy-auth", "代理要求身份验证"),
    ] {
        let client = desk.client(for: desk.local, with: .fixture(mode))
        let n = TransportFixture.received
        var headers = 0
        var content = 0
        var signals = 0
        let stream = ScreenshotStream(
            keys: ["0"],
            progress: { event in
                switch event {
                case .response: headers += 1
                case .keepAlive: signals += 1
                case .firstContent: content += 1
                case .preview, .backupStarted, .backupFinished: break
                }
            }, idleLimit: 0.24)
        let start = ProcessInfo.processInfo.systemUptime
        do {
            _ = try await client.chat("Test", #"{"0":"Moon"}"#, json: true, stream: stream)
            throw Issue("Accepted a stalled connection")
        } catch let issue as Issue {
            precondition(issue.message.contains(reason), issue.message)
            precondition(issue.retryWithoutStreaming == (mode != "proxy-auth"))
        }
        let duration = ProcessInfo.processInfo.systemUptime - start
        precondition(
            headers == (["partial-stall", "keepalive", "silent", "json-only"].contains(mode) ? 1 : 0))
        precondition(signals == (mode == "keepalive" ? 1 : 0))
        if mode == "keepalive" { precondition(duration >= 0.23 && duration < 0.55) }
        precondition(content == (mode == "partial-stall" ? 1 : 0))
        precondition(TransportFixture.received == n + 1 && ProcessInfo.processInfo.systemUptime - start < 2)
        print("PASS", mode, "bounded wait without automatic resubmission")
        fflush(stdout)
    }

    let waiting = TranslationDeadline(seconds: 0.24)
    do {
        _ = try await waiting.run {
            try await Task.sleep(for: .milliseconds(160))
            waiting.receivedResponse()
            _ = waiting.receivedKeepAlive()
            try await Task.sleep(for: .milliseconds(160))
            waiting.receivedContent()
            return "received"
        }
        fatalError("Response headers reset the deadline")
    } catch let issue as Issue {
        precondition(issue.transient && issue.retryWithoutStreaming)
    }
    let defaults = ScreenshotStream(keys: ["0"]) { _ in }
    precondition(defaults.idleLimit == 25)
    print(
        "PASS 25-second first translation deadline ignores late headers, keep-alives and empty JSON prefixes")

    // A user may choose a first-response limit longer than the normal idle limit.
    let extended = TranslationDeadline(seconds: 0.18, firstContentLimit: 1.5)
    do {
        _ = try await extended.run {
            try await Task.sleep(for: .milliseconds(290))
            extended.receivedContent()
            try await Task.sleep(for: .milliseconds(450))
            return "late"
        }
        fatalError("The first-response limit also extended a stalled translation")
    } catch let issue as Issue {
        precondition(issue.message.contains("译文接收超时"))
    }
    print("PASS long switch time does not extend the post-content idle limit")
    let heartbeat = TranslationDeadline(seconds: 0.24)
    let text = try await heartbeat.run {
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(90))
            heartbeat.receivedContent()
        }
        return "complete"
    }
    precondition(text == "complete")
    print("PASS long translation continues while new text arrives")

    func finish(_ shot: Shot) async throws {
        for _ in 0..<200 where shot.active { try await Task.sleep(for: .milliseconds(15)) }
        guard !shot.active else { throw Issue("Screenshot result still spinning") }
    }
    let shot = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = shot
    shot.blocks = Sample.blocks.map {
        var b = $0
        b.translation = ""
        return b
    }
    let boxes = shot.blocks.map(\.box)
    let source = shot.blocks.map(\.text)
    desk.preferences = .fixture("no-header")
    let n = TransportFixture.received
    shot.launch(recognize: false)
    shot.process()
    for _ in 0..<100 where !shot.canStop { try await Task.sleep(for: .milliseconds(10)) }
    try await Task.sleep(for: .milliseconds(3100))
    precondition(shot.canStop && shot.timings.response == nil && shot.progress.contains("等待 DeepSeek 响应"))
    try await inspect(shot, "connecting")
    shot.stopTranslation()
    precondition(!shot.active && shot.useWholeRetry && TransportFixture.received == n + 1)
    desk.preferences = .fixture("partial-stall")
    shot.process()
    for _ in 0..<200 where shot.previewImage == nil { try await Task.sleep(for: .milliseconds(10)) }
    precondition(shot.canStop && shot.active && shot.previewImage != nil && shot.timings.response != nil)
    try await inspect(shot, "receiving")
    shot.stopTranslation()
    try await inspect(shot, "stopped")
    precondition(!shot.active && !shot.canStop && shot.previewImage == nil && !shot.hasResult)
    precondition(shot.retryLabel == "完整重试" && shot.blocks.map(\.text) == source)
    precondition(TransportFixture.received == n + 2)
    desk.preferences = .fixture("whole")
    shot.retry()
    shot.retry()
    try await finish(shot)
    precondition(shot.failure.isEmpty && shot.hasResult && shot.timings.recognition == nil, shot.failure)
    precondition(shot.blocks.map(\.box) == boxes && shot.blocks.allSatisfy { $0.translation == "完整的译文" })
    precondition(TransportFixture.received == n + 3 && shot.timings.firstContent == nil)
    desk.preferences.selected.wholeScreenshot = true
    shot.process()
    try await finish(shot)
    precondition(TransportFixture.received == n + 4 && shot.failure.isEmpty && !shot.useWholeRetry)
    print("PASS stop, discard incomplete preview, explicit non-stream retry once, retained text and boxes")
    fflush(stdout)
    shot.close()

    // Number-only regions exercise the local path without requiring a language download.
    for stop in [false, true] {
        desk.preferences = .fixture("keepalive")
        let sample = Shot(image: Sample.original, at: nil, restore: false)
        desk.shot = sample
        var line = Sample.blocks[0]
        line.text = "2026"
        line.translation = ""
        sample.blocks = [line]
        sample.launch(recognize: false)
        let sent = TransportFixture.received
        sample.process()
        for _ in 0..<150 where sample.progress != "DeepSeek 处理中…" {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(
            sample.canUseApple && sample.timings.response != nil && sample.timings.firstContent == nil)
        if stop { sample.stopTranslation() } else { try await inspect(sample, "waiting") }
        precondition(sample.canUseApple)
        sample.useAppleOnce()
        try await finish(sample)
        try await Task.sleep(for: .milliseconds(60))
        precondition(!sample.canUseApple && sample.hasResult && sample.failure.isEmpty)
        precondition(sample.timings.translationLabel == "Apple 翻译" && sample.timings.recognition == nil)
        precondition(sample.blocks.first?.translation == "2026" && sample.blocks.first?.box == line.box)
        precondition(TransportFixture.received == sent + 1 && desk.preferences.provider == .deepseek)
        sample.close()
    }
    print("PASS one-off Apple routing while waiting or after stop, no new cloud request or OCR")
    fflush(stdout)
}
