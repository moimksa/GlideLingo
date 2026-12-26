import AppKit
import Carbon.HIToolbox

enum TranslationShortcut: UInt32, CaseIterable {
    case input = 1
    case capture
    static let modifiers = UInt32(controlKey | shiftKey)
    var code: UInt32 { UInt32(self == .input ? kVK_ANSI_A : kVK_ANSI_S) }
    var keys: String { self == .input ? "⌃⇧A" : "⌃⇧S" }
    var title: String { self == .input ? "输入翻译" : "截图翻译" }
    static func local(_ event: NSEvent) -> Self? {
        guard event.type == .keyDown,
            event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.control, .shift]
        else { return nil }
        return allCases.first { $0.code == UInt32(event.keyCode) }
    }
}

// Keep the editor in place. Extra lines and the result unfold below it.
struct ComposerSize: Equatable {
    static let editorMin: CGFloat = 50
    static let inset: CGFloat = 16
    static let top: CGFloat = 8
    static let chrome: CGFloat = 76 + inset + top
    let editor: CGFloat
    let answer: CGFloat
    var minimum: CGFloat { Self.chrome + Self.editorMin + min(116, answer) }
    var ideal: CGFloat { Self.chrome + min(editor, answer > 0 ? 225 : 275) + min(answer, 330) }
    func editorHeight(in height: CGFloat) -> CGFloat {
        let usable = height - Self.chrome
        guard answer > 0 else { return max(Self.editorMin, usable) }
        // A short result always fits. For long text, give both views a scrollable share.
        let budget = max(usable - answer, usable * 0.46)
        let proposed = min(editor, usable - min(answer, 116), floor(budget))
        let aligned = proposed < editor ? floor(proposed / 25) * 25 : proposed
        return max(Self.editorMin, aligned)
    }
}

extension Desk {
    func fitContent(_ size: ComposerSize) {
        guard let w = main, !w.inLiveResize, !w.styleMask.contains(.fullScreen) else { return }
        let title = w.frame.height - w.contentLayoutRect.height
        let area = (w.screen ?? NSScreen.main)?.visibleFrame ?? w.frame
        let minHeight = ceil(size.minimum + title)
        let height = max(minHeight, min(ceil(size.ideal + title), floor(area.height * 0.85)))
        let minSize = NSSize(width: 440, height: minHeight)
        var f = w.frame
        let top = f.maxY
        f.size.height = height
        f.origin.y = max(area.minY, min(top, area.maxY) - height)
        if w.minSize.height > minHeight { w.minSize = minSize }
        if w.frame != f { w.setFrame(f, display: w.isVisible) }
        if w.minSize != minSize { w.minSize = minSize }
    }
}
