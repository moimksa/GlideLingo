import NaturalLanguage
import SwiftUI
import Translation

extension Target {
    func destination(for source: String) -> String {
        switch self {
        case .auto: return source.hasPrefix("zh") ? "en" : "zh-Hans"
        case .zh: return "zh-Hans"
        case .traditional: return "zh-Hant"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .fr: return "fr"
        case .de: return "de"
        case .es: return "es"
        }
    }
}

/// Each visible window owns a translator. SwiftUI presents the language-pack
/// sheet in that window, even for screenshots when the editor is hidden.
@MainActor
final class AppleTranslator: ObservableObject {
    struct Direction: Hashable {
        let source: String
        let target: String
        var configuration: TranslationSession.Configuration {
            .init(source: Locale.Language(identifier: source), target: Locale.Language(identifier: target))
        }
    }
    struct Job: Identifiable {
        let id: UUID
        let direction: Direction
        let texts: [String]
        let response: CheckedContinuation<[String], Error>
    }
    @Published private(set) var job: Job?

    static func source(_ text: String) -> String {
        let detected = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
        if let detected, detected != "und" { return detected }
        return text.contains { $0.unicodeScalars.contains { $0.properties.isIdeographic } } ? "zh-Hans" : "en"
    }

    func translate(_ strings: [String], to target: Target) async throws -> [String] {
        var output = strings
        var groups: [Direction: [Int]] = [:]
        // Short labels are often ambiguous. Use the surrounding text as a hint.
        let context = Self.source(strings.joined(separator: "\n"))
        for (i, string) in strings.enumerated() {
            guard string.contains(where: \.isLetter) else { continue }
            var from = Self.source(string)
            if string.count < 16, string.allSatisfy(\.isASCII), !context.hasPrefix("zh") { from = context }
            let to = target.destination(for: from)
            if from == to { continue }
            if from.hasPrefix("zh") && to.hasPrefix("zh") {
                let transform = StringTransform(
                    to == "zh-Hant" ? "Simplified-Traditional" : "Traditional-Simplified")
                output[i] = string.applyingTransform(transform, reverse: false) ?? string
                continue
            }
            groups[Direction(source: from, target: to), default: []].append(i)
        }
        for (direction, indices) in groups {
            try Task.checkCancellation()
            let original = indices.map { strings[$0] }
            let from = Locale.Language(identifier: direction.source)
            let to = Locale.Language(identifier: direction.target)
            let status = await LanguageAvailability().status(from: from, to: to)
            guard status != .unsupported else {
                throw Issue("Apple 不支持 \(direction.source) → \(direction.target)，请换用其他翻译服务。")
            }
            let values: [String]
            if #available(macOS 26.0, *), status == .installed {
                let session = TranslationSession(installedSource: from, target: to)
                values = try await Self.translateBatch(original, using: session)
            } else {
                values = try await request(direction, original)
            }
            for (i, translated) in zip(indices, values) { output[i] = translated }
        }
        return output
    }

    private func request(_ direction: Direction, _ texts: [String]) async throws -> [String] {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { response in
                if let previous = job { finish(previous.id, .failure(CancellationError())) }
                job = Job(id: id, direction: direction, texts: texts, response: response)
            }
        } onCancel: {
            Task { @MainActor in self.finish(id, .failure(CancellationError())) }
        }
    }
    func finish(_ id: UUID, _ result: Result<[String], Error>) {
        guard let active = job, active.id == id else { return }
        job = nil
        active.response.resume(with: result)
    }
    static func translateBatch(_ texts: [String], using session: TranslationSession) async throws -> [String]
    {
        let requests = texts.enumerated().map {
            TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset))
        }
        let responses = try await session.translations(from: requests)
        var result: [Int: String] = [:]
        for value in responses {
            guard let id = Int(value.clientIdentifier ?? ""), texts.indices.contains(id),
                !value.targetText.cleaned.isEmpty
            else { continue }
            result[id] = value.targetText
        }
        guard result.count == texts.count else { throw Issue("系统返回的段落不完整，请重试。") }
        return texts.indices.compactMap { result[$0] }
    }
}

struct SystemLanguageHost: View {
    @ObservedObject var bridge: AppleTranslator
    var body: some View {
        if let job = bridge.job {
            Color.clear
                .translationTask(job.direction.configuration) { session in
                    do {
                        let values = try await AppleTranslator.translateBatch(job.texts, using: session)
                        bridge.finish(job.id, .success(values))
                    } catch {
                        bridge.finish(job.id, .failure(Issue("Apple 翻译未完成，请确认已下载所需语言。")))
                    }
                }
                .id(job.id)
                .onDisappear { bridge.finish(job.id, .failure(CancellationError())) }
                .allowsHitTesting(false)
        }
    }
}
