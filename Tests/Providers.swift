import Foundation
import Translation

extension Preferences {
    static func fixture(_ key: String) -> Preferences {
        var config = Preferences()
        config.provider = .deepseek
        config.selected.key = key
        return config
    }
}

@MainActor func testServices(_ d: Desk) async throws {
    var config = Preferences.fixture("test-deepseek")
    config.glossary = "planet = 行星\nunrelated = 无关\ninvalid row"
    config.tone = .academic
    let example = config.prompt(for: "A PLANET orbits the Sun.")
    precondition(example.contains("行星") && !example.contains("无关") && example.contains("术语"))
    for provider in Provider.allCases where provider != .apple {
        config.provider = provider
        if provider != .deepseek { precondition(config.selected.key.isEmpty) }
        if provider == .custom {
            config.selected.model = "example"
            for invalid in [
                "http://test.invalid", "https://name@test.invalid", "https://test.invalid/?token=x",
                "file:///test", "http://localhost.test.invalid/v1",
            ] {
                config.selected.changeEndpoint(invalid)
                precondition(!config.ready)
            }
            config.selected.changeEndpoint("https://test.invalid/v1/chat/completions")
            let url = try config.destination()
            precondition(url.path == "/v1/chat/completions")
        }
        config.selected.key = "test-" + provider.rawValue
        let client = d.client(for: d.local, with: config)
        let text = try await client.translate("Hello", to: .zh)
        precondition(text == "你好")
        let pairs = try await client.translateBlocks(Array(Sample.blocks.prefix(2)), to: .zh)
        precondition(pairs.map(\.translation) == ["太阳", "光"])
        if provider != .deepseek {
            let requests = TransportFixture.received
            do {
                _ = try await client.cloudOCR(Data(), size: .zero)
                fatalError()
            } catch {}
            precondition(TransportFixture.received == requests)
        }
    }
    config.selected.changeEndpoint("https://new.invalid/v1")
    precondition(config.selected.key.isEmpty && config[.openai].key == "test-openai")
    config.saveKeys = false
    precondition(config.diskCopy.profiles.values.allSatisfy { $0.key.isEmpty })
    precondition(
        Target.auto.destination(for: "zh-Hans") == "en" && Target.auto.destination(for: "en") == "zh-Hans")
    let system = AppleTranslator()
    let digits = try await system.translate(["100.2", "٢٣٤٥"], to: .zh)
    precondition(digits == ["100.2", "٢٣٤٥"])
    if #available(macOS 26.0, *),
        await LanguageAvailability().status(
            from: Locale.Language(identifier: "en"), to: Locale.Language(identifier: "zh-Hans")) == .installed
    {
        let result = try await system.translate([Sample.input], to: .zh)
        precondition(!result[0].isEmpty && result[0] != Sample.input)
        print("PASS installed Apple translation model")
    } else {
        print("SKIP Apple language pair unavailable. No download requested.")
    }
    print(
        "PASS service routing, host changes, key isolation, glossary matching, local text and image routing")
}
