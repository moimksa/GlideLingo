import AppKit

extension TransportFixture {
    // Deliver the first delta separately to exercise previews on a slow connection.
    func streamFixture(_ user: String, mode: String?, status: Int) {
        let input = try! JSONDecoder().decode([String: String].self, from: Data(user.utf8))
        let keys = input.keys.sorted()
        let first = keys.first!
        let frame = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: frame, cacheStoragePolicy: .notAllowed)
        func chunk(_ value: String, reason: String? = nil) -> Data {
            var choice: [String: Any] = ["delta": ["content": value]]
            if let reason { choice["finish_reason"] = reason }
            let data = try! JSONSerialization.data(withJSONObject: ["choices": [choice]])
            return Data("data: ".utf8) + data + Data("\r\n\r\n".utf8)
        }
        let reply = Dictionary(uniqueKeysWithValues: keys.map { ($0, "译文第\($0)段") })
        let encoded = try! JSONSerialization.data(withJSONObject: reply, options: .sortedKeys)
        let prefix = "{\"" + first + "\":\"译文第"
        let rest = String(decoding: encoded, as: UTF8.self).dropFirst(prefix.count)
        client?.urlProtocol(self, didLoad: Data(": keep-alive\n\n".utf8) + chunk("") + chunk(prefix))
        var tail = chunk(mode == "Bearer missing" ? "\"}" : String(rest))
        tail += chunk("", reason: mode == "Bearer limit" ? "length" : "stop")
        if mode != "Bearer cut" { tail += Data("data: [DONE]\n\n".utf8) }
        let finish = DispatchWorkItem { [weak self, tail] in
            guard let self else { return }
            self.client?.urlProtocol(self, didLoad: tail)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        completion = finish
        let delay = mode == "Bearer slow" ? 0.45 : (mode == "Bearer many" && first == "0" ? 0.15 : 0.01)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: finish)
    }
}

@MainActor func checkScreenshotStream(_ desk: Desk, blocks: [Block]) async throws {
    precondition(Capture.settleNanoseconds(refreshRate: 60) == 33_333_333)
    precondition(Capture.settleNanoseconds(refreshRate: 120) == Capture.settleNanoseconds(refreshRate: 0))
    precondition(Capture.settleNanoseconds(refreshRate: 30) == 66_666_666)
    let parser = ScreenshotStream(keys: ["0", "1"]) { _ in }
    precondition(parser.preview(#"{"0":"含\"引号\"","1":"第二"#) == ["0": "含\"引号\"", "1": "第二"])
    precondition(parser.preview(#"{"0":"未完成\uD83"#) == nil)
    precondition(parser.preview(#"{"3":"未知区域"}"#) == nil)
    precondition(parser.preview(#"{"1":"甲","#) == ["1": "甲"])
    for (mode, expected) in [("missing", "段落编号"), ("cut", "接收不完整"), ("limit", "过长"), ("deny", "密钥")] {
        let api = desk.client(for: desk.local, with: .fixture(mode))
        let count = TransportFixture.received
        do {
            _ = try await api.translateBlocks(blocks, to: .zh) { _ in }
            fatalError("Accepted an invalid response")
        } catch let issue as Issue {
            precondition(issue.localizedDescription.contains(expected), issue.localizedDescription)
        }
        precondition(TransportFixture.received == count + 1)
    }
    print(
        "PASS screen settle interval, escaped JSON, truncated stream, invalid IDs, length, 401, no duplicate requests"
    )
    let api = desk.client(for: desk.local, with: .fixture("many"))
    let count = TransportFixture.received
    var firstChunks = 0
    var finishedOutOfOrder = false
    let many = try await api.translateBlocks(Array(repeating: blocks[0], count: 73), to: .zh) { event in
        switch event {
        case .firstContent: firstChunks += 1
        case .preview(let pairs):
            if pairs["36"] == "译文第36段", firstChunks == 2 { finishedOutOfOrder = true }
        }
    }
    precondition(firstChunks == 3 && finishedOutOfOrder && TransportFixture.received == count + 3)
    precondition(many.enumerated().allSatisfy { $1.translation == "译文第\($0)段" })
    print("PASS concurrent DeepSeek batches, 73 regions in 3 requests, original order preserved")
    fflush(stdout)

    let saved = desk.preferences
    defer { desk.preferences = saved }
    desk.preferences = .fixture("slow")
    let shot = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = shot
    shot.blocks = blocks
    shot.launch(recognize: false)
    let start = ProcessInfo.processInfo.systemUptime
    shot.process()
    for _ in 0..<300 where shot.previewImage == nil && !shot.hasResult && shot.failure.isEmpty {
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    let preview = ProcessInfo.processInfo.systemUptime - start
    precondition(
        shot.previewImage != nil && shot.active && !shot.hasResult && shot.blocks[0].translation.isEmpty)
    shot.peeking = true
    precondition(shot.displayedImage === shot.image)
    shot.peeking = false
    precondition(shot.displayedImage === shot.previewImage)
    for _ in 0..<300 where shot.active { try await Task.sleep(nanoseconds: 5_000_000) }
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    precondition(shot.hasResult && shot.previewImage == nil && shot.blocks[1].translation == "译文第1段")
    precondition(shot.timings.rows.count == 3 && shot.timings.firstContent! < shot.timings.translation!)
    let good = shot.rendering
    desk.preferences = .fixture("cut")
    shot.process()
    for _ in 0..<300 where shot.failure.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
    precondition(!shot.failure.isEmpty && shot.rendering === good && shot.previewImage == nil)
    shot.close()
    print(
        "PASS simulated slow screenshot preview", preview, "complete", elapsed, "timings, compare and retry")
    desk.preferences = .fixture("slow")
    let cancelled = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = cancelled
    cancelled.blocks = blocks
    cancelled.launch(recognize: false)
    cancelled.process()
    for _ in 0..<300 where cancelled.previewImage == nil { try await Task.sleep(nanoseconds: 5_000_000) }
    precondition(cancelled.previewImage != nil)
    cancelled.close()
    try await Task.sleep(nanoseconds: 490_000_000)
    precondition(cancelled.previewImage == nil && !cancelled.hasResult && desk.shot == nil)
    print("PASS closing a streaming screenshot discards unfinished work")
    fflush(stdout)
}
