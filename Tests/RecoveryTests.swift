import AppKit

@MainActor func checkRecovery(_ desk: Desk) async throws {
    let image = Sample.original
    do {
        _ = try await Capture.waitForImage { $0(nil, nil) }
        throw Issue("Accepted a missing screenshot")
    } catch let issue as Issue {
        precondition(issue.message.contains("没有返回截图"))
    }
    do {
        _ = try await Capture.waitForImage { $0(nil, Issue("cancelled by system")) }
        fatalError("Expected a capture error")
    } catch let issue as Issue {
        precondition(issue.message == "cancelled by system")
    }
    let captured = try await Capture.waitForImage { reply in
        reply(image, nil)
        reply(nil, nil)
    }
    precondition(captured === image)
    var late: (@Sendable (CGImage?, Error?) -> Void)?
    do {
        _ = try await Capture.waitForImage(timeout: 0.02) { late = $0 }
        fatalError("Expected a capture timeout")
    } catch let issue as Issue {
        precondition(issue.message.contains("截屏超时"))
    }
    late?(image, nil)
    let pending = Task { try await Capture.waitForImage { _ in } }
    try await Task.sleep(nanoseconds: 10_000_000)
    pending.cancel()
    do {
        _ = try await pending.value
        fatalError("Expected capture cancellation")
    } catch is CancellationError {}
    print("PASS missing screenshot, system error, duplicate and late callbacks, timeout and cancellation")
    fflush(stdout)

    // Force an early timeout even on Macs with healthy multilingual recognition.
    let engine = LocalRecognizer(accurateTimeout: 0.001)
    let before = TransportFixture.received
    for _ in 0..<3 {
        let blocks = try await engine.read(image)
        precondition(blocks.allSatisfy(\.quick) && blocks.contains { $0.text.lowercased().contains("moon") })
    }
    let stalled = LocalRecognizer(accurateTimeout: 0.001, fastTimeout: 0.001)
    do {
        _ = try await stalled.read(image)
        fatalError("Expected a local recognition timeout")
    } catch let issue as Issue {
        precondition(issue.message.contains("超时"))
    }
    for _ in 0..<8 {
        let read = Task { try await engine.read(image) }
        try await Task.sleep(nanoseconds: 25_000_000)
        read.cancel()
        do {
            _ = try await read.value
            fatalError("Expected OCR cancellation")
        } catch is CancellationError {}
    }
    let after = try await engine.read(image)
    precondition(!after.isEmpty && TransportFixture.received == before)
    print("PASS local fallback, both timeouts, repeated cancellation, next extraction, no network")
    fflush(stdout)

    let saved = desk.preferences
    defer {
        desk.shot?.close()
        desk.preferences = saved
    }
    func finish(_ shot: Shot) async throws {
        for _ in 0..<400 where shot.active { try await Task.sleep(nanoseconds: 20_000_000) }
        guard !shot.active else { throw Issue("Screenshot recovery timed out") }
    }
    desk.preferences = .fixture("offline")
    let shot = Shot(image: image, at: nil, restore: false)
    desk.shot = shot
    shot.launch()
    precondition(shot.progress.contains("本机识别"))
    try await finish(shot)
    let original = shot.blocks.map(\.text)
    precondition(!original.isEmpty && !shot.hasResult && !shot.cloud)
    precondition(shot.failure.contains("DeepSeek 翻译失败") && shot.failure.contains("网络已断开"), shot.failure)
    precondition(shot.timings.rows.contains { $0.contains("本机识别") })
    precondition(shot.timings.rows.contains { $0.contains("DeepSeek 翻译") })
    precondition(TransportFixture.received == before + 1)
    desk.preferences = .fixture("timeout")
    shot.retry()
    precondition(shot.progress.contains("等待 DeepSeek 响应"))
    try await finish(shot)
    precondition(shot.failure.contains("超时") && shot.timings.recognition == nil)
    precondition(shot.blocks.map(\.text) == original && TransportFixture.received == before + 2)
    desk.preferences = .fixture("english-page")
    shot.retry()
    try await finish(shot)
    precondition(shot.failure.isEmpty && shot.hasResult && shot.timings.recognition == nil)
    precondition(shot.blocks.map(\.text) == original && TransportFixture.received == before + 3)
    print("PASS simulated offline and slow service, retained OCR and explicit retry without re-recognition")
    fflush(stdout)
}
