import AppKit

extension TransportFixture {
    // Deliver the first delta separately to exercise previews on a slow connection.
    func streamFixture(_ user: String, mode: String?, status: Int, prompt: String) {
        let input = try! JSONDecoder().decode([String: String].self, from: Data(user.utf8))
        let keys = input.keys.sorted()
        let first = keys.first!
        precondition(mode != "Bearer whole")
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
        if mode == "Bearer ds-test" {
            precondition(input == ["0": "Hello"] && !prompt.contains("never-send"))
        }
        if mode == "Bearer silent" { return }
        if mode == "Bearer json-only" {
            client?.urlProtocol(self, didLoad: chunk(#"{"0":""#))
            return
        }
        if mode == "Bearer fail-second", keys == ["36"] {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        if mode == "Bearer ds-test" {
            let delivered = chunk(#"{"0":"你好"}"#, reason: "stop") + Data("data: [DONE]\n\n".utf8)
            let finish = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.client?.urlProtocol(self, didLoad: delivered)
                self.client?.urlProtocolDidFinishLoading(self)
            }
            completion = finish
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25, execute: finish)
            return
        }
        if mode == "Bearer keepalive" || mode == "Bearer partial-stall" {
            if mode == "Bearer partial-stall" {
                client?.urlProtocol(self, didLoad: chunk(#"{"0":"预览中的内容"#))
            }
            let tick = Data(": keep-alive\n\n".utf8) + chunk("   ")
            let heartbeat = DispatchSource.makeTimerSource(queue: .main)
            heartbeat.setEventHandler { [weak self] in
                guard let self else { return }
                self.client?.urlProtocol(self, didLoad: tick)
            }
            heartbeat.schedule(deadline: .now(), repeating: 0.02)
            heartbeat.resume()
            self.heartbeat = heartbeat
            return
        }
        var reply = Dictionary(uniqueKeysWithValues: keys.map { ($0, "译文第\($0)段") })
        if mode == "Bearer english-page" {
            precondition(prompt.contains("目标语言是简体中文") && !prompt.contains("译成英语"))
            precondition(input.values.contains { $0.lowercased().contains("moon") })
        } else if mode == "Bearer missed" {
            precondition(input.count == 3 && prompt.contains("目标语言是简体中文"))
            reply["1"] = input["1"]
        } else if mode == "Bearer repair" {
            precondition(input == ["0": Sample.input] && prompt.contains("补译") && prompt.contains("简体中文"))
            reply["0"] = Sample.chinese
        }
        let encoded = try! JSONSerialization.data(withJSONObject: reply, options: .sortedKeys)
        let json = String(decoding: encoded, as: UTF8.self)
        let prefix = String(json.prefix(9))
        let rest = json.dropFirst(prefix.count)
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
        let delay: Double
        switch mode {
        case "Bearer gradual": delay = 1.35
        case "Bearer slow": delay = 0.45
        case "Bearer many" where first == "0": delay = 0.15
        default: delay = 0.01
        }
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
        case .response, .keepAlive, .backupStarted, .backupFinished: break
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
    precondition(shot.timings.rows.count == 4 && shot.timings.firstContent! < shot.timings.translation!)
    precondition(shot.timings.response! <= shot.timings.firstContent!)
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

@MainActor func checkScreenshotDirection(_ desk: Desk, inspect: (Shot) async throws -> Void) async throws {
    let previous = desk.target
    let config = desk.preferences
    defer {
        desk.shot?.close()
        desk.target = previous
        desk.preferences = config
    }
    func waitForResult(_ shot: Shot) async throws {
        for _ in 0..<500 where shot.active {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        guard !shot.active else { throw Issue("Screenshot test timed out") }
    }

    // Reproduce reading an English paper with a Chinese-to-English draft open.
    desk.target = .en
    desk.preferences = .fixture("english-page")
    let page = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = page
    precondition(page.target == .auto && desk.target == .en)
    let before = TransportFixture.received
    page.launch()
    try await waitForResult(page)
    precondition(page.failure.isEmpty && page.hasResult && !page.offersRepair, page.failure)
    precondition(page.blocks.count > 1 && page.blocks.allSatisfy { $0.translation.hasPrefix("译文") })
    precondition(TransportFixture.received == before + 1)
    page.target = .fr
    page.close()
    print(
        "PASS real Vision English screenshot with English editor target, explicit Chinese prompt and a single simulated request"
    )
    fflush(stdout)

    let mixed = Target.auto.screenshotInstruction(for: [Sample.input, Sample.chinese])
    precondition(mixed.contains("译成英语") && mixed.contains("译成简体中文"))
    precondition(Target.en.screenshotInstruction(for: [Sample.input]) == Target.en.instruction)
    precondition(Target.traditional.screenshotInstruction(for: [Sample.input]).contains("繁体中文"))
    var technical = [
        "OpenAI", "API CPU GPU", "x = y + z", "https://example.org/how/to/test", "New York City",
    ].map { text in
        Block(text: text, box: .zero, lines: [], height: 20, translation: text)
    }
    technical.append(
        Block(text: Sample.chinese, box: .zero, lines: [], height: 20, translation: Sample.input))
    precondition(Target.auto.untranslatedEnglish(in: technical).isEmpty)
    let paraphrase = Block(
        text: Sample.input, box: .zero, lines: [], height: 20,
        translation: "The Moon reflects light from the Sun.")
    precondition(Target.auto.untranslatedEnglish(in: [paraphrase]) == [0])
    precondition(Target.en.untranslatedEnglish(in: [paraphrase]).isEmpty)
    print("PASS mixed-language direction, explicit overrides, names, formulas and English paraphrases")
    desk.preferences = .fixture("missed")
    let shot = Shot(image: Sample.original, at: nil, restore: false)
    desk.shot = shot
    precondition(shot.target == .auto && desk.target == .en)
    shot.blocks = Sample.blocks.map {
        var copy = $0
        copy.translation = ""
        return copy
    }
    shot.launch(recognize: false)
    let n = TransportFixture.received
    shot.process()
    try await waitForResult(shot)
    precondition(shot.untranslated == [1] && shot.offersRepair && shot.toolbar.frame.height == 96)
    try await inspect(shot)
    precondition(TransportFixture.received == n + 1)
    let good = shot.rendering
    let confirmed = shot.blocks.map(\.translation)
    desk.preferences = .fixture("cut")
    shot.process(repair: true)
    try await waitForResult(shot)
    precondition(
        !shot.failure.isEmpty && shot.rendering === good && shot.blocks.map(\.translation) == confirmed)
    desk.preferences = .fixture("repair")
    shot.retry()
    try await waitForResult(shot)
    precondition(!shot.offersRepair && shot.failure.isEmpty && shot.toolbar.frame.height == 52)
    precondition(shot.blocks.map(\.translation) == [confirmed[0], Sample.chinese, confirmed[2]])
    precondition(shot.blocks.map(\.box) == Sample.blocks.map(\.box))
    precondition(TransportFixture.received == n + 3 && desk.target == .en)
    shot.close()
    print(
        "PASS manual repair sends only the untranslated region, preserves coordinates and survives interruption"
    )
    fflush(stdout)
}
