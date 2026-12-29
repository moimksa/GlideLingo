import AppKit
import QuartzCore
import ScreenCaptureKit

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var copyAction: ((Bool) -> Void)?
    var escape: (() -> Void)?
    var space: ((Bool) -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 8 && event.modifierFlags.contains(.command),
            let copyAction
        {
            copyAction(event.modifierFlags.contains(.shift))
            return
        }
        if event.type == .keyDown && event.keyCode == 53, let escape {
            escape()
            return
        }
        if (event.type == .keyDown || event.type == .keyUp) && event.keyCode == 49, let space {
            space(event.type == .keyDown)
            return
        }
        super.sendEvent(event)
    }
    override func resignKey() {
        space?(false)
        super.resignKey()
    }
    convenience init(frame: NSRect) {
        self.init(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isRestorable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }
}

@MainActor
final class CropSelector {
    private var windows: [NSPanel] = []
    var isSelecting: Bool { !windows.isEmpty }
    private var selected: ((CGRect?) -> Void)?
    private(set) var textOnly = false
    func begin(
        outline: OutlineColor, ocrOnly: Bool, blank: @escaping () -> Void,
        _ callback: @escaping (CGRect?) -> Void
    ) {
        finish(nil)
        textOnly = ocrOnly
        selected = callback
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let panel = FloatingPanel(frame: screen.frame)
            panel.title = "GlideLingo · 截图框选"
            panel.level = .screenSaver
            panel.hasShadow = false
            let area = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            area.setAccessibilityElement(true)
            area.setAccessibilityRole(.group)
            area.setAccessibilityLabel("拖动框选，按 Esc 取消")
            area.outline = outline
            area.forceTextOnly = ocrOnly
            area.blank = blank
            area.complete = { [weak self, weak area] rect in
                self?.textOnly = area?.textOnly ?? ocrOnly
                self?.finish(rect)
            }
            panel.escape = { [weak self] in self?.finish(nil) }
            panel.contentView = area
            panel.acceptsMouseMovedEvents = true
            panel.orderFrontRegardless()
            if screen.frame.contains(mouse) { panel.makeKey() }
            windows.append(panel)
        }
        if windows.isEmpty { finish(nil) }
    }
    func finish(_ area: CGRect?) {
        windows.forEach {
            $0.orderOut(nil)
            $0.close()
        }
        windows.removeAll()
        let callback = selected
        selected = nil
        callback?(area)
    }
}

