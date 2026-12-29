import AppKit
import SwiftUI

struct ShotTimings {
    var capture: TimeInterval?
    var recognition: TimeInterval?
    var recognitionLabel = "本机识别"
    var translationLabel = "翻译"
    var translation: TimeInterval?
    var response: TimeInterval?
    var firstContent: TimeInterval?
    var backupStart: TimeInterval?
    var backupTitle = ""
    var backupReason: String?
    var layout: TimeInterval?

    var rows: [String] {
        let steps = [
            ("截屏", capture), (recognitionLabel, recognition), (translationLabel, translation),
            ("收到服务器响应", response), ("收到首段译文", firstContent), ("启用" + backupTitle, backupStart),
            ("排版", layout),
        ]
        var rows = steps.compactMap { label, duration -> String? in
            guard let seconds = duration else { return nil }
            let time =
                seconds < 1
                ? "\(max(1, Int((seconds * 1000).rounded()))) 毫秒" : String(format: "%.2f 秒", seconds)
            return "\(label)    \(time)"
        }
        if let backupReason { rows.append("首次切换原因    " + backupReason) }
        return rows
    }
}

@MainActor
final class Shot: ObservableObject {
    let local = AppleTranslator()
    let image: CGImage
    let restore: Bool
    let frame: CGRect
    let screen: NSScreen
    private var worker: Task<Void, Never>?
    private var tipTask: Task<Void, Never>?
    var panel: FloatingPanel!
    var toolbar: FloatingPanel!
    var canvas: PhotoView!
    private var popover: NSPopover?
    private var closed = false
    @Published var blocks = [Block]()
    @Published var rendering: CGImage?
    @Published var timings = ShotTimings()
    private(set) var previewImage: CGImage?
    private var previewTask: Task<Void, Never>?
    private var draftBlocks = [Block]()
    private var nextPreview = 0.0
    private var backupRequests = 0

