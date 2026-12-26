import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The monitor exists only while one row in the settings sheet is listening.
/// Registered combinations can also reach receive(_:) from the Carbon handler.
@MainActor final class ShortcutRecorder: ObservableObject {
    @Published private(set) var draft: ShortcutBindings
    @Published private(set) var recording: TranslationShortcut?
    @Published private(set) var modifiers = ""
    @Published private(set) var warning = ""
    private weak var window: NSWindow?
    private weak var desk: Desk?
    private var monitor: Any?

    init(_ bindings: ShortcutBindings) { draft = bindings }

    var isListening: Bool {
        recording != nil && NSApp.isActive && window?.isKeyWindow == true
    }

    func begin(_ action: TranslationShortcut, in desk: Desk, window: NSWindow?) {
        stop()
        guard let window else { return }
        self.window = window
        self.desk = desk
        desk.shortcutRecorder = self
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown,
        ]) {
            [weak self] event in
            guard let self else { return event }
            if !self.isListening || (event.window != nil && event.window !== self.window)
                || event.type == .leftMouseDown || event.type == .rightMouseDown
            {
                self.stop()
                return event
            }
            if event.type == .flagsChanged {
                self.modifiers = HotKey(event).symbols
                return event
            }
            if !event.isARepeat { self.receive(HotKey(event)) }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if desk?.shortcutRecorder === self { desk?.shortcutRecorder = nil }
        desk = nil
        window = nil
        recording = nil
        modifiers = ""
        warning = ""
    }

    func clear(_ action: TranslationShortcut) {
        stop()
        draft[action] = nil
    }

    func reset() {
        stop()
        draft = .standard
    }

    func receive(_ key: HotKey) {
        guard let action = recording else { return }
        if key.code == kVK_Escape {
            stop()
            return
        }
        if key.modifiers == 0 && (key.code == kVK_Delete || key.code == kVK_ForwardDelete) {
            clear(action)
            return
        }
        if let problem = key.problem {
            warning = problem
        } else if let other = draft.action(for: key), other != action {
            warning = "\(key.label) 已用于「\(other.title)」，请换一个组合。"
        } else if HotKey.systemKeys().contains(key.eventID) {
            warning = "\(key.label) 已被 macOS 使用，请换一个组合。"
        } else {
            draft[action] = key
            stop()
        }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var d: Desk
    @ObservedObject var editor: ShortcutRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("全局快捷键").fontWeight(.medium)
                Spacer()
                Button("恢复默认") { editor.reset() }
                    .buttonStyle(.link).disabled(editor.draft == .standard && editor.recording == nil)
            }
            VStack(spacing: 0) {
                row(.input, symbol: "text.cursor")
                Divider().padding(.leading, 32)
                row(.capture, symbol: "viewfinder")
                Divider().padding(.leading, 32)
                row(.extract, symbol: "text.viewfinder")
            }
            .padding(.horizontal, 13).padding(.vertical, 2)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.07)))
            Group {
                if !editor.warning.isEmpty {
                    Text(editor.warning).foregroundStyle(.red)
                } else if editor.recording != nil {
                    Text("按下组合键，Esc 取消录制，⌫ 清除快捷键。")
                } else if !d.unavailable.isEmpty && editor.draft == d.bindings {
                    Text("有快捷键无法启用。换一个组合，或点「保存」重试。").foregroundStyle(.orange)
                } else {
                    Text("点右侧的按键即可更改。截图时按住 ⌥ 松开鼠标也能取字。")
                }
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 2)
            HStack(alignment: .top, spacing: 38) {
                VStack(spacing: 7) {
                    hint("翻译", "↩")
                    hint("换行", "⇧↩")
                    hint("窗口置顶", "⇧⌘P")
                    hint("新翻译", "⌘N")
                }
                VStack(spacing: 7) {
                    hint("查看原图", "按住空格")
                    hint("复制文字", "⌘C")
                    hint("复制双语", "⇧⌘C")
                    hint("关闭浮窗", "Esc")
                }
            }.font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) {
            _ in
            editor.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if editor.recording != nil && !editor.isListening { editor.stop() }
        }
        .onDisappear { editor.stop() }
    }

    private func row(_ action: TranslationShortcut, symbol: String) -> some View {
        let active = editor.recording == action
        let key = editor.draft[action]
        let failed = d.unavailable.contains(action) && key == d.bindings[action]
        return HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            Text(action.title)
            if failed {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help("这个快捷键当前不可用")
            }
            Spacer()
            Button {
                editor.begin(action, in: d, window: NSApp.keyWindow)
            } label: {
                Text(
                    active
                        ? (editor.modifiers.isEmpty ? "请按快捷键" : editor.modifiers + " …")
                        : (key?.label ?? "录制快捷键")
                )
                .foregroundStyle(active ? Color.accentColor : key == nil ? .secondary : .primary)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(minWidth: 106, minHeight: 28).padding(.horizontal, 4)
                .background(
                    active ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: 9)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(
                        active ? Color.accentColor : .primary.opacity(0.08), lineWidth: active ? 1.5 : 1)
                )
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("录制" + action.title + "快捷键")
                .accessibilityValue(active ? "正在录制" : (key?.label ?? "未设置"))
                .help("点击后按下新的快捷键")
            Button {
                editor.clear(action)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    .frame(width: 20, height: 25).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(key == nil).opacity(key == nil ? 0 : 1)
                .accessibilityLabel("清除" + action.title + "快捷键").help("清除快捷键")
        }.frame(height: 45)
    }

    private func hint(_ action: String, _ symbol: String) -> some View {
        HStack {
            Text(action)
            Spacer()
            Text(symbol).monospaced()
        }
    }
}
