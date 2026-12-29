import Foundation

/// Service identities are deliberately fixed. A key belongs to one service
/// (and, for a custom service, one exact destination).
enum Provider: String, CaseIterable, Codable, Identifiable {
    case apple, deepseek, openai, gemini, qwen, ollama, custom
    var id: Self { self }
    var title: String {
        switch self {
        case .apple: return "Apple 翻译"
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI"
        case .gemini: return "Gemini"
        case .qwen: return "通义千问"
        case .ollama: return "Ollama"
        case .custom: return "自定义"
        }
    }
    var base: String {
        switch self {
        case .apple: return ""
        case .deepseek: return "https://api.deepseek.com"
        case .openai: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .custom: return ""
        }
    }
    var defaultModel: String {
        switch self {
        case .apple: return ""
        case .deepseek: return "deepseek-flash"
        case .openai: return "gpt-4.1-mini"
        case .gemini: return "gemini-3.5-flash-lite"
        case .qwen: return "qwen3.7-flash"
        case .ollama: return "qwen2.5:7b"
        case .custom: return ""
        }
    }
    var allowsProxyChoice: Bool { self != .apple && self != .ollama }
    var requiresKey: Bool { ![.ollama, .apple, .custom].contains(self) }
    var registration: URL? {
        let url: String
        switch self {
        case .deepseek: url = "https://platform.deepseek.com/api_keys"
        case .openai: url = "https://platform.openai.com/api-keys"
        case .gemini: url = "https://aistudio.google.com/apikey"
        case .qwen: url = "https://bailian.console.aliyun.com/"
        default: return nil
        }
        return URL(string: url)
    }
}

enum Tone: String, CaseIterable, Codable {
    case natural = "自然"
    case academic = "学术"
    case casual = "口语"
    var guidance: String {
        switch self {
        case .natural: return "准确流畅，符合目标语言的表达习惯。"
        case .academic: return "使用严谨的学术表达，统一专业术语，原样保留数学公式、编号、引用、单位、变量和文献标记。"
        case .casual: return "使用简洁、自然的日常口语，保留原文的情绪和语气。"
        }
    }
}

// Model and connection belong to a role. The credential and endpoint always
// belong to the service, even if two roles use different models.
struct BackupOptions: Codable, Equatable {
    var model = ""
    var directConnection = false
}

struct ServiceProfile: Codable, Equatable {
    var model = ""
    var key = ""
    var endpoint = ""
    // Optional fields keep profiles written by older versions decodable.
    var directConnection: Bool?
    var wholeScreenshot: Bool?
    var backupProvider: Provider?
    var backupOptions: [String: BackupOptions]?
    var switchDelay: Int?
    // Compatibility with the original DeepSeek → Qwen setting.
    var useQwenBackup: Bool?
    var qwenSwitchSeconds: Int?
    mutating func changeEndpoint(_ value: String) {
        if endpoint.cleaned != value.cleaned { key = "" }
        endpoint = value
    }
}

struct Preferences: Codable, Equatable {
    var provider: Provider = .apple
    var profiles: [String: ServiceProfile] = [:]
    var tone: Tone = .natural
    var glossary = ""
    var rememberDraft = true
    var saveKeys = true

    subscript(_ id: Provider) -> ServiceProfile {
        get { profiles[id.rawValue] ?? ServiceProfile() }
        set { profiles[id.rawValue] = newValue }
    }
    var selected: ServiceProfile {
        get { self[provider] }
        set { self[provider] = newValue }
    }
    var directConnection: Bool {
        provider == .ollama || (provider.allowsProxyChoice && selected.directConnection == true)
    }
    var wholeDeepSeek: Bool { provider == .deepseek && selected.wholeScreenshot == true }
    var backupProvider: Provider? {
        get {
            guard provider != .apple else { return nil }
            if let id = selected.backupProvider { return id }
            return provider == .deepseek && selected.useQwenBackup == true ? .qwen : nil
        }
        set {
            // Take a snapshot when first selected. Later changes to the main
            // model of that service won't change an existing backup.
            if let id = newValue, id != .apple, selected.backupOptions?[id.rawValue] == nil {
                let initial = self[backupFor: id]
                self[backupFor: id] = initial
            }
            selected.useQwenBackup = nil
            selected.backupProvider = newValue
        }
    }
    subscript(backupFor id: Provider) -> BackupOptions {
        get {
            if let options = selected.backupOptions?[id.rawValue] { return options }
            if provider == .deepseek && id == .qwen && selected.useQwenBackup == true {
                return BackupOptions()
            }
            return BackupOptions(model: self[id].model, directConnection: self[id].directConnection == true)
        }
        set {
            var options = selected.backupOptions ?? [:]
            options[id.rawValue] = newValue
            selected.backupOptions = options
        }
    }

