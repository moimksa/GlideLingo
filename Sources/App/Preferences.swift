import AppKit
import Foundation

struct Issue: LocalizedError {
    let message: String
    let retryWithoutStreaming: Bool
    let transient: Bool
    init(_ message: String, retryWithoutStreaming: Bool = false, transient: Bool = false) {
        self.message = message
        self.retryWithoutStreaming = retryWithoutStreaming
        self.transient = transient
    }
    var errorDescription: String? { message }
}

extension String {
    var cleaned: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum Target: String, CaseIterable, Identifiable {
    case auto = "中英互译"
    case zh = "简体中文"
    case en = "英语"
    case traditional = "繁体中文"
    case ja = "日语"
    case ko = "韩语"
    case fr = "法语"
    case de = "德语"
    case es = "西班牙语"
    var id: String { rawValue }
    var instruction: String {
        self == .auto ? "以每段主要语言为准，中文译成自然的英文，其他语言都译成简体中文。" : "译成\(rawValue)，已经是该语言的内容保持原样。"
    }
}

struct LastTranslation: Codable, Equatable {
    let input: String
    let output: String
    let language: String
}

struct LocalPreferences {
    private struct Config: Codable { let apiKey: String }
    private let folder: URL
    private var file: URL { folder.appendingPathComponent("settings.json") }
    private var draftFile: URL { folder.appendingPathComponent("last-translation.json") }
    static var standard: LocalPreferences {
        #if CHECKS
            return LocalPreferences(folder: testFolder)
        #else
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            // Keep pre-release builds in their existing Application Support folder.
            let name = Bundle.main.bundleIdentifier == "app.yijing.mac" ? "译境" : "GlideLingo"
            return LocalPreferences(folder: base.appendingPathComponent(name, isDirectory: true))
        #endif
    }
    #if CHECKS
        static let testFolder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "glide-session-" + UUID().uuidString)
    #endif
    init(folder: URL) { self.folder = folder }

    func load() throws -> Preferences {
        guard FileManager.default.fileExists(atPath: file.path) else { return Preferences() }
        let data = try Data(contentsOf: file)
        if let saved = try? JSONDecoder().decode(Preferences.self, from: data) { return saved }
        if let legacy = try? JSONDecoder().decode(Config.self, from: data) {
            var prefs = Preferences()
            if !legacy.apiKey.cleaned.isEmpty {
                prefs.provider = .deepseek
                prefs[.deepseek].key = legacy.apiKey.cleaned
            }
            return prefs
        }
        throw Issue("无法读取设置，请检查本机配置。")
    }
    func save(_ prefs: Preferences) throws {
        do { try write(prefs.diskCopy, to: file) } catch { throw Issue("无法保存设置，请检查本机配置目录的访问权限。") }
    }
    private func write<T: Encodable>(_ value: T?, to url: URL) throws {
        let fs = FileManager.default
        guard let value else {
            if fs.fileExists(atPath: url.path) { try fs.removeItem(at: url) }
            return
        }
        try fs.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fs.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        try fs.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func lastTranslation() throws -> LastTranslation? {
        guard FileManager.default.fileExists(atPath: draftFile.path) else { return nil }
        do { return try JSONDecoder().decode(LastTranslation.self, from: Data(contentsOf: draftFile)) } catch
        { throw Issue("未能读取上次的翻译。") }
    }
    func remember(_ draft: LastTranslation?) throws {
        do { try write(draft, to: draftFile) } catch { throw Issue(draft == nil ? "未能清除本机草稿。" : "未能保存本机草稿。") }
    }
}
