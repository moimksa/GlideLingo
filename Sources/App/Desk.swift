import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

final class BaseWindow: NSWindow {
    // Leave Return to the input method while the user is composing a character.
    func handleEditorReturn(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter,
            attachedSheet == nil, NSApp.modalWindow == nil, !Desk.shared.showSettings,
            let editor = firstResponder as? NSTextView, editor.isEditable, !editor.isFieldEditor,
            !editor.hasMarkedText()
        else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags == .shift {
            editor.insertText("\n", replacementRange: editor.selectedRange())
            return true
        }
        guard flags.isEmpty else { return false }
        if !event.isARepeat && !Desk.shared.busy { Desk.shared.translate() }
        return true
    }
    // Some input methods deliver keystrokes to the editor instead of the global handler.
    override func sendEvent(_ event: NSEvent) {
        if handleEditorReturn(event) { return }
        if attachedSheet == nil, let shortcut = Desk.shared.localShortcut(event) {
            if !event.isARepeat { Desk.shared.performShortcut(shortcut) }
            return
        }
        super.sendEvent(event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let d = Desk.shared
        if !d.showSettings && attachedSheet == nil
            && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
        {
            if event.keyCode == 36 || event.keyCode == 76 {
                if let editor = firstResponder as? NSTextView, editor.hasMarkedText() { return false }
                if !event.isARepeat { if d.busy { d.resetOutput() } else { d.translate() } }
                return true
            }
            if event.keyCode == 9 && d.clipboardIsImage {
                if !event.isARepeat { d.pasteImage() }
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@main
enum Entry {
    @MainActor static func main() {
        if OCRWorker.runIfRequested() { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = Desk.shared
        app.run()
    }
}

@MainActor
final class Desk: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate {
    static let shared = Desk()
    var main: NSWindow!
    private weak var glassBackground: NSView?
    private weak var pinButton: NSToolbarItem?
    private(set) var pinned = UserDefaults.standard.bool(forKey: "keepInputOnTop")
    private var outsideClickMonitor: Any?
    @Published var appearance = Appearance.load() {
        didSet {
            refreshGlass()
            shot?.redraw()
        }
    }
    private var statusItem: NSStatusItem!
    private let hotKeys = HotKeyRegistry()
    private var shortcutItems: [TranslationShortcut: NSMenuItem] = [:]
    weak var shortcutRecorder: ShortcutRecorder?
    @Published private(set) var bindings = ShortcutBindings.standard
    @Published private(set) var unavailable = Set<TranslationShortcut>()
    private var keyHandler: EventHandlerRef?
    #if CHECKS
        private(set) var capturesRequested = 0
        private(set) var lastCaptureWasTextOnly = false
    #endif
    var shot: Shot?
    private let selector = CropSelector()
    private var captureTask: Task<Void, Never>?
    private var inputTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var draftChanged = false
    private var restoringDraft = false
    @Published var showSettings = false
    let local = AppleTranslator()
    @Published var preferences = Preferences()
    var requestedProvider: Provider?
    func client(
        for bridge: AppleTranslator, with config: Preferences? = nil, screenshot: Bool = false
    ) -> TranslationClient {
        #if CHECKS
            TranslationClient(config ?? preferences, local: bridge, session: TransportFixture.session)
        #else
            TranslationClient(config ?? preferences, local: bridge, screenshot: screenshot)
        #endif
    }
    func apply(_ config: Preferences) throws {
        let disk = LocalPreferences.standard
        if !config.rememberDraft {
            try disk.remember(nil)
            draftChanged = false
            saveTask?.cancel()
        }
        try disk.save(config)
        let change =
            preferences.provider != config.provider || preferences.selected != config.selected
            || preferences.tone != config.tone || preferences.glossary != config.glossary
        preferences = config
        if change && busy { resetOutput() }
        if config.rememberDraft { saveDraft(immediately: true) }
    }
    func choose(_ provider: Provider) {
        guard provider != preferences.provider else { return }
        var chosen = preferences
        chosen.provider = provider
        if !chosen.ready {
            settings(provider: provider)
            return
        }
        do { try apply(chosen) } catch { note(error.localizedDescription) }
    }
    @Published var input = "" {
        didSet {
            guard oldValue != input, !restoringDraft else { return }
            resetOutput()
            saveDraft(immediately: input.isEmpty)
        }
    }
    @Published var output = "" {
        didSet {
            guard oldValue != output, !restoringDraft else { return }
            saveDraft(immediately: !output.isEmpty)
        }
    }
    @Published var error = ""
    @Published var busy = false
    @Published var hint = ""
    @Published var focusToken = 0
    @Published var answerID = 0
    @Published var target = Target(rawValue: UserDefaults.standard.string(forKey: "target") ?? "") ?? .auto {
        didSet {
            guard oldValue != target else { return }
            UserDefaults.standard.set(target.rawValue, forKey: "target")
            resetOutput()
            if !input.isEmpty { saveDraft(immediately: true) }
        }
    }
    private var returnFromCapture = false
    private var hintTask: Task<Void, Never>?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = nil
        #if !CHECKS
            do { preferences = try LocalPreferences.standard.load() } catch {
                note(error.localizedDescription)
            }
            restoreDraft()
        #endif
        buildMenu()
        let view = MainView(d: self)
        let window = BaseWindow(
            contentRect: CGRect(x: 0, y: 0, width: 620, height: 202),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titleVisibility = .visible
        window.toolbarStyle = .unified
        let toolbar = NSToolbar(identifier: "GlideLingoMain")
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.titlebarSeparatorStyle = .none
        toolbar.delegate = self
        window.toolbar = toolbar
        window.titlebarAppearsTransparent = true
        window.title = "GlideLingo"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let surface = NSView()
        let backdrop: NSView
        if #available(macOS 26.0, *) {
            let lens = NSGlassEffectView()
            lens.style = .regular
            lens.cornerRadius = 18
            backdrop = lens
        } else {
            let frost = NSVisualEffectView()
            frost.material = .sidebar
            frost.blendingMode = .behindWindow
            frost.state = .active
            backdrop = frost
        }
        surface.frame = NSRect(origin: .zero, size: window.frame.size)
        glassBackground = backdrop
        refreshGlass()
        backdrop.frame = surface.bounds
        backdrop.autoresizingMask = [.width, .height]
        surface.addSubview(backdrop)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(host)
        window.contentView = surface
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: surface.topAnchor),
            host.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
            host.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
        ])
        main = window
        syncPin()
        window.delegate = self
        window.setFrame(NSRect(x: 0, y: 0, width: 620, height: 202), display: false)
        #if !CHECKS
            let restored = window.setFrameUsingName("GlideLingoInlineComposer")
            window.setFrameAutosaveName("GlideLingoInlineComposer")
            if !restored { window.center() }
        #endif
        fitContent(ComposerSize(editor: 50, answer: output.isEmpty ? 0 : 96))
        #if CHECKS
            runChecks(self)
        #else
            restoreShortcuts()
            Recognition.preheat()
            show()
        #endif
    }
    func restoreDraft() {
        guard preferences.rememberDraft else { return }
        restoringDraft = true
        defer { restoringDraft = false }
        do {
            guard let draft = try LocalPreferences.standard.lastTranslation() else { return }
            target = Target(rawValue: draft.language) ?? .auto
            input = draft.input
            output = draft.output
            answerID += 1
        } catch { note(error.localizedDescription) }
    }
    private func saveDraft(immediately: Bool = false) {
        guard preferences.rememberDraft, !restoringDraft else { return }
        draftChanged = true
        saveTask?.cancel()
        if immediately {
            flushDraft()
            return
        }
        saveTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 320_000_000) } catch { return }
            self?.flushDraft()
        }
    }
    private func flushDraft() {
        saveTask?.cancel()
        saveTask = nil
        guard draftChanged else { return }
        let latest =
            input.isEmpty ? nil : LastTranslation(input: input, output: output, language: target.rawValue)
        do {
            try LocalPreferences.standard.remember(latest)
            draftChanged = false
        } catch { note(error.localizedDescription) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        flushDraft()
        removeOutsideMonitor()
        shortcutRecorder?.stop()
        hotKeys.stop()
        if let handler = keyHandler {
            RemoveEventHandler(handler)
            keyHandler = nil
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === main {
            hideMain()
            return false
        }
        return true
    }
    func refreshGlass() {
        glassBackground?.alphaValue =
            NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : appearance.backdropAlpha
    }
    func hideMain() {
        flushDraft()
        main.orderOut(nil)
        updateOutsideMonitor()
    }
    @objc func togglePin() {
        guard !showSettings, main.attachedSheet == nil else { return }
        pinned.toggle()
        UserDefaults.standard.set(pinned, forKey: "keepInputOnTop")
        syncPin()
        updateOutsideMonitor()
    }
    private func syncPin() {
        main.level = pinned ? .floating : .normal
        main.collectionBehavior =
            pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.moveToActiveSpace, .fullScreenAuxiliary]
        if let pinButton { stylePin(pinButton) }
    }
    func restorePinnedEditor() {
        guard pinned, !main.isVisible, !main.isMiniaturized else { return }
        main.orderFront(nil)
        updateOutsideMonitor()
    }
    func windowDidMiniaturize(_ notification: Notification) { updateOutsideMonitor() }
    func windowDidDeminiaturize(_ notification: Notification) { updateOutsideMonitor() }
    private func removeOutsideMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }
    func updateOutsideMonitor() {
        #if !CHECKS
            let visible =
                (!pinned && main.isVisible && !main.isMiniaturized) || shot?.panel?.isVisible == true
            guard visible else {
                removeOutsideMonitor()
                return
            }
            guard outsideClickMonitor == nil else { return }
            // Other apps receive their clicks normally. No keyboard or mouse motion tracking.
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) {
                [weak self] _ in
                self?.outsideClick(at: NSEvent.mouseLocation)
            }
        #endif
    }
    func outsideClick(at point: NSPoint) {
        guard !showSettings, main.attachedSheet == nil, NSApp.modalWindow == nil,
            !selector.isSelecting, shot?.contains(point) != true
        else { return }
        let editorVisible = main.isVisible && !main.isMiniaturized
        if editorVisible && main.frame.contains(point) { return }
        if shot?.panel?.isVisible == true { shot?.dismissOutside() }
        if editorVisible && !pinned { hideMain() }
    }
    func windowDidResignKey(_ notification: Notification) {
        flushDraft()
        if !pinned && main?.level == .floating { main.level = .normal }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func show() {
        #if CHECKS
            main.ignoresMouseEvents = true
            main.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 3)
            main.orderFront(nil)
        #else
            if main.isMiniaturized { main.deminiaturize(nil) }
            main.level = pinned || shot?.panel?.isVisible == true ? .floating : .normal
            NSApp.activate(ignoringOtherApps: true)
            main.makeKeyAndOrderFront(nil)
            focusToken += 1
        #endif
        updateOutsideMonitor()
    }
    func note(_ msg: String) {
        hintTask?.cancel()
        hint = msg
        hintTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self.hint = "" }
        }
    }
    func resetOutput() {
        inputTask?.cancel()
        inputTask = nil
        output = ""
        error = ""
        busy = false
    }
    func translate() {
        let value = input.cleaned
        guard !value.isEmpty else { return }
        resetOutput()
        guard value.count <= 8000 else {
            error = "单次最多翻译 8,000 字，请分段输入。"
            return
        }
        guard preferences.ready else {
            settings()
            return
        }
        let api = client(for: local)
        busy = true
        let target = self.target
        inputTask = Task {
            do {
                let result = try await api.translate(value, to: target)
                try Task.checkCancellation()
                self.output = result
                self.answerID += 1
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if !Task.isCancelled { self.busy = false }
        }
    }
    func settings(provider: Provider? = nil) {
        requestedProvider = provider
        show()
        showSettings = true
    }
    func closeSettings(saved: Bool) {
        shortcutRecorder?.stop()
        requestedProvider = nil
        if saved { appearance.save() } else { appearance = .load() }
        showSettings = false
    }
    @objc func openSettings() { settings() }
    @objc func newTranslation() {
        guard !showSettings else { return }
        hint = ""
        resetOutput()
        let empty = input.isEmpty
        input = ""
        if empty { saveDraft(immediately: true) }
        show()
    }
    func useTranslation() {
        let current = output
        guard !current.isEmpty else { return }
        resetOutput()
        input = current
        target = .auto
        focusToken += 1
    }
    func pasteText() {
        if let value = NSPasteboard.general.string(forType: .string), !value.isEmpty {
            resetOutput()
            input = value
            focusToken += 1
        } else {
            note("剪贴板里没有文字。")
        }
    }
    @objc func showInput() {
        if !showSettings, main.attachedSheet == nil, NSApp.modalWindow == nil {
            captureTask?.cancel()
            returnFromCapture = false
            selector.finish(nil)
        }
        show()
    }
    @objc func hideKey() {
        if let selected = NSApp.keyWindow as? FloatingPanel {
            selected.escape?()
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }
    @objc func capture() { beginCapture(ocrOnly: false) }
    @objc func extractText() { beginCapture(ocrOnly: true) }
    func beginCapture(ocrOnly: Bool) {
        #if CHECKS
            capturesRequested += 1
            lastCaptureWasTextOnly = ocrOnly
        #else
            guard !showSettings, main.attachedSheet == nil, NSApp.modalWindow == nil else {
                show()
                return
            }
            captureTask?.cancel()
            selector.finish(nil)
            let pinnedReturn = pinned && shot?.restore == true
            shot?.close(restore: false)
            returnFromCapture = pinnedReturn || (main.isVisible && !main.isMiniaturized)
            hideMain()
            if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
                permission()
                return
            }
            selector.begin(
                outline: appearance.outline, ocrOnly: ocrOnly,
                blank: { [weak self] in
                    guard let self else { return }
                    if self.returnFromCapture { self.restorePinnedEditor() }
                    self.returnFromCapture = false
                }
            ) { [weak self] rect in
                guard let self else { return }
                guard let rect else {
                    if self.returnFromCapture { self.show() }
                    return
                }
                let textOnly = self.selector.textOnly
                self.captureTask = Task {
                    do {
                        let started = ProcessInfo.processInfo.systemUptime
                        let img = try await Capture.image(rect: rect)
                        try Task.checkCancellation()
                        self.openImage(
                            img, at: rect, restore: self.returnFromCapture, extractOnly: textOnly,
                            captureDuration: ProcessInfo.processInfo.systemUptime - started)
                    } catch {
                        if !Task.isCancelled {
                            if !CGPreflightScreenCaptureAccess() {
                                self.permission()
                            } else {
                                self.show()
                                self.note((error as? Issue)?.message ?? "截屏失败，请重新框选或粘贴图片。")
                            }
                        }
                    }
                }
            }
        #endif
    }
    func permission() {
        show()
        let alert = NSAlert()
        alert.messageText = "需要允许 GlideLingo 截取屏幕"
        alert.informativeText = "在「录屏与系统录音」中开启 GlideLingo，按提示退出并重新打开。若仍无法截图，可在访达中定位当前版本。也可以直接用 ⌘V 粘贴图片。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "在访达中显示")
        alert.addButton(withTitle: "稍后").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: openScreenPrivacy()
        case .alertSecondButtonReturn:
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        default: break
        }
    }
    func openScreenPrivacy() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
    func openImage(
        _ image: CGImage, at rect: CGRect? = nil, restore: Bool = true, extractOnly: Bool = false,
        captureDuration: TimeInterval? = nil
    ) {
        guard image.width * image.height <= 32_000_000 else {
            show()
            note("图片太大，建议分区截图。")
            return
        }
        shot?.close(restore: false)
        let result = Shot(image: image, at: rect, restore: restore)
        result.timings.capture = captureDuration
        shot = result
        hideMain()
        result.launch(extractOnly: extractOnly)
    }
    @objc func importPhoto() {
        guard !showSettings, main.attachedSheet == nil else { return }
        show()
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.image]
        picker.allowsMultipleSelection = false
        picker.message = "选择图片进行原位翻译"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        openFile(url)
    }
    func openFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 5400,
                ] as CFDictionary)
        else {
            note("图片无法打开。")
            return
        }
        openImage(image)
    }
    private var clipboardPhoto: URL? {
        guard let file = NSPasteboard.general.string(forType: .fileURL), let url = URL(string: file),
            url.isFileURL,
            UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        else { return nil }
        return url
    }
    var clipboardIsImage: Bool {
        if clipboardPhoto != nil { return true }
        let board = NSPasteboard.general
        return board.availableType(from: [.png, .tiff]) != nil && board.availableType(from: [.string]) == nil
    }
    func pasteImage() {
        if let url = clipboardPhoto {
            openFile(url)
            return
        }
        guard
            let image = NSImage(pasteboard: .general)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            note("剪贴板里没有图片。")
            return
        }
        openImage(image)
    }
    func dropPhoto(_ providers: [NSItemProvider]) -> Bool {
        guard
            let provider = providers.first(where: {
                $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                    || $0.canLoadObject(ofClass: NSImage.self)
            })
        else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) {
                [weak self] item, _ in
                let url =
                    (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                DispatchQueue.main.async {
                    if let url, url.isFileURL { self?.openFile(url) } else { self?.note("无法打开这张图片。") }
                }
            }
        } else {
            provider.loadObject(ofClass: NSImage.self) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if let img = (item as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        self?.openImage(img)
                    } else {
                        self?.note("无法读取这张图片。")
                    }
                }
            }
        }
        return true
    }
    private func buildMenu() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = MenuIcon.make()
        status.button?.toolTip = "GlideLingo"
        let menu = NSMenu()
        func entry(_ name: String, _ selector: Selector, _ key: String = "") {
            let item = NSMenuItem(title: name, action: selector, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        for shortcut in TranslationShortcut.allCases {
            let selector: Selector
            switch shortcut {
            case .input: selector = #selector(showInput)
            case .capture: selector = #selector(capture)
            case .extract: selector = #selector(extractText)
            }
            entry(menuLabel(shortcut), selector)
            shortcutItems[shortcut] = menu.items.last
        }
        entry("导入图片…", #selector(importPhoto))
        menu.addItem(.separator())
        entry("设置…", #selector(openSettings), ",")
        menu.addItem(
            withTitle: "退出 GlideLingo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        statusItem = status
        let menuBar = NSMenu()
        let app = NSMenuItem()
        menuBar.addItem(app)
        let actions = NSMenu()
        actions.addItem(withTitle: "新翻译", action: #selector(newTranslation), keyEquivalent: "n").target = self
        let keepOnTop = actions.addItem(withTitle: "切换窗口置顶", action: #selector(togglePin), keyEquivalent: "p")
        keepOnTop.keyEquivalentModifierMask = [.command, .shift]
        keepOnTop.target = self
        actions.addItem(withTitle: "导入图片…", action: #selector(importPhoto), keyEquivalent: "o").target = self
        actions.addItem(withTitle: "设置", action: #selector(openSettings), keyEquivalent: ",").target = self
        actions.addItem(withTitle: "关闭", action: #selector(hideKey), keyEquivalent: "w").target = self
        actions.addItem(
            withTitle: "退出 GlideLingo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.submenu = actions
        let editRoot = NSMenuItem()
        menuBar.addItem(editRoot)
        let edit = NSMenu(title: "编辑")
        for (name, sel, key) in [
            ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
            ("全选", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(sel), keyEquivalent: key)
        }
        editRoot.submenu = edit
        NSApp.mainMenu = menuBar
    }
    func menuLabel(_ action: TranslationShortcut) -> String {
        guard let key = bindings[action] else { return action.title }
        return action.title + "     " + key.label + (unavailable.contains(action) ? "（不可用）" : "")
    }
    private func updateShortcutItems() {
        for (action, item) in shortcutItems { item.title = menuLabel(action) }
    }
    func localShortcut(_ event: NSEvent) -> TranslationShortcut? {
        guard event.type == .keyDown, !showSettings, let action = bindings.action(for: HotKey(event)),
            !unavailable.contains(action)
        else { return nil }
        return action
    }
    func performShortcut(_ shortcut: TranslationShortcut) {
        switch shortcut {
        case .input: showInput()
        case .capture: if !selector.isSelecting { capture() }
        case .extract: if !selector.isSelecting { extractText() }
        }
    }
    private func handleHotKey(_ id: UInt32) {
        guard let key = hotKeys.key(for: id), let action = bindings.action(for: key) else { return }
        // An already registered combination arrives through Carbon instead of keyDown.
        if let recorder = shortcutRecorder, recorder.isListening {
            recorder.receive(key)
        } else {
            performShortcut(action)
        }
    }
    func installKeyHandler() -> OSStatus {
        if keyHandler != nil { return noErr }
        var type = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var id = EventHotKeyID()
                guard let event,
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == HotKeyRegistry.signature
                else { return OSStatus(eventNotHandledErr) }
                let token = id.id
                DispatchQueue.main.async { Desk.shared.handleHotKey(token) }
                return noErr
            }, 1, &type, nil, &keyHandler)
    }
    func restoreShortcuts(from store: UserDefaults = .standard) {
        hotKeys.stop()
        bindings = .load(from: store)
        registerKeys()
    }
    private func registerKeys() {
        unavailable =
            installKeyHandler() == noErr
            ? hotKeys.start(bindings)
            : Set(TranslationShortcut.allCases.filter { bindings[$0] != nil })
        updateShortcutItems()
        if !unavailable.isEmpty {
            let keys = TranslationShortcut.allCases.filter { unavailable.contains($0) }
                .compactMap { bindings[$0]?.label }.joined(separator: "、")
            note(keys + " 无法启用，可在「设置 → 快捷键」中更改。")
        }
    }

    func saveSettings(
        _ config: Preferences, shortcuts: ShortcutBindings,
        store: UserDefaults = .standard
    ) throws {
        let savePreferences = { if config != self.preferences { try self.apply(config) } }
        guard shortcuts != bindings else {
            try savePreferences()
            if !unavailable.isEmpty { registerKeys() }
            return
        }
        guard installKeyHandler() == noErr else { throw Issue("无法启用全局快捷键，请重新打开 GlideLingo。") }
        try hotKeys.replace(with: shortcuts) {
            try savePreferences()
            try shortcuts.save(to: store)
        }
        bindings = shortcuts
        unavailable = []
        updateShortcutItems()
    }
}

@MainActor func copyText(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
}

extension Desk: NSToolbarDelegate {
    private static let pinItem = NSToolbarItem.Identifier("GlideLingo.pin")
    private func stylePin(_ item: NSToolbarItem) {
        item.label = pinned ? "取消置顶" : "窗口置顶"
        item.toolTip = item.label + "  ⇧⌘P"
        let symbol = NSImage(
            systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: item.label)
        item.image = pinned ? symbol?.withSymbolConfiguration(.init(paletteColors: [.systemBlue])) : symbol
    }
    private static let newItem = NSToolbarItem.Identifier("GlideLingo.new")
    private static let settingsItem = NSToolbarItem.Identifier("GlideLingo.settings")
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.pinItem, Self.newItem, Self.settingsItem]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        if id == Self.pinItem {
            pinButton = item
            item.target = self
            item.action = #selector(togglePin)
            stylePin(item)
            return item
        }
        let new = id == Self.newItem
        item.label = new ? "新翻译" : "设置"
        item.toolTip = new ? "新翻译  ⌘N" : "设置  ⌘,"
        item.image = NSImage(
            systemSymbolName: new ? "square.and.pencil" : "gearshape", accessibilityDescription: item.label)
        item.target = self
        item.action = new ? #selector(newTranslation) : #selector(openSettings)
        return item
    }
}
