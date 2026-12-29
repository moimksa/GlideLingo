import Foundation

/// A short-lived session is kept alive through all batches of one translation.
/// Never invalidate the caller's session (the test transport, for example).
final class TranslationConnection: Sendable {
    static let shared = TranslationConnection(direct: false)
    let session: URLSession
    private let owned: Bool
    var injectedSession: URLSession? { owned ? nil : session }

    init(injected: URLSession) {
        session = injected
        owned = false
    }

    init(direct: Bool) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 210
        if direct {
            // nil follows macOS. A non-empty dictionary with all flags set to
            // zero can still use the system proxy. Only override this session.
            config.connectionProxyDictionary = [:]
        }
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        owned = true
    }

    deinit { if owned { session.finishTasksAndInvalidate() } }
}

/// A deadline since the last non-empty model delta, not the last network packet.
/// Cancellation propagates to the request, including before the response headers.
final class TranslationDeadline: @unchecked Sendable {
    private let lock = NSLock()
    private let seconds: TimeInterval
    private let firstContentLimit: TimeInterval
    private var last = ProcessInfo.processInfo.systemUptime
    private var started = false
    private var responded = false
    private var sawKeepAlive = false
    private let streaming: Bool

    init(seconds: TimeInterval, streaming: Bool = true, firstContentLimit: TimeInterval? = nil) {
        self.seconds = seconds
        self.firstContentLimit = firstContentLimit ?? seconds
        self.streaming = streaming
    }

    func receivedResponse() {
        lock.withLock { responded = true }
    }

    // Headers and queue notifications affect the status label only. The initial
    // deadline runs from dispatch until the first non-empty translation value.
    func receivedKeepAlive() -> Bool {
        lock.withLock {
            guard responded, !started else { return false }
            defer { sawKeepAlive = true }
            return !sawKeepAlive
        }
    }

    func receivedContent() {
        lock.withLock {
            last = ProcessInfo.processInfo.systemUptime
            started = true
        }
    }

    func run(_ request: @escaping @Sendable () async throws -> String) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            defer { group.cancelAll() }
            group.addTask(operation: request)
            group.addTask { [self] in
                while true {
                    try Task.checkCancellation()
                    let delay = try lock.withLock {
                        let limit = started ? seconds : firstContentLimit
                        let left = last + limit - ProcessInfo.processInfo.systemUptime
                        guard left > 0 else {
                            if !streaming { throw Issue("等待完整译文超时。", transient: true) }
                            let reason: String
                            if started {
                                reason = "译文接收超时。"
                            } else if sawKeepAlive {
                                reason = "服务已响应，但迟迟没有返回译文。"
                            } else if responded {
                                reason = "等待首段译文超时。"
                            } else {
                                reason = "等待服务器响应超时。"
                            }
                            throw Issue(reason, retryWithoutStreaming: true, transient: true)
                        }
                        // The first wait may be longer than the idle timeout.
                        // Recheck in time even if text starts just after this sleep.
                        return min(left, seconds)
                    }
                    try await Task.sleep(for: .seconds(delay))
                }
            }
            guard let value = try await group.next() else { throw CancellationError() }
            try Task.checkCancellation()
            return value
        }
    }
}

extension TranslationClient {
    func connectionIssue(_ error: Error, streaming: Bool = false) -> Issue {
        if provider == .ollama {
            let transient: Bool
            switch (error as? URLError)?.code {
            case .cannotConnectToHost, .timedOut, .networkConnectionLost: transient = true
            default: transient = false
            }
            return Issue("无法连接本机 Ollama，请检查服务和模型。", transient: transient)
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet:
            return Issue("网络已断开，恢复连接后可重试。")
        case .timedOut:
            return Issue("等待服务响应超时。", retryWithoutStreaming: streaming, transient: true)
        case .cannotFindHost, .dnsLookupFailed:
            return Issue("无法解析服务器地址，请检查网络或代理。", transient: true)
        case .cannotConnectToHost:
            return Issue("无法连接服务器，请检查网络或代理。", transient: true)
        case .networkConnectionLost:
            return Issue("接收译文时连接中断。", retryWithoutStreaming: streaming, transient: true)
        case .cancelled:
            return Issue("接收译文时连接中断。", retryWithoutStreaming: streaming)
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return Issue("未能建立安全连接，请检查代理与系统时间。")
        default:
            return Issue("未能连接翻译服务，请检查网络和接口地址。")
        }
    }
}