final class SelectionView: NSView {
    var complete: ((CGRect?) -> Void)?
    var blank: (() -> Void)?
    var outline: OutlineColor = .borderless
    var forceTextOnly = false
    var optionPressed = false
    var textOnly: Bool { forceTextOnly || optionPressed }
    override func flagsChanged(with event: NSEvent) {
        optionPressed = event.modifierFlags.contains(.option)
        needsDisplay = true
    }
    var start: CGPoint?
    var rect = CGRect.zero
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func rightMouseDown(with event: NSEvent) { complete?(nil) }
    override func mouseDown(with event: NSEvent) {
        optionPressed = event.modifierFlags.contains(.option)
        start = convert(event.locationInWindow, from: nil)
        window?.makeKey()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        optionPressed = event.modifierFlags.contains(.option)
        guard let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        rect =
            CGRect(
                x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x),
                height: abs(p.y - start.y)
            ).intersection(bounds).integral
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard let start = self.start else { return }
        let end = convert(event.locationInWindow, from: nil)
        if hypot(start.x - end.x, start.y - end.y) < 4 {
            blank?()
            complete?(nil)
            return
        }
        guard let window, rect.width >= 12, rect.height >= 10 else {
            self.start = nil
            rect = .zero
            needsDisplay = true
            return
        }
        complete?(window.convertToScreen(rect))
    }
    override func draw(_ dirtyRect: NSRect) {
        let selecting = !rect.isEmpty
        // Paint only outside the crop. A soft contact shadow defines the opening
        // even when the optional outline is disabled.
        NSColor(white: 0, alpha: 0.002).setFill()
        bounds.fill(using: .copy)
        let outside = NSBezierPath(rect: bounds)
        outside.windingRule = .evenOdd
        let radius = min(5, min(rect.width, rect.height) / 5)
        let cut = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        if selecting { outside.append(cut) }
        NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: selecting ? 0.20 : 0.11).setFill()
        outside.fill()
        if selecting {
            NSGraphicsContext.saveGraphicsState()
            outside.addClip()
            shadow(blur: 16, offset: -4, opacity: 0.28)
            NSColor.black.setFill()
            cut.fill()
            NSGraphicsContext.restoreGraphicsState()
            if outline != .borderless {
                let line = NSBezierPath(
                    roundedRect: rect.insetBy(dx: -0.5, dy: -0.5), xRadius: radius + 0.5,
                    yRadius: radius + 0.5)
                (outline == .ink ? NSColor.white : NSColor.black).withAlphaComponent(0.24).setStroke()
                line.lineWidth = 1.8
                line.stroke()
                outline.color.setStroke()
                line.lineWidth = 1
                line.stroke()
            }
        }
        drawBadge(selecting)
    }

    private func shadow(blur: CGFloat, offset: CGFloat, opacity: CGFloat) {
        let effect = NSShadow()
        effect.shadowColor = NSColor.black.withAlphaComponent(opacity)
        effect.shadowBlurRadius = blur
        effect.shadowOffset = CGSize(width: 0, height: offset)
        effect.set()
    }

    private func drawBadge(_ selecting: Bool) {
        let sizeText = "\(Int(rect.width)) × \(Int(rect.height))"
        let message =
            selecting
            ? (textOnly ? "只取字   ·   \(sizeText)" : sizeText)
            : (textOnly ? "拖动取字    ·    Esc 取消" : "拖动翻译     ⌥ 只取字     Esc 取消")
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor(white: 0.24, alpha: 0.88),
            .font: selecting
                ? NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
                : NSFont.systemFont(ofSize: 13, weight: .medium),
        ]
        let size = (message as NSString).size(withAttributes: attrs)
        let width = ceil(size.width) + 30
        let height: CGFloat = selecting ? 30 : 38
        var x = (bounds.width - width) / 2
        var y = bounds.maxY - 102
        if selecting {
            x = rect.minX
            if rect.maxY + height + 15 <= bounds.maxY {
                y = rect.maxY + 10
            } else if rect.minY >= height + 15 {
                y = rect.minY - height - 10
            } else if rect.minX >= width + 14 {
                x = rect.minX - width - 10
                y = rect.maxY - height - 4
            } else if bounds.maxX - rect.maxX >= width + 14 {
                x = rect.maxX + 10
                y = rect.maxY - height - 4
            } else {
                return
            }
        }
        let frame = CGRect(
            x: max(6, min(floor(x), bounds.width - width - 6)), y: floor(y), width: width, height: height)
        let capsule = NSBezierPath(roundedRect: frame, xRadius: height / 2, yRadius: height / 2)
        NSGraphicsContext.saveGraphicsState()
        shadow(blur: 10, offset: -3, opacity: 0.19)
        NSColor(white: 0.99, alpha: 0.92).setFill()
        capsule.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(white: 1, alpha: 0.1), ending: NSColor(white: 1, alpha: 0.65))?.draw(
            in: capsule, angle: 90)
        NSColor(white: 0, alpha: 0.15).setStroke()
        capsule.lineWidth = 0.65
        capsule.stroke()
        let hairline = NSBezierPath(
            roundedRect: frame.insetBy(dx: 0.75, dy: 0.75), xRadius: height / 2 - 0.75,
            yRadius: height / 2 - 0.75)
        NSColor.white.withAlphaComponent(0.86).setStroke()
        hairline.lineWidth = 0.8
        hairline.stroke()
        (message as NSString).draw(
            at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + 0.5),
            withAttributes: attrs)
    }
}

enum Capture {
    // Let the window server remove the selection mask before reading the region.
    static func settleNanoseconds(refreshRate: Int) -> UInt64 {
        let fps = min(60, max(24, refreshRate > 0 ? refreshRate : 60))
        return 2_000_000_000 / UInt64(fps)
    }

    @MainActor static func image(rect: CGRect) async throws -> CGImage {
        guard let primary = NSScreen.screens.first else { throw Issue("没找到显示器。") }
        let cgRect = CGRect(
            x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rate = NSScreen.screens.first { $0.frame.contains(center) }?.maximumFramesPerSecond ?? 60
        CATransaction.flush()
        try await Task.sleep(nanoseconds: settleNanoseconds(refreshRate: rate))
        return try await waitForImage { completion in
            SCScreenshotManager.captureImage(in: cgRect, completionHandler: completion)
        }
    }

    // ScreenCaptureKit can call back with neither an image nor an error. Swift's
    // synthesized async bridge traps on this combination before catch can run.
    private final class Pending: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<CGImage, Error>?

        func install(_ value: CheckedContinuation<CGImage, Error>) {
            lock.withLock { continuation = value }
        }

        func finish(_ result: Result<CGImage, Error>) {
            let pending = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            pending?.resume(with: result)
        }
    }

    @MainActor static func waitForImage(
        timeout: TimeInterval = 4,
        start: (@escaping @Sendable (CGImage?, Error?) -> Void) -> Void
    ) async throws -> CGImage {
        let pending = Pending()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.install(continuation)
                guard !Task.isCancelled else {
                    pending.finish(.failure(CancellationError()))
                    return
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    pending.finish(.failure(Issue("截屏超时，请重新框选或粘贴图片。")))
                }
                start { image, error in
                    if let error {
                        pending.finish(.failure(error))
                    } else if let image {
                        pending.finish(.success(image))
                    } else {
                        pending.finish(.failure(Issue("系统没有返回截图，请重新框选或粘贴图片。")))
                    }
                }
            }
        } onCancel: {
            pending.finish(.failure(CancellationError()))
        }
    }
}
