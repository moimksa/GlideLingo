import SwiftUI

struct KeySheet: View {
    enum Tab: String, CaseIterable {
        case services = "翻译服务"
        case style = "偏好与术语"
        case looks = "外观"
        case keys = "快捷键"
    }
    @ObservedObject var d: Desk
    @State private var draft: Preferences
    @State private var tab: Tab = .services
    @State private var message = ""
    @State private var testing = false
    @State private var check: Task<Void, Never>?
    @State private var canCapture = CGPreflightScreenCaptureAccess()
    @State private var forget = false
    @State private var erase = false
    @State private var failure = false
    private var provider: Provider { draft.provider }
    init(d: Desk, starting tab: Tab = .services) {
        self.d = d
        var options = d.preferences
        if let id = d.requestedProvider { options.provider = id }
        self._draft = State(initialValue: options)
        self._tab = State(initialValue: tab)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("GlideLingo").font(.system(size: 20, weight: .semibold, design: .rounded))
                Spacer()
                if tab == .services, let url = provider.registration {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text("获取密钥")
                            Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .medium))
                        }
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Picker("设置", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 14) {
                switch tab {
                case .services: services
                case .style: style
                case .looks:
                    CapturePreview(style: d.appearance.outline)
                    AppearanceControls(appearance: $d.appearance)
                    Divider()
                    HStack(spacing: 8) {
                        Image(systemName: "viewfinder")
                        Text(canCapture ? "已允许截图" : "尚未允许截图")
                        Spacer()
                        if !canCapture { Button("打开系统设置…") { d.openScreenPrivacy() }.buttonStyle(.link) }
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                case .keys: shortcuts
                }
            }.frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
            if !message.isEmpty {
                Text(message).foregroundStyle(failure ? Color.red : Color.secondary).font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 16) {
                if tab == .services && provider != .apple {
                    Button(testing ? "正在测试…" : "测试连接") { verify() }.disabled(testing)
                        .help("将 Hello 发给所选服务，可能产生少量费用。")
                }
                Spacer()
                Button("取消") { d.closeSettings(saved: false) }.keyboardShortcut(.cancelAction).buttonStyle(
                    .plain)
                Button {
                    save()
                } label: {
                    Text("保存").font(.system(size: 13, weight: .medium)).padding(.horizontal, 18).frame(
                        height: 31)
                }.buttonStyle(InkButton()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 470).fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            canCapture = CGPreflightScreenCaptureAccess()
        }
        .onChange(of: draft) { _, _ in cancelCheck() }
        .onChange(of: tab) { _, _ in cancelCheck() }
        .onDisappear { check?.cancel() }
        .confirmationDialog(
            "移除 \(provider.title) 的密钥？保存后生效。", isPresented: $forget, titleVisibility: .visible
        ) {
            Button("移除", role: .destructive) {
                draft.selected.key = ""
                if provider.requiresKey { draft.provider = .apple }
            }
        }
        .confirmationDialog(
            "关闭记忆会清除已保存的上一次翻译。当前窗口中的文字会保留到退出。", isPresented: $erase, titleVisibility: .visible
        ) {
            Button("关闭并保存", role: .destructive) { commit() }
            Button("取消", role: .cancel) { draft.rememberDraft = true }
        }
    }
    private var services: some View {
        Group {
            Picker("服务", selection: $draft.provider) {
                ForEach(Provider.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.menu)
            if provider == .apple {
                VStack(alignment: .leading, spacing: 12) {
                    Label("在这台 Mac 上翻译", systemImage: "laptopcomputer").fontWeight(.medium)
                    Text("首次翻译时，系统可能会请求下载语言包。文字与图片都留在设备上。")
                    Text("按住 ⌥ 松开鼠标，可只提取选区文字。")
                }.font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            } else {
                if provider == .custom {
                    field("地址", system: "link") {
                        TextField(
                            "https://…/v1",
                            text: Binding(
                                get: { draft.selected.endpoint }, set: { draft.selected.changeEndpoint($0) })
                        )
                        .help("OpenAI 兼容接口。修改地址后需重新输入密钥。")
                    }
                }
                field("模型", system: "cpu") {
                    TextField(
                        provider == .custom ? "模型 ID" : provider.defaultModel, text: $draft.selected.model)
                }
                if provider != .ollama {
                    field("密钥", system: "key") {
                        SecureField(
                            provider.requiresKey ? "API Key" : "API Key（可选）",
                            text: Binding(
                                get: { draft[provider].key }, set: { draft[provider].key = $0 })
                        )
                        .id(provider).accessibilityLabel(provider.title + " API Key")
                        if !draft.selected.key.isEmpty {
                            Button {
                                forget = true
                            } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain)
                                .foregroundStyle(.secondary).help("移除密钥")
                        }
                    }
                }
                Text(notice).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var notice: String {
        if provider == .ollama { return "连接本机 127.0.0.1:11434。请先启动 Ollama，并填写已安装的模型。" }
        let host = (try? draft.destination().host) ?? "自定义服务"
        let recipient = String(host.prefix(72))
        let terms = "原文、识别文字和匹配的术语将发送到 \(recipient)。"
        let image = provider == .deepseek ? "上传图片前会再询问。" : ""
        return terms + image + (draft.saveKeys ? "密钥以明文保存在本机。" : "密钥仅本次有效。")
    }
    private func field<Content: View>(_ label: String, system: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        HStack(spacing: 10) {
            Text(label).frame(width: 32, alignment: .leading)
            HStack(spacing: 8) {
                Image(systemName: system).foregroundStyle(.secondary)
                content()
            }.textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.08)))
        }
    }

    private var style: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("译文风格", selection: $draft.tone) {
                ForEach(Tone.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Text("术语表").fontWeight(.medium).padding(.top, 4)
            TextEditor(text: $draft.glossary).font(.system(size: 13)).scrollContentBackground(.hidden)
                .frame(height: 56).padding(8)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("自定义术语表")
            Text("每行一条，如 attention = 注意力。只用于大模型。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Divider()
            Toggle("记住上次翻译与草稿", isOn: $draft.rememberDraft)
            Toggle("在本机保存所有服务的密钥", isOn: $draft.saveKeys)
            Text(draft.saveKeys ? "密钥以明文存放。关闭后保存会清除磁盘中的密钥。" : "已输入的密钥仅保留到退出应用。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 9) {
            shortcut(TranslationShortcut.input.title, TranslationShortcut.input.keys)
            shortcut(TranslationShortcut.capture.title, TranslationShortcut.capture.keys)
            shortcut("截图只取字", "松开鼠标时按住 ⌥")
            shortcut("翻译 / 换行", "↩   /   ⇧↩")
            shortcut("窗口置顶", "⇧⌘P")
            shortcut("新翻译", "⌘N")
            shortcut("查看原图", "按住空格")
            shortcut("复制当前文字 / 双语", "⌘C   /   ⇧⌘C")
            shortcut("关闭浮窗", "Esc")
            if d.shortcutsFailed { Text("快捷键被占用，可从菜单栏启动。").foregroundStyle(.orange) }
        }
    }
    private func shortcut(_ action: String, _ symbol: String) -> some View {
        HStack {
            Text(action)
            Spacer()
            Text(symbol).monospaced().foregroundStyle(.secondary)
        }
    }

    private func cancelCheck() {
        check?.cancel()
        testing = false
        message = ""
    }
    private func normalized() throws -> Preferences {
        var cleaned = draft
        for p in Provider.allCases where cleaned.profiles[p.rawValue] != nil {
            cleaned[p].key = cleaned[p].key.cleaned
            cleaned[p].model = cleaned[p].model.cleaned
        }
        try cleaned.validate()
        guard cleaned.glossary.count <= 12000 else { throw Issue("术语表最多 12,000 字。") }
        return cleaned
    }
    private func verify() {
        do {
            var config = try normalized()
            config.glossary = ""
            testing = true
            message = ""
            let client = d.client(for: d.local, with: config)
            check = Task {
                do {
                    _ = try await client.translate("Hello", to: .zh)
                    if !Task.isCancelled {
                        message = "连接成功"
                        failure = false
                    }
                } catch {
                    if !Task.isCancelled {
                        message = error.localizedDescription
                        failure = true
                    }
                }
                if !Task.isCancelled { testing = false }
            }
        } catch {
            failure = true
            message = error.localizedDescription
        }
    }
    private func save() {
        if d.preferences.rememberDraft && !draft.rememberDraft { erase = true } else { commit() }
    }
    private func commit() {
        do {
            try d.apply(normalized())
            d.closeSettings(saved: true)
        } catch {
            failure = true
            message = error.localizedDescription
        }
    }
}
