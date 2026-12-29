import AppKit
import ScreenCaptureKit
import SwiftUI

final class TransportFixture: URLProtocol {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [TransportFixture.self]
        return URLSession(configuration: c)
    }()
    private static let lock = NSLock()
    private static var total = 0
    static var received: Int { lock.withLock { total } }
    var completion: DispatchWorkItem?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    var heartbeat: DispatchSourceTimer?
    override func stopLoading() {
        completion?.cancel()
        heartbeat?.cancel()
    }
    override func startLoading() {
        Self.lock.withLock { Self.total += 1 }
        let response: Any
        let mode = request.value(forHTTPHeaderField: "Authorization")
        if mode == "Bearer no-header" { return }
        if let status = [
            "Bearer proxy-auth": 407, "Bearer busy": 503, "Bearer limited": 429,
            "Bearer backup-failed": 503, "Bearer payment": 402,
        ][mode ?? ""] {
            let reply = HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        if mode == "Bearer offline" || mode == "Bearer timeout" {
            precondition(!request.url!.path.contains("ocr"))
            let code: URLError.Code = mode == "Bearer offline" ? .notConnectedToInternet : .timedOut
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let status = mode == "Bearer deny" ? 401 : 200
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            while stream.hasBytesAvailable {
                var bytes = [UInt8](repeating: 0, count: 4096)
                let n = stream.read(&bytes, maxLength: bytes.count)
                if n <= 0 { break }
                body.append(contentsOf: bytes.prefix(n))
            }
            stream.close()
        }
        if request.url!.path.contains("ocr") {
            let form = String(decoding: body, as: UTF8.self)
            precondition(form.contains("text_recognition") && form.contains("selection.png"))
            response = [
                "pages": [
                    [
                        "finish_reason": "stop",
                        "text":
                            "<｜ref｜>title<｜/ref｜><｜box｜>[[100, 200, 600, 400]]<｜/box｜>\nSun\n<｜ref｜>text<｜/ref｜><｜box｜>[[100, 450, 600, 600]]<｜/box｜>\nLight",
                    ]
                ]
            ]
        } else {
            let payload = try! JSONSerialization.jsonObject(with: body) as! [String: Any]
            let host = request.url!.host!
            if host == "api.deepseek.com" {
                precondition(payload["model"] as? String == "deepseek-flash")
                precondition((payload["thinking"] as? [String: String])?["type"] == "disabled")
            } else if mode == "Bearer mock-backup" {
                precondition(
                    request.url!.absoluteString
                        == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
                precondition(payload["model"] as? String == "qwen3.7-flash")
                precondition(
                    payload["stream"] as? Bool == false && payload["enable_thinking"] as? Bool == false)
                precondition((payload["response_format"] as? [String: String])?["type"] == "json_object")
                precondition(payload["thinking"] == nil && payload["max_tokens"] == nil)
            } else {
                precondition(payload["thinking"] == nil)
                guard
                    let id = Provider.allCases.first(where: {
                        $0 == .custom ? host == "test.invalid" : URL(string: $0.base)?.host == host
                    })
                else { fatalError("Unexpected host") }
                precondition(payload["model"] as? String == (id == .custom ? "example" : id.defaultModel))
                if id == .ollama {
                    precondition(mode == nil)
                } else {
                    precondition(mode == "Bearer test-" + id.rawValue)
                }
            }
            let user = (payload["messages"] as! [[String: String]])[1]["content"]!
            if host == "dashscope.aliyuncs.com" && mode == "Bearer test-qwen" {
                precondition(payload["model"] as? String == "qwen3.7-flash")
                precondition(payload["enable_thinking"] as? Bool == false)
                precondition(
                    (payload["response_format"] as? [String: String])?["type"]
                        == (user.hasPrefix("{") ? "json_object" : nil))
            }
            if payload["stream"] as? Bool == true {
                precondition(host == "api.deepseek.com" && user.hasPrefix("{"))
                precondition((payload["response_format"] as? [String: String])?["type"] == "json_object")
                let prompt = (payload["messages"] as! [[String: String]])[0]["content"]!
                streamFixture(user, mode: mode, status: status, prompt: prompt)
                return
            }
            let reply: String
            if mode == "Bearer mock-backup" {
                let input = try! JSONDecoder().decode([String: String].self, from: Data(user.utf8))
                let prompt = (payload["messages"] as! [[String: String]])[0]["content"]!
                precondition(prompt.contains("简体中文") && !prompt.contains("never-send"))
                precondition(prompt.contains("Sun → 太阳") == (input["0"] != "Hello"))
                precondition(
                    input == ["0": "Sun", "1": "Light"] || input == ["36": "Sun"] || input == ["0": "Hello"])
                let values = input.mapValues { "备用" + $0 }
                reply = String(decoding: try! JSONEncoder().encode(values), as: UTF8.self)
            } else if mode == "Bearer repair" || mode == "Bearer whole" || mode == "Bearer english-page" {
                precondition(payload["stream"] as? Bool == false)
                let input = try! JSONDecoder().decode([String: String].self, from: Data(user.utf8))
                let prompt = (payload["messages"] as! [[String: String]])[0]["content"]!
                if mode == "Bearer repair" {
                    precondition(
                        input == ["0": Sample.input] && prompt.contains("补译") && prompt.contains("简体中文"))
                } else if mode == "Bearer english-page" {
                    precondition(input.values.contains { $0.lowercased().contains("moon") })
                }
                let values = input.mapValues { _ in mode == "Bearer repair" ? Sample.chinese : "完整的译文" }
                reply = String(decoding: try! JSONEncoder().encode(values), as: UTF8.self)
            } else {
                reply =
                    !user.hasPrefix("{") ? "你好" : (mode == "Bearer malformed" ? "{}" : #"{"1":"光","0":"太阳"}"#)
            }
            response = ["choices": [["message": ["content": reply], "finish_reason": "stop"]]]
        }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: response))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class Wallpaper: NSView {
    var neutral = false { didSet { needsDisplay = true } }
    override func draw(_ rect: NSRect) {
        if neutral {
            NSColor(white: 0.98, alpha: 1).setFill()
            bounds.fill()
        } else {
            let start = NSColor(srgbRed: 0.34, green: 0.57, blue: 0.86, alpha: 1)
            let end = NSColor(srgbRed: 0.68, green: 0.72, blue: 0.94, alpha: 1)
            NSGradient(starting: start, ending: end)?.draw(in: bounds, angle: 15)
            let path = NSBezierPath(
                ovalIn: NSRect(
                    x: -180, y: bounds.height * 0.42, width: bounds.width * 0.94, height: bounds.height))
            NSGradient(starting: NSColor(srgbRed: 0.61, green: 0.91, blue: 0.87, alpha: 1), ending: .white)?
                .draw(in: path, angle: -30)
            let lower = NSBezierPath(
                ovalIn: NSRect(
                    x: bounds.width * 0.59, y: -bounds.height * 0.55, width: bounds.width * 0.82,
                    height: bounds.height * 1.20))
            NSGradient(
                starting: NSColor(srgbRed: 0.49, green: 0.36, blue: 0.74, alpha: 1),
                ending: NSColor(srgbRed: 0.17, green: 0.42, blue: 0.77, alpha: 1))?.draw(in: lower, angle: 30)
        }
    }
}

@MainActor private func snapshot(_ window: NSWindow, _ name: String, margin: CGFloat = 0) async throws {
    try await Task.sleep(nanoseconds: 265_000_000)
    if window === Desk.shared.main, let surface = window.contentView {
        print(
            "layout", name, window.frame.height, surface.frame.height,
            surface.subviews.map { $0.frame.height }, window.contentLayoutRect.height, window.minSize.height)
    }
    if CGPreflightScreenCaptureAccess() {
        let rect = window.frame.insetBy(dx: -margin, dy: -margin)
        let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let ourWindows = available.windows.filter {
            $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }
        guard !ourWindows.isEmpty, let screen = window.screen,
            let index = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let display = available.displays.first(where: { $0.displayID == index.uint32Value })
        else {
            throw Issue("Test window unavailable")
        }
        let filter = SCContentFilter(display: display, including: ourWindows)
        filter.includeMenuBar = false
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(
            x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY, width: rect.width,
            height: rect.height)
        config.showsCursor = false
        config.width = Int(rect.width * screen.backingScaleFactor)
        config.height = Int(rect.height * screen.backingScaleFactor)
        let img = try await Capture.waitForImage { completion in
            SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: config, completionHandler: completion)
        }
        precondition(img.width >= Int(rect.width) && img.height >= Int(rect.height))
        try img.png!.write(to: URL(fileURLWithPath: name + ".png"))
        if [
            "answer", "answer-dark", "selection", "overlay", "original", "extract-selection", "black",
            "white-frame", "keys",
        ].contains(name),
            let data = NSBitmapImageRep(cgImage: img).representation(
                using: .jpeg, properties: [.compressionFactor: 0.92])
        {
            try previewJPEG(data).write(to: URL(fileURLWithPath: name + ".jpg"))
        }
        print("PASS screen region", name, img.width, img.height)
    } else if let view = window.contentView {
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name + ".png"))
        print("PASS content only", name)
    }
    fflush(stdout)
}
@MainActor func runChecks(_ d: Desk) {
    Task {
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                "yj-check-" + UUID().uuidString)
            let prefs = LocalPreferences(folder: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let legacy = try JSONSerialization.data(withJSONObject: ["apiKey": "demo-value"])
            try legacy.write(to: folder.appendingPathComponent("settings.json"))
            var stored = try prefs.load()
            precondition(stored.provider == .deepseek)
            let first = try prefs.load().selected.key
            precondition(first == "demo-value")
            stored.selected.key = "second-value"
            try prefs.save(stored)
            let newValue = try prefs.load().selected.key
            precondition(newValue == "second-value")
            let attrs = try FileManager.default.attributesOfItem(
                atPath: folder.appendingPathComponent("settings.json").path)
            precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
            stored.saveKeys = false
            try prefs.save(stored)
            let removedValue = try prefs.load().selected.key
            precondition(removedValue == "")
            try FileManager.default.removeItem(at: folder)
            print("PASS plain file create, permissions, update and remove")
            Recognition.preheat()
            try await testServices(d)
            let api = d.client(for: d.local, with: .fixture("fixture"))
            let res = try await api.translate("Hi", to: .zh)
            precondition(res == "你好")
            let blocks = try await api.cloudOCR(Data("fixture".utf8), size: CGSize(width: 1000, height: 500))
            precondition(
                blocks.count == 2 && blocks[0].box == CGRect(x: 100, y: 100, width: 500, height: 100))
            let translated = try await api.translateBlocks(blocks, to: .zh)
            precondition(translated.map(\.translation) == ["太阳", "光"])
            do {
                _ = try await d.client(for: d.local, with: .fixture("malformed")).translateBlocks(
                    blocks, to: .zh)
                fatalError()
            } catch {}
            do {
                _ = try await d.client(for: d.local, with: .fixture("deny")).translate("Hello", to: .zh)
                fatalError()
            } catch {}
            print("PASS text, OCR, coordinate scaling, shuffled keys, missing keys and 401")
            fflush(stdout)
            try await checkScreenshotStream(d, blocks: blocks)
            try await checkScreenshotBackup(d, blocks: blocks)
            try await checkScreenshotDirection(d) { shot in
                try await snapshot(shot.toolbar, "repair", margin: 8)
            }
            try await checkRecovery(d)
            try await checkNetworkRecovery(d) { shot, name in
                try await snapshot(shot.toolbar, name, margin: 8)
            }
            let w = d.main!
            try await checkDraftAndShortcuts(d)
            checkAppearance(d)
            try await checkEditorAndPin(d)
            w.center()
            let backgroundRect = NSRect(
                x: w.frame.minX - 46, y: w.frame.maxY - 460, width: w.frame.width + 92, height: 506)
            let backdrop = NSWindow(
                contentRect: backgroundRect, styleMask: .borderless, backing: .buffered, defer: false)
            backdrop.isReleasedWhenClosed = false
            let color = Wallpaper(frame: NSRect(origin: .zero, size: backdrop.frame.size))
            backdrop.contentView = color
            backdrop.ignoresMouseEvents = true
            backdrop.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 4)
            backdrop.orderFront(nil)
            w.appearance = NSAppearance(named: .aqua)
            d.show()
            try await snapshot(w, "window", margin: 24)
            let emptyHeight = w.frame.height
            let firstTop = w.frame.maxY
            print("empty", w.frame, w.contentLayoutRect)
            precondition(emptyHeight < 245)
            color.neutral = true
            try await snapshot(w, "white", margin: 12)
            color.neutral = false
            w.appearance = NSAppearance(named: .darkAqua)
            try await snapshot(w, "dark", margin: 24)
            d.input = "The train leaves at eight. Let’s meet at the station a little earlier."
            d.busy = true
            try await snapshot(w, "busy", margin: 24)
            d.busy = false
            d.output = "火车八点出发。我们提前一会儿在车站见吧。"
            try await snapshot(w, "answer-dark", margin: 24)
            w.appearance = NSAppearance(named: .aqua)
            try await snapshot(w, "answer", margin: 24)
            print("answer", w.frame, w.contentLayoutRect)
            precondition(w.frame.height > emptyHeight + 72 && abs(w.frame.maxY - firstTop) <= 1)
            d.appearance.transparency = 0
            try await snapshot(w, "least-clear", margin: 24)
            d.appearance.transparency = 1
            try await snapshot(w, "most-clear", margin: 24)
            d.appearance = .standard
            checkOutsideClick(d)
            w.performClose(nil)
            precondition(!w.isVisible && d.output.count > 10)
            d.showInput()
            precondition(w.isVisible && !d.input.isEmpty && !d.output.isEmpty)
            d.newTranslation()
            try await Task.sleep(nanoseconds: 250_000_000)
            precondition(abs(w.frame.height - emptyHeight) <= 1)
            print("PASS compact window, answer expansion, reopen and clear")
            for (page, label) in [
                (KeySheet.Tab.services, "settings"), (.looks, "appearance"), (.style, "style"),
                (.keys, "keys"), (.services, "custom"), (.services, "remote"),
            ] {
                if label == "style" {
                    d.preferences.glossary = "attention = 注意力\ncontext window = 上下文窗口"
                    d.preferences.tone = .academic
                }
                if label == "custom" { d.preferences.provider = .custom }
                if label == "remote" {
                    d.preferences.provider = .deepseek
                    d.preferences.backupProvider = .qwen
                }
                let settings = NSWindow(
                    contentViewController: NSHostingController(rootView: KeySheet(d: d, starting: page)))
                settings.title = "设置"
                settings.level = w.level
                settings.ignoresMouseEvents = true
                settings.isReleasedWhenClosed = false
                settings.setFrameOrigin(
                    NSPoint(
                        x: w.frame.midX - settings.frame.width / 2,
                        y: w.frame.midY - settings.frame.height / 2))
                settings.orderFront(nil)
                try await snapshot(settings, label)
                settings.orderOut(nil)
                settings.close()
                d.preferences = Preferences()
            }
            w.setFrame(
                NSRect(x: w.frame.minX + 90, y: w.frame.minY + 40, width: 440, height: w.frame.height),
                display: true)
            d.input = String(repeating: Sample.input + " ", count: 17)
            try await Task.sleep(nanoseconds: 250_000_000)
            precondition(w.frame.height > emptyHeight + 100)
            d.output = String(repeating: Sample.chinese + " ", count: 17)
            try await Task.sleep(nanoseconds: 300_000_000)
            print("long", w.frame, w.contentLayoutRect)
            backdrop.setFrame(w.frame.insetBy(dx: -35, dy: -35), display: true)
            try await snapshot(w, "long")
            w.setFrame(
                NSRect(x: w.frame.minX, y: w.frame.minY + 40, width: 440, height: w.minSize.height),
                display: true)
            try await snapshot(w, "small")
            d.newTranslation()
            d.main.orderOut(nil)
            d.preferences = .fixture("fixture")
            let shot = Shot(image: Sample.original, at: nil, restore: false)
            d.shot = shot
            shot.blocks = Sample.blocks
            shot.rendering = Sample.translated
            shot.launch(recognize: false)
            backdrop.setFrame(
                shot.panel.frame.union(shot.toolbar.frame).insetBy(dx: -120, dy: -120), display: true)
            try await snapshot(shot.toolbar, "bar", margin: 8)
            try await snapshot(shot.panel, "overlay", margin: 88)
            shot.peek(true)
            try await snapshot(shot.panel, "original", margin: 88)
            shot.peek(false)
            precondition(shot.pairedText.contains(Sample.input + "\n" + Sample.chinese))
            shot.failure = "密钥无效或没有访问权限，请检查 API Key。"
            shot.positionBar()
            try await snapshot(shot.toolbar, "failure", margin: 8)
            shot.failure = ""
            shot.positionBar()
            try await snapshot(shot.panel, "translated")
            shot.peek(true)
            precondition(shot.showingOriginal)
            shot.peek(false)
            shot.detail(1, anchor: shot.canvas.area(1))
            try await Task.sleep(nanoseconds: 300_000_000)
            precondition(
                NSApp.windows.contains {
                    $0.isVisible && $0 !== w && $0 !== shot.panel && $0 !== shot.toolbar && $0 !== backdrop
                })
            checkShotClicks(d, shot)
            try await previewSelection(d, backdrop)
            let before = TransportFixture.received
            let read = Shot(image: Sample.original, at: nil, restore: false)
            d.shot = read
            read.launch(extractOnly: true)
            for _ in 0..<600 where read.blocks.isEmpty && read.failure.isEmpty {
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            print(
                "OCR only", read.textOnly, "result", read.hasResult, "blocks", read.blocks.count, "requests",
                TransportFixture.received - before, "status", read.failure)
            fflush(stdout)
            guard
                read.textOnly && !read.hasResult && !read.blocks.isEmpty
                    && TransportFixture.received == before
            else { throw Issue("Unexpected OCR-only result") }
            try await snapshot(read.toolbar, "extract", margin: 8)
            read.close()
            print("PASS Vision-only extraction sends zero requests")
            backdrop.orderOut(nil)
            backdrop.close()
            print("PASS windows, comparison, popover and close")
            fflush(stdout)
            let time = Date()
            let results = try await Recognition.local(Sample.original)
            print("Demo recognition", results.count, Date().timeIntervalSince(time))
            fflush(stdout)
            for block in results { print(block.text) }
            try? FileManager.default.removeItem(at: LocalPreferences.testFolder)
            print("PASS native Vision + renderer")
            fflush(stdout)
            exit(0)
        } catch {
            print("FAIL", error)
            exit(1)
        }
    }
}