    static let defaultSwitchSeconds = 3
    static let switchSecondsRange = 1...60
    var switchSeconds: Int {
        get {
            guard let value = selected.switchDelay ?? selected.qwenSwitchSeconds,
                Self.switchSecondsRange.contains(value)
            else { return Self.defaultSwitchSeconds }
            return value
        }
        set {
            selected.switchDelay =
                min(Self.switchSecondsRange.upperBound, max(Self.switchSecondsRange.lowerBound, newValue))
            selected.qwenSwitchSeconds = nil
        }
    }

    // An unavailable backup must never shorten the primary request.
    var backupDelay: TimeInterval? {
        guard backupProvider != nil, (try? backupConfiguration()) != nil else { return nil }
        return TimeInterval(switchSeconds)
    }

    func backupConfiguration() throws -> Preferences {
        guard let id = backupProvider else { throw Issue("请先选择截图备用服务。") }
        if id == .apple { return Preferences(provider: .apple, saveKeys: false) }
        let options = self[backupFor: id]
        var backup = Preferences(provider: id, tone: tone, glossary: glossary, saveKeys: false)
        backup.selected = ServiceProfile(
            model: options.model.cleaned, key: self[id].key.cleaned,
            endpoint: self[id].endpoint.cleaned, directConnection: options.directConnection)
        if id != provider, !backup.selected.key.isEmpty, backup.selected.key == selected.key.cleaned {
            throw Issue("请为不同的翻译服务分别填写密钥。")
        }
        try backup.validate()
        if backup.model == model, backup.directConnection == directConnection,
            try backup.destination() == destination()
        {
            throw Issue("备用和主服务相同，请换一个模型或连接方式。")
        }
        return backup
    }

    // A change of destination invalidates previous consent to send text there.
    mutating func clearBackups(using id: Provider) {
        for p in Provider.allCases where self[p].backupProvider == id {
            self[p].backupProvider = nil
        }
        if id == .qwen && self[.deepseek].useQwenBackup == true { self[.deepseek].useQwenBackup = nil }
    }

    mutating func changeCustomEndpoint(_ value: String) {
        if self[.custom].endpoint.cleaned != value.cleaned {
            let editingBackup = backupProvider == .custom
            clearBackups(using: .custom)
            if editingBackup { backupProvider = .custom }
        }
        self[.custom].changeEndpoint(value)
    }

    var ready: Bool { (try? validate()) != nil }
    var model: String { selected.model.cleaned.isEmpty ? provider.defaultModel : selected.model.cleaned }
    var diskCopy: Preferences {
        guard !saveKeys else { return self }
        var copy = self
        for p in Provider.allCases where copy.profiles[p.rawValue] != nil {
            if !copy[p].key.isEmpty { copy.clearBackups(using: p) }
            copy[p].key = ""
        }
        return copy
    }
    func validate() throws {
        if provider == .apple { return }
        _ = try destination()
        guard !model.isEmpty, model.count < 200, !model.contains("\n") else { throw Issue("请填写模型 ID。") }
        guard !provider.requiresKey || !selected.key.isEmpty else {
            throw Issue("请填写 \(provider.title) 的 API Key。")
        }
        guard selected.key.utf8.allSatisfy({ $0 > 32 && $0 < 127 }) else { throw Issue("密钥中不能包含空格或换行。") }
    }
    func destination() throws -> URL {
        let raw = provider == .custom ? selected.endpoint.cleaned : provider.base
        guard !raw.isEmpty, !raw.contains("\\"), !raw.contains("%"),
            let url = URLComponents(string: raw), let host = url.host?.lowercased(), !host.isEmpty,
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            !url.path.split(separator: "/").contains(".."), let base = url.url,
            let scheme = url.scheme?.lowercased(), !(raw.contains(where: \.isWhitespace)),
            scheme == "https"
                || (scheme == "http" && ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host))
        else { throw Issue("请填写 HTTPS 接口地址。仅本机地址允许 HTTP，地址中不能带密钥或参数。") }
        if base.path.hasSuffix("/chat/completions") { return base }
        return base.appendingPathComponent("chat/completions")
    }
    func prompt(for text: String) -> String {
        let matches = glossary.split(whereSeparator: \.isNewline).compactMap { row -> String? in
            let fields = row.split(separator: "=", maxSplits: 1).map { String($0).cleaned }
            guard fields.count == 2, fields.allSatisfy({ !$0.isEmpty && $0.count <= 100 }),
                text.localizedCaseInsensitiveContains(fields[0])
            else { return nil }
            return fields.joined(separator: " → ")
        }
        return tone.guidance
            + (matches.isEmpty ? "" : "\n匹配的术语（当译法与目标语相符时使用）：\n" + matches.prefix(40).joined(separator: "\n"))
    }
}