    var displayedImage: CGImage {
        if original || peeking { return image }
        return rendering ?? previewImage ?? image
    }
    @Published var original = false
    @Published var peeking = false
    @Published var progress = ""
    @Published var failure = ""
    @Published var feedback = ""
    // A typed draft may be translating *into* English while the reader is
    // looking at an English paper. Overrides belong to this image alone.
    @Published var target: Target = .auto
    @Published private(set) var untranslated = [Int]()
    private struct Attempt {
        let items: [Block]
        let language: Target
        let repair: Bool
        let cloud: Bool
        let provider: Provider
        let wholeResponse: Bool
        let started: TimeInterval
    }
    @Published private var pending: Attempt?
    private var interrupted: Attempt?
    @Published private(set) var useWholeRetry = false
    @Published private(set) var stoppedByUser = false
    var canStop: Bool { pending != nil }
    var canUseApple: Bool {
        guard let attempt = pending ?? interrupted else { return false }
        return !closed && attempt.provider != .apple && !textOnly
    }
    var translationStart: TimeInterval? { pending?.started }
    var retryLabel: String {
        useWholeRetry && Desk.shared.preferences.provider == .deepseek ? "完整重试" : "重试"
    }
    private var failedCloudOCR = false
    private var failedLocalOCR = false
    var offersRepair: Bool { !active && failure.isEmpty && !untranslated.isEmpty }
    @Published var cloud = false
    private var lastSuccess: Target?
    var hasResult: Bool { rendering != nil }
    @Published var textOnly = false
    var needsKey: Bool { !Desk.shared.preferences.ready }
    var showingOriginal: Bool { original || peeking || !hasResult }
    var active: Bool { !progress.isEmpty }
    init(image: CGImage, at rect: CGRect?, restore: Bool) {
        self.image = image
        self.restore = restore
        let monitor =
            NSScreen.screens.first(where: {
                $0.frame.contains(rect.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation)
            }) ?? NSScreen.main!
        screen = monitor
        let area = monitor.visibleFrame
        if let rect {
            frame = rect
        } else {
            let w = CGFloat(image.width)
            let h = CGFloat(image.height)
            let scale = min(
                max(1 / monitor.backingScaleFactor, min(1, 820 / w)), (area.width - 74) / w,
                (area.height - 146) / h)
            frame =
                CGRect(
                    x: area.midX - w * scale / 2, y: area.midY + 28 - h * scale / 2, width: w * scale,
                    height: h * scale
                ).integral
        }
    }
    func launch(recognize: Bool = true, extractOnly: Bool = false) {
        textOnly = extractOnly
        panel = FloatingPanel(frame: frame)
        panel.hasShadow = true
        panel.acceptsMouseMovedEvents = true
        canvas = PhotoView(frame: CGRect(origin: .zero, size: frame.size))
        canvas.shot = self
        canvas.wantsLayer = true
        canvas.layer?.cornerRadius = 5
        canvas.layer?.cornerCurve = .continuous
        canvas.layer?.masksToBounds = true
        panel.contentView = canvas
        toolbar = FloatingPanel(frame: CGRect(x: 0, y: 0, width: 422, height: 56))
        toolbar.hasShadow = true
        let host = NSHostingView(rootView: Bar(shot: self, desk: Desk.shared))
        host.sizingOptions = []
        toolbar.contentView = host
        for p in [panel!, toolbar!] {
            p.copyAction = { [weak self] both in
                guard let self, !self.blocks.isEmpty else { return }
                if both && self.hasResult { self.copyPairs() } else { self.copy(!self.showingOriginal) }
            }
            p.escape = { [weak self] in self?.close() }
            p.space = { [weak self] pressed in
                self?.peeking = pressed
                self?.redraw()
            }
        }
        positionBar()
        #if CHECKS
            panel.ignoresMouseEvents = true
            toolbar.ignoresMouseEvents = true
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2)
            toolbar.level = panel.level
        #endif
        panel.orderFrontRegardless()
        panel.addChildWindow(toolbar, ordered: .above)
        toolbar.orderFrontRegardless()
        #if !CHECKS
            panel.makeKey()
        #endif
        Desk.shared.updateOutsideMonitor()
        if recognize { process(recognize: true) } else { redraw() }
    }
    func contains(_ point: CGPoint) -> Bool {
        guard !closed else { return false }
        for window in [panel, toolbar, popover?.contentViewController?.view.window] {
            if let window, window.isVisible, window.frame.contains(point) { return true }
        }
        return false
    }
    func positionBar() {
        let f = panel.frame
        let area = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let notice = !failure.isEmpty || offersRepair
        let w = min(notice ? 490 : (textOnly ? 352 : (active ? 462 : 424)), area.width)
        let h: CGFloat = notice ? 96 : 52
        let x = max(area.minX, min(area.maxX - w, f.minX))
        let y: CGFloat
        if f.maxY + h + 8 <= area.maxY {
            y = f.maxY + 8
        } else if f.minY - h - 8 >= area.minY {
            y = f.minY - h - 8
        } else {
            y = area.minY + 3
        }
        toolbar.setFrame(CGRect(x: x, y: y, width: w, height: h), display: true)
    }
    func redraw() { canvas?.needsDisplay = true }
    private func clearPreview() {
        previewTask?.cancel()
        previewTask = nil
        draftBlocks = []
        previewImage = nil
        nextPreview = 0
    }

    private func receive(_ event: ScreenshotUpdate, since start: TimeInterval) {
        guard !closed, pending != nil, !Task.isCancelled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        switch event {
        case .response:
            if timings.response == nil {
                timings.response = now - start
                if backupRequests == 0 { progress = "等待首段译文…" }
            }
        case .keepAlive:
            if timings.firstContent == nil && backupRequests == 0 { progress = "DeepSeek 处理中…" }
        case .firstContent:
            if timings.firstContent == nil {
                timings.firstContent = now - start
                if backupRequests == 0 { progress = "接收译文中…" }
            }
        case .backupStarted(let service, let reason):
            backupRequests += 1
            if timings.backupStart == nil {
                timings.backupStart = now - start
                timings.backupReason = reason
                timings.backupTitle = service.title
                timings.translationLabel = "翻译（含" + service.title + "）"
            }
            progress = "已切换至" + service.title + "…"
        case .backupFinished:
            backupRequests -= 1
            if backupRequests == 0 { progress = "接收译文中…" }
        case .preview(let values):
            guard !draftBlocks.isEmpty else { return }
            for (key, value) in values {
                if let index = Int(key), draftBlocks.indices.contains(index) {
                    draftBlocks[index].translation = value
                }
            }
            guard previewTask == nil, now >= nextPreview else { return }
            nextPreview = now + 0.15
            previewTask = Task { [image, draftBlocks] in
                guard !Task.isCancelled else { return }
                let preview = await Typeset.compose(image, draftBlocks)
                guard !Task.isCancelled, !self.closed else { return }
                self.previewImage = preview
                self.previewTask = nil
                self.redraw()
            }
        }
    }

    func dismissRepair() {
        untranslated.removeAll()
        positionBar()
    }

    func stopTranslation() {
        guard !closed, let attempt = pending, canStop else { return }
        worker?.cancel()
        pending = nil
        clearPreview()
        timings.translation = ProcessInfo.processInfo.systemUptime - attempt.started
        interrupted = attempt
        useWholeRetry = attempt.provider == .deepseek && !attempt.wholeResponse
        if let old = lastSuccess { target = old }
        progress = ""
        stoppedByUser = true
        failure = "已停止翻译，原文已保留。"
        redraw()
        positionBar()
    }

    func useAppleOnce() {
        guard canUseApple else { return }
        if active { stopTranslation() }
        guard let interrupted, interrupted.provider != .apple else { return }
        target = interrupted.language
        process(repair: interrupted.repair, retryPrevious: true, appleOnce: true)
    }

    func retry() {
        guard !closed, !active else { return }
        if failedCloudOCR {
            confirmCloud()
        } else if let interrupted {
            target = interrupted.language
            process(
                repair: interrupted.repair, retryPrevious: true, appleOnce: interrupted.provider == .apple)
        } else {
            process(recognize: blocks.isEmpty || failedLocalOCR, retryAccurate: true)
        }
    }

    func process(
        recognize: Bool = false, upload: Bool = false, repair: Bool = false, retryAccurate: Bool = false,
        retryPrevious: Bool = false, appleOnce: Bool = false
    ) {
        if repair && (active || !hasResult || untranslated.isEmpty || upload || recognize) { return }
        let retryIndices = repair ? untranslated : []
        worker?.cancel()
        clearPreview()
        backupRequests = 0
        timings = ShotTimings(capture: recognize && blocks.isEmpty ? timings.capture : nil)
        failure = ""
        feedback = ""
        let previous = retryPrevious ? interrupted : nil
        // The local alternative is explicit and scoped to this attempt. Never
        // copy cloud credentials or change the user's default provider.
        let client = Desk.shared.client(
            for: local, with: appleOnce ? Preferences(provider: .apple) : nil, screenshot: true)
        let whole =
            client.preferences.wholeDeepSeek
            || (client.provider == .deepseek && retryPrevious
                && (useWholeRetry || previous?.wholeResponse == true))
        pending = nil
        interrupted = nil
        useWholeRetry = false
        stoppedByUser = false
        failedCloudOCR = false
        failedLocalOCR = false
        let name = client.provider == .apple ? "Apple" : client.provider.title
        timings.recognitionLabel = upload ? "云端识别" : "本机识别"
        timings.translationLabel = name + (repair ? " 补译" : " 翻译")
        let translating: String
        if whole {
            translating = "等待完整译文…"
        } else if client.provider == .deepseek {
            translating = "等待 DeepSeek 响应…"
        } else {
            translating = timings.translationLabel + "中…"
        }
        progress = upload || recognize ? timings.recognitionLabel + "中…" : translating
        positionBar()
        let extractOnly = textOnly
        let destination = target
        worker = Task { [self] in
            var startedStep = ProcessInfo.processInfo.systemUptime
            defer {
                if !Task.isCancelled {
                    self.pending = nil
                    self.clearPreview()
                    self.progress = ""
                    self.redraw()
                    self.positionBar()
                }
            }
            do {
                try Task.checkCancellation()
                var items = previous?.items ?? self.blocks
                if upload {
                    guard let png = self.image.png else { throw Issue("图片无法编码。") }
                    items = try await client.cloudOCR(png, size: self.image.pixelSize)
                } else if recognize {
                    items = try await Recognition.local(self.image, retryAccurate: retryAccurate)
                }
                try Task.checkCancellation()
                if recognize || upload {
                    self.timings.recognition = ProcessInfo.processInfo.systemUptime - startedStep
                    if items.first?.quick == true { self.timings.recognitionLabel = "本机识别（快速）" }
                }
                guard !items.isEmpty else { throw Issue("请重新框选文字区域。") }
                if self.rendering == nil {
                    if upload || recognize { self.cloud = upload }
                    self.blocks = items
                    self.redraw()
                }
                guard !extractOnly, client.preferences.ready else { return }
                self.progress = translating
                // Preserve an earlier verified translation during a retry. Avoid a
                // second full-size bitmap for unusually large images.
                if self.rendering == nil && self.image.width * self.image.height <= 8_000_000 {
                    self.draftBlocks = items
                }
                let sent = ProcessInfo.processInfo.systemUptime
                startedStep = sent
                let sourceIsCloud = previous?.cloud ?? ((upload || recognize) ? upload : self.cloud)
                self.pending = Attempt(
                    items: items, language: destination, repair: repair, cloud: sourceIsCloud,
                    provider: client.provider, wholeResponse: whole, started: sent)
                // Only send suspect regions on an explicit repair. Keep all other
                // translations and the last complete image intact until success.
                let selected = repair ? retryIndices.map { items[$0] } : items
                let language: Target = repair && destination == .auto ? .zh : destination
                let values = try await client.translateBlocks(
                    selected, to: language, repairingEnglish: repair, wholeResponse: whole
                ) { [weak self] event in
                    self?.receive(event, since: sent)
                }
                try Task.checkCancellation()
                self.pending = nil
                var translated = values
                if repair {
                    translated = items
                    for (index, block) in zip(retryIndices, values) { translated[index] = block }
                }
                let received = ProcessInfo.processInfo.systemUptime
                self.timings.translation = received - sent
                self.progress = "排版中…"
                self.previewTask?.cancel()
                let result = await Typeset.compose(self.image, translated)
                try Task.checkCancellation()
                self.timings.layout = ProcessInfo.processInfo.systemUptime - received
                self.popover?.close()
                self.blocks = translated
                self.untranslated = destination.untranslatedEnglish(in: translated)
                self.rendering = result
                self.original = false
                self.lastSuccess = destination
                self.cloud = sourceIsCloud
            } catch {
                if !Task.isCancelled {
                    let elapsed = ProcessInfo.processInfo.systemUptime - startedStep
                    let recognizing = self.timings.recognition == nil && (recognize || upload)
                    if recognizing {
                        self.timings.recognition = elapsed
                        self.failedCloudOCR = upload
                        self.failedLocalOCR = recognize && !upload
                        self.failure = self.timings.recognitionLabel + "失败。" + error.localizedDescription
                    } else {
                        self.timings.translation = elapsed
                        self.interrupted = self.pending
                        self.useWholeRetry =
                            client.provider == .deepseek && !whole
                            && (error as? Issue)?.retryWithoutStreaming == true
                        let prefix =
                            self.timings.backupStart == nil ? self.timings.translationLabel + "失败。" : ""
                        self.failure = prefix + error.localizedDescription
                    }
                    if let old = self.lastSuccess { self.target = old }
                }
            }
        }
    }
    func translateExtraction() {
        guard !active, !blocks.isEmpty else { return }
        if needsKey {
            configure()
            return
        }
        textOnly = false
        process()
    }
    func configure() {
        panel.orderOut(nil)
        toolbar.orderOut(nil)
        Desk.shared.settings()
    }
    func restoreAfterSettings() {
        Desk.shared.hideMain()
        panel.makeKeyAndOrderFront(nil)
        toolbar.orderFrontRegardless()
        Desk.shared.updateOutsideMonitor()
        objectWillChange.send()
    }
    func confirmCloud() {
        guard !textOnly, Desk.shared.preferences.provider == .deepseek else { return }
        if needsKey {
            configure()
            return
        }
        let alert = NSAlert()
        alert.messageText = "将当前选区发送到 DeepSeek OCR？"
        alert.informativeText =
            "仅这一次上传当前选区或导入的整张图片，使用同一个 API Key 识别版面，再翻译文字。OCR 和翻译均按 DeepSeek 费率计费。请确认图片中没有需要保密的信息。"
        alert.addButton(withTitle: "上传并重识别")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .modalPanel
        if alert.runModal() == .alertFirstButtonReturn { process(upload: true) }
    }
    func peek(_ value: Bool) {
        original = value
        redraw()
    }
    func detail(_ i: Int, anchor: NSRect) {
        popover?.close()
        guard blocks.indices.contains(i) else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.animates = false
        p.contentViewController = NSHostingController(rootView: Pair(block: blocks[i]))
        p.show(relativeTo: anchor, of: canvas, preferredEdge: .maxY)
        popover = p
    }
    func info(_ text: String) {
        feedback = text
        tipTask?.cancel()
        tipTask = Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if !Task.isCancelled { self.feedback = "" }
        }
    }
    func copy(_ translated: Bool) {
        copyText(blocks.map { translated ? $0.translation : $0.text }.joined(separator: "\n\n"))
        info(translated ? "已复制译文" : "已复制原文")
    }
    var pairedText: String {
        blocks.map { $0.text + "\n" + $0.translation }.joined(separator: "\n\n")
    }
    func copyPairs() {
        guard hasResult else { return }
        copyText(pairedText)
        info("已复制双语")
    }
    func copyPicture() {
        guard let rendering else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([rendering.appImage])
        info("已复制译图")
    }
    func save() {
        guard let rendering else { return }
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "GlideLingo-译图.png"
        picker.allowedContentTypes = [.png]
        picker.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            do {
                guard let data = rendering.png else { throw Issue("图片无法编码。") }
                try data.write(to: url, options: .atomic)
                info("已保存译图")
            } catch {
                failure = error.localizedDescription
                positionBar()
            }
        }
    }
    func dismissOutside() {
        close(restore: false)
        if restore { Desk.shared.restorePinnedEditor() }
    }
    func close(restore shouldReturn: Bool = true) {
        guard !closed else { return }
        closed = true
        worker?.cancel()
        pending = nil
        interrupted = nil
        clearPreview()
        tipTask?.cancel()
        popover?.close()
        panel.removeChildWindow(toolbar)
        toolbar.contentView = nil
        panel.orderOut(nil)
        toolbar.orderOut(nil)
        panel.close()
        toolbar.close()
        if Desk.shared.shot === self { Desk.shared.shot = nil }
        if shouldReturn && restore { Desk.shared.show() }
        Desk.shared.updateOutsideMonitor()
    }
}

