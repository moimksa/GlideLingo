import SwiftUI

struct KeySheet: View {
    enum Tab: String, CaseIterable {
        case services = "翻译服务"
        case style = "偏好与术语"
        case looks = "外观"
        case keys = "快捷键"
    }
    @ObservedObject var d: Desk
    @StateObject private var shortcuts: ShortcutRecorder
    @State private var draft: Preferences
    @State private var tab: Tab = .services
    @State private var message = ""
    @State private var testing = false
    @State private var check: Task<Void, Never>?
    @State private var canCapture = CGPreflightScreenCaptureAccess()
    @State private var forget = false
    @State private var removing: Provider = .apple
    @State private var erase = false
    @State private var failure = false
    private var provider: Provider { draft.provider }
    init(d: Desk, starting tab: Tab = .services) {
        self.d = d
        _shortcuts = StateObject(wrappedValue: ShortcutRecorder(d.bindings))
        var options = d.preferences
        if let id = d.requestedProvider { options.provider = id }
        self._draft = State(initialValue: options)
        self._tab = State(initialValue: tab)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("GlideLingo").font(.system(size: 20, weight: .semibold, design: .rounded))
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
                case .keys: ShortcutSettings(d: d, editor: shortcuts)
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
                        .help("只向主服务发送 Hello，可能产生少量费用。")
                    if let id = draft.backupProvider, id != .apple {
                        Button("测试备用") { verify(backup: true) }.disabled(testing)
                            .help("只向备用服务发送 Hello，可能产生少量费用。")
                    }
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
        .padding(22).frame(width: 494).fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            canCapture = CGPreflightScreenCaptureAccess()
        }
        .onChange(of: draft) { _, _ in cancelCheck() }
        .onChange(of: tab) { _, _ in
            shortcuts.stop()
            cancelCheck()
        }
        .onChange(of: shortcuts.draft) { _, _ in cancelCheck() }
        .onDisappear {
            shortcuts.stop()
            check?.cancel()
        }
        .confirmationDialog(
            "移除 \(removing.title) 的密钥并停用使用它的备用翻译？保存后生效。", isPresented: $forget, titleVisibility: .visible
        ) {
            Button("移除", role: .destructive) {
                draft[removing].key = ""
                draft.clearBackups(using: removing)
                if removing == provider && provider.requiresKey { draft.provider = .apple }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("主服务").fontWeight(.medium).frame(width: 56, alignment: .leading)
                Picker("主服务", selection: $draft.provider) {
                    ForEach(Provider.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).labelsHidden()
                connectionPicker(provider, backup: false)
            }
            if provider == .apple {
                VStack(alignment: .leading, spacing: 12) {
                    Label("在这台 Mac 上翻译", systemImage: "laptopcomputer").fontWeight(.medium)
                    Text("首次翻译时，系统可能会请求下载语言包。文字与图片都留在设备上。")
                    Text("按住 ⌥ 松开鼠标，可只提取选区文字。")
                }.font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            } else {
                serviceFields(provider, backup: false)
                if provider == .deepseek {
                    Picker(
                        "截图译文",
                        selection: Binding(
                            get: { draft.wholeDeepSeek }, set: { draft[.deepseek].wholeScreenshot = $0 }
                        )
                    ) {
                        Text("逐段显示").tag(false)
                        Text("完整返回").tag(true)
                    }.pickerStyle(.segmented)
                        .help("经常在等待译文时中断，可以试试完整返回。")
                }
                Divider().padding(.vertical, 3)
                backupSettings
                Text(notice).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func connectionPicker(_ id: Provider, backup: Bool) -> some View {
        if id.allowsProxyChoice {
            let direct = Binding<Bool>(
                get: { backup ? draft[backupFor: id].directConnection : draft[id].directConnection == true },
                set: { value in
                    if backup {
                        draft[backupFor: id].directConnection = value
                    } else {
                        draft[id].directConnection = value
                    }
                })
            Picker(backup ? "备用连接" : "主服务连接", selection: direct) {
                Text("跟随系统代理").tag(false)
                Text("直连").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 186)
                .help("跟随系统会使用 macOS 的代理设置。直连会跳过系统代理，VPN 仍可能接管流量。")
        } else {
            Label("本机", systemImage: "laptopcomputer").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func serviceFields(_ id: Provider, backup: Bool) -> some View {
        let shared = backup && id == provider
        let role = backup ? "备用" : "主服务"
        let model = Binding<String>(
            get: { backup ? draft[backupFor: id].model : draft[id].model },
            set: { value in
                if backup { draft[backupFor: id].model = value } else { draft[id].model = value }
            })
        if id == .custom && !shared {
            field("地址", system: "link") {
                TextField(
                    "https://…/v1",
                    text: Binding(
                        get: { draft[.custom].endpoint }, set: { draft.changeCustomEndpoint($0) })
                )
                .accessibilityLabel(role + "地址")
                .help("填写兼容 OpenAI 的接口地址。修改地址会清除密钥，并停用其他主服务指向此地址的备用翻译。")
            }
        }
        field("模型", system: "cpu") {
            TextField(id == .custom ? "模型 ID" : id.defaultModel, text: model)
                .id(role + id.rawValue).accessibilityLabel(role + "模型")
                .help(id.defaultModel.isEmpty ? "填写服务商提供的模型名称" : "留空将使用 " + id.defaultModel)
            if !id.defaultModel.isEmpty && !model.wrappedValue.isEmpty {
                Button {
                    model.wrappedValue = ""
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("恢复默认模型 " + id.defaultModel).accessibilityLabel("恢复" + role + "默认模型")
            }
        }
        if id != .ollama && !shared {
            field("密钥", system: "key") {
                SecureField(
                    id == .qwen ? "百炼 API Key（北京）" : (id.requiresKey ? "API Key" : "API Key（可选）"),
                    text: Binding(get: { draft[id].key }, set: { draft[id].key = $0 })
                )
                .id(role + id.rawValue).accessibilityLabel(id.title + " API Key")
                if draft[id].key.isEmpty {
                    if let url = id.registration {
                        Link("获取密钥 ↗", destination: url).font(.system(size: 12)).fixedSize()
                    }
                } else {
                    Button {
                        removing = id
                        forget = true
                    } label: {
                        Image(systemName: "trash")
                    }.buttonStyle(.plain).foregroundStyle(.secondary).help("移除密钥")
                }
            }
        }
        if id == .ollama && !shared {
            Text("使用本机 127.0.0.1:11434，请填写已安装的模型名。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var backupSettings: some View {
        HStack(spacing: 10) {
            Text("截图备用").fontWeight(.medium).frame(width: 56, alignment: .leading)
            Picker("截图备用", selection: $draft.backupProvider) {
                Text("关闭").tag(Optional<Provider>.none)
                Divider()
                ForEach(Provider.allCases) { id in
                    Text(id.title).tag(Optional(id))
                }
            }.pickerStyle(.menu).labelsHidden()
            if let id = draft.backupProvider { connectionPicker(id, backup: true) }
        }
        if let id = draft.backupProvider {
            if id != .apple { serviceFields(id, backup: true) }
            switchTiming
            let response = provider == .deepseek && !draft.wholeDeepSeek ? "首段译文" : "整批译文"
            let destination =
                id == .custom
                ? String((URLComponents(string: draft[id].endpoint.cleaned)?.host ?? "自定义服务").prefix(64))
                : id.title
            let recipient =
                id == .apple ? "由 Apple 在本机翻译，首次使用可能需要下载语言包。" : "将该批文字和匹配术语交给 \(destination)。两次请求可能分别计费。"
            Text("等待 \(draft.switchSeconds) 秒仍未收到\(response)，或遇到断线、服务繁忙时，" + recipient)
                .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if id == provider {
                Text("同一服务共用接口和密钥。备用模型或连接方式须与主服务不同。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private var switchTiming: some View {
        let range = Preferences.switchSecondsRange
        let seconds = Binding<Double>(
            get: { Double(draft.switchSeconds) },
            set: { draft.switchSeconds = Int($0.rounded()) })
        return HStack(spacing: 10) {
            Text("切换时间")
            Slider(value: seconds, in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                .controlSize(.small)
                .accessibilityLabel("切换时间")
                .accessibilityValue("\(draft.switchSeconds) 秒")
            Stepper(value: $draft.switchSeconds, in: range) {
                Text("\(draft.switchSeconds) 秒").monospacedDigit().frame(width: 40, alignment: .trailing)
            }.fixedSize()
            Button {
                draft.switchSeconds = Preferences.defaultSwitchSeconds
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }.buttonStyle(.plain).foregroundStyle(.secondary)
                .help("恢复默认切换时间（\(Preferences.defaultSwitchSeconds) 秒）")
                .accessibilityLabel("恢复默认切换时间")
                .disabled(draft.switchSeconds == Preferences.defaultSwitchSeconds)
        }
    }

    private var notice: String {
        var message = ""
        if provider != .ollama {
            let host = String(((try? draft.destination().host) ?? "自定义服务").prefix(64))
            message = "原文与匹配术语发往 \(host)。"
            if provider == .deepseek { message += "上传图片前会再询问。" }
        }
        if provider != .ollama || draft.backupProvider?.allowsProxyChoice == true {
            message += draft.saveKeys ? "密钥以明文保存在本机。" : "密钥仅本次有效。"
        }
        return message
    }
    private func field<Content: View>(_ label: String, system: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        HStack(spacing: 10) {
            Text(label).frame(width: 56, alignment: .leading)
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
    private func verify(backup: Bool = false) {
        do {
            var config = try backup ? draft.backupConfiguration() : normalized()
            config.glossary = ""
            testing = true
            message = ""
            let client = d.client(
                for: d.local, with: config, screenshot: backup || config.provider == .deepseek)
            check = Task {
                do {
                    var result = config.provider.title + (backup ? " 备用测试成功" : " 连接成功")
                    if backup {
                        try await client.testBackup()
                    } else if config.provider == .deepseek {
                        result = try await client.testDeepSeekScreenshot()
                    } else {
                        _ = try await client.translate("Hello", to: .zh)
                    }
                    if !Task.isCancelled {
                        message = result
                        failure = false
                    }
                } catch {
                    if !Task.isCancelled {
                        message = config.provider.title + " 测试失败。" + error.localizedDescription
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
            let config = try draft == d.preferences ? draft : normalized()
            if config.backupProvider != nil { _ = try config.backupConfiguration() }
            try d.saveSettings(config, shortcuts: shortcuts.draft)
            d.closeSettings(saved: true)
        } catch {
            failure = true
            message = error.localizedDescription
        }
    }
}
