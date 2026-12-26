import AppKit
import Carbon.HIToolbox

enum TranslationShortcut: CaseIterable {
    case input, capture, extract
    var title: String {
        switch self {
        case .input: return "输入翻译"
        case .capture: return "截图翻译"
        case .extract: return "截图取字"
        }
    }
}

/// Store physical keys, never the text produced by the user's input method.
struct HotKey: Codable, Hashable {
    let code: UInt32
    let modifiers: UInt32
    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"),
        (.command, cmdKey, "⌘"),
    ]
    init(_ code: Int, _ flags: NSEvent.ModifierFlags) {
        self.code = UInt32(code)
        modifiers = Self.flags.reduce(0) { flags.contains($1.0) ? $0 | UInt32($1.1) : $0 }
    }
    init(_ event: NSEvent) {
        self.init(Int(event.keyCode), event.modifierFlags)
    }
    // Carbon identifies a combination independently of the action it currently triggers.
    var eventID: UInt32 { (modifiers << 16) | code }
    var symbols: String {
        Self.flags.compactMap { modifiers & UInt32($0.1) != 0 ? $0.2 : nil }.joined()
    }
    var label: String { symbols + (keyName ?? "?") }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    private static let special = [
        kVK_Space: "空格", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]
    private var keyName: String? {
        if let n = Self.functionKeys.firstIndex(of: Int(code)) { return "F\(n+1)" }
        if let name = Self.special[Int(code)] { return name }
        guard code < 128,
            let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let value = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(value).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var state: UInt32 = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        var length = 0
        let result = withExtendedLifetime(source) {
            UCKeyTranslate(
                UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self),
                UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, buffer.count, &length, &buffer)
        }
        guard result == noErr, length == 1, (33...126).contains(buffer[0]) else { return nil }
        let name = String(utf16CodeUnits: buffer, count: length).uppercased()
        return (65...92).contains(code) ? "数字键盘 " + name : name
    }
    var problem: String? {
        let mask = UInt32(cmdKey | controlKey | optionKey | shiftKey)
        guard modifiers & ~mask == 0, let name = keyName else { return "这个键暂不支持，请换一个。" }
        guard modifiers & ~UInt32(shiftKey) != 0 || Self.functionKeys.contains(Int(code)) else {
            return "请同时按住 ⌃、⌥ 或 ⌘ 中的至少一个，也可以直接用功能键。"
        }
        if modifiers == UInt32(cmdKey)
            && ["A", "C", "F", "H", "M", "N", "O", "P", "Q", "S", "T", "V", "W", "X", "Z", ",", "↩", "⌤"]
                .contains(name)
            || modifiers == UInt32(cmdKey | shiftKey) && ["C", "P", "Z", "Q"].contains(name)
        {
            return "\(label) 已有常用功能，请换一个组合。"
        }
        return nil
    }
    static func systemKeys() -> Set<UInt32> {
        var result: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&result) == noErr,
            let items = result?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        return Set(
            items.compactMap { item in
                guard item[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                    let key = item[kHISymbolicHotKeyCode as String] as? UInt32,
                    let flags = item[kHISymbolicHotKeyModifiers as String] as? UInt32,
                    key < 128, flags & ~UInt32(cmdKey | controlKey | optionKey | shiftKey) == 0
                else { return nil }
                return (flags << 16) | key
            })
    }
}

struct ShortcutBindings: Codable, Equatable {
    private var input: HotKey? = HotKey(kVK_ANSI_A, [.control, .shift])
    private var capture: HotKey? = HotKey(kVK_ANSI_S, [.control, .shift])
    private var extract: HotKey?
    static let standard = ShortcutBindings()
    private static let storageKey = "translationShortcuts.v1"

    subscript(action: TranslationShortcut) -> HotKey? {
        get {
            switch action {
            case .input: return input
            case .capture: return capture
            case .extract: return extract
            }
        }
        set {
            switch action {
            case .input: input = newValue
            case .capture: capture = newValue
            case .extract: extract = newValue
            }
        }
    }
    func action(for key: HotKey) -> TranslationShortcut? {
        TranslationShortcut.allCases.first { self[$0] == key }
    }
    func validate() throws {
        for action in TranslationShortcut.allCases {
            guard let combo = self[action] else { continue }
            if let problem = combo.problem { throw Issue(problem) }
            if let other = self.action(for: combo), other != action {
                throw Issue("\(combo.label) 已用于「\(other.title)」，请换一个组合。")
            }
        }
    }
    static func load(from store: UserDefaults = .standard) -> Self {
        guard let data = store.data(forKey: storageKey),
            let bindings = try? JSONDecoder().decode(Self.self, from: data),
            (try? bindings.validate()) != nil
        else { return standard }
        return bindings
    }
    func save(to store: UserDefaults = .standard) throws {
        try validate()
        store.set(try JSONEncoder().encode(self), forKey: Self.storageKey)
    }
}

/// Keep the previous registrations until every new key and the settings save succeed.
/// A swap reuses both existing registrations, without a gap or a second registration.
@MainActor final class HotKeyRegistry {
    static let signature: OSType = 0x474C_4E47
    private var active: [HotKey: EventHotKeyRef] = [:]

    func key(for id: UInt32) -> HotKey? { active.keys.first { $0.eventID == id } }

    private func register(_ key: HotKey, reserved: Set<UInt32>) throws -> EventHotKeyRef {
        if reserved.contains(key.eventID) { throw Issue("\(key.label) 已被 macOS 使用，请换一个组合。") }
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(
            key.code, key.modifiers,
            EventHotKeyID(signature: Self.signature, id: key.eventID), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &ref)
        guard result == noErr, let ref else {
            throw Issue("无法注册 \(key.label)，可能已被其他应用占用。请换一个组合。")
        }
        return ref
    }

    func start(_ bindings: ShortcutBindings) -> Set<TranslationShortcut> {
        let reserved = HotKey.systemKeys()
        var unavailable = Set<TranslationShortcut>()
        for action in TranslationShortcut.allCases {
            guard let key = bindings[action], active[key] == nil else { continue }
            do { active[key] = try register(key, reserved: reserved) } catch { unavailable.insert(action) }
        }
        return unavailable
    }

    func replace(with bindings: ShortcutBindings, commit: () throws -> Void) throws {
        try bindings.validate()
        let reserved = HotKey.systemKeys()
        var next: [HotKey: EventHotKeyRef] = [:]
        do {
            for action in TranslationShortcut.allCases {
                guard let key = bindings[action] else { continue }
                next[key] = try active[key] ?? register(key, reserved: reserved)
            }
            try commit()
        } catch {
            for (key, ref) in next where active[key] == nil { UnregisterEventHotKey(ref) }
            throw error
        }
        for (key, ref) in active where next[key] == nil { UnregisterEventHotKey(ref) }
        active = next
    }
    func stop() {
        for ref in active.values { UnregisterEventHotKey(ref) }
        active.removeAll()
    }
}