@MainActor private func previewSelection(_ d: Desk, _ backdrop: NSWindow) async throws {
    let frame = backdrop.frame
    let pageRect = NSRect(x: frame.midX - 340, y: frame.midY - 127, width: 680, height: 254)
    let page = NSWindow(contentRect: pageRect, styleMask: .borderless, backing: .buffered, defer: false)
    let picture = NSImageView(frame: NSRect(origin: .zero, size: pageRect.size))
    picture.imageScaling = .scaleProportionallyUpOrDown
    picture.image = Sample.original.appImage
    page.contentView = picture
    page.ignoresMouseEvents = true
    page.isReleasedWhenClosed = false
    page.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 3)
    page.orderFront(nil)
    let overlay = FloatingPanel(frame: pageRect)
    overlay.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2)
    overlay.hasShadow = false
    overlay.ignoresMouseEvents = true
    let selection = SelectionView(frame: NSRect(origin: .zero, size: pageRect.size))
    selection.outline = d.appearance.outline
    selection.rect = NSRect(x: 241, y: 18, width: 425, height: 190)
    overlay.contentView = selection
    overlay.orderFront(nil)
    for (style, label) in [
        (OutlineColor.borderless, "selection"), (.ink, "black"), (.snow, "white-frame"), (.sky, "sky"),
    ] {
        selection.outline = style
        selection.needsDisplay = true
        try await snapshot(overlay, label)
    }
    selection.optionPressed = true
    selection.outline = .borderless
    selection.needsDisplay = true
    try await snapshot(overlay, "extract-selection")
    var blank = false
    var noSelection = false
    selection.start = CGPoint(x: 10, y: 12)
    selection.blank = { blank = true }
    selection.complete = { noSelection = $0 == nil }
    let click = NSEvent.mouseEvent(
        with: .leftMouseUp, location: NSPoint(x: 10, y: 12), modifierFlags: [], timestamp: 0,
        windowNumber: overlay.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    selection.mouseUp(with: click)
    precondition(noSelection && blank)
    selection.start = CGPoint(x: 400, y: 160)
    var selected: NSRect?
    selection.complete = { selected = $0 }
    let drag = NSEvent.mouseEvent(
        with: .leftMouseUp, location: NSPoint(x: 190, y: 20), modifierFlags: [.option], timestamp: 0,
        windowNumber: overlay.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    selection.mouseUp(with: drag)
    precondition(selection.textOnly && selected?.height == 140 && selected?.width == 210)
    overlay.close()
    page.close()
    print("PASS click to cancel region, reverse drag selects an exact rectangle")
}