final class PhotoView: NSView {
    weak var shot: Shot?
    private var highlight: Int?
    private var start: NSPoint?
    private var origin: NSPoint?
    private var dragged = false
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited],
                owner: self, userInfo: nil))
    }
    func area(_ i: Int) -> NSRect {
        guard let shot, shot.blocks.indices.contains(i) else { return .zero }
        let box = shot.blocks[i].box
        let sx = bounds.width / CGFloat(shot.image.width)
        let sy = bounds.height / CGFloat(shot.image.height)
        return CGRect(x: box.minX * sx, y: box.minY * sy, width: box.width * sx, height: box.height * sy)
            .insetBy(dx: -2, dy: -2)
    }
    func block(_ event: NSEvent) -> Int? {
        let p = convert(event.locationInWindow, from: nil)
        return shot?.blocks.indices.first { area($0).contains(p) }
    }
    override func mouseMoved(with event: NSEvent) {
        highlight = block(event)
        needsDisplay = true
        (highlight == nil ? NSCursor.openHand : NSCursor.pointingHand).set()
    }
    override func mouseExited(with event: NSEvent) {
        highlight = nil
        needsDisplay = true
        NSCursor.arrow.set()
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        dragged = false
        start = NSEvent.mouseLocation
        origin = window?.frame.origin
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start, let origin, let shot else { return }
        let p = NSEvent.mouseLocation
        if hypot(p.x - start.x, p.y - start.y) >= 4 { dragged = true }
        guard dragged else { return }
        let r = shot.screen.frame
        window?.setFrameOrigin(
            NSPoint(
                x: min(r.maxX - bounds.width, max(r.minX, origin.x + p.x - start.x)),
                y: min(r.maxY - bounds.height, max(r.minY, origin.y + p.y - start.y))))
        shot.positionBar()
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            start = nil
            origin = nil
        }
        guard !dragged else { return }
        if let idx = block(event) {
            shot?.detail(idx, anchor: area(idx))
        } else if let shot, !shot.active, !shot.blocks.isEmpty,
            bounds.contains(convert(event.locationInWindow, from: nil))
        {
            shot.dismissOutside()
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let shot else { return }
        let photo = shot.displayedImage
        photo.appImage.draw(
            in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high])
        if let i = highlight, shot.blocks.indices.contains(i), !shot.peeking {
            let path = NSBezierPath(roundedRect: area(i), xRadius: 4, yRadius: 4)
            let frameStyle = Desk.shared.appearance.outline
            let accent = frameStyle == .borderless ? NSColor.controlAccentColor : frameStyle.color
            accent.withAlphaComponent(0.085).setFill()
            path.fill()
            if frameStyle != .borderless {
                accent.withAlphaComponent(0.78).setStroke()
                path.lineWidth = 1
                path.stroke()
            }
        }
        let frameStyle = Desk.shared.appearance.outline
        if frameStyle != .borderless {
            frameStyle.color.withAlphaComponent(0.9).setStroke()
            let border = NSBezierPath(
                roundedRect: bounds.insetBy(dx: 0.55, dy: 0.55), xRadius: 4.5, yRadius: 4.5)
            border.lineWidth = 1.1
            border.stroke()
        }
    }
}
