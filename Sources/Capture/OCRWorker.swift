import Foundation
import ImageIO

// Vision's accurate and fast detectors can wait on the same process-local
// resource. A timeout alone would leave that resource blocked for every retry.
// Start a short-lived copy of this executable before any app or settings setup.
// The only payloads are an image on stdin and recognized regions on stdout.
final class OCRWorker: @unchecked Sendable {
    private enum Mode: String {
        case accurate = "--ocr-accurate"
        case fast = "--ocr-fast"
    }
    private enum Reply: Codable {
        case text([Block])
        case issue(String)
    }
    enum Failure: Error { case unavailable, timeout }

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard args.count == 2, let mode = Mode(rawValue: args[1]) else { return false }
        // Also exit if the parent quits while Vision is blocked.
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { _exit(1) }
        do {
            guard let data = try FileHandle.standardInput.readToEnd(),
                let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { return true }
            let reply: Reply
            do {
                reply = .text(try Recognition.runVision(image, quick: mode == .fast))
            } catch let issue as Issue {
                reply = .issue(issue.message)
            }
            try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(reply))
        } catch {
            // A closed pipe means the parent cancelled. Never log the image or text.
        }
        return true
    }

    private let lock = NSLock()
    private var cancelled = false
    private var current: Process?
    private var expired = false

    func checkCancellation() throws {
        if lock.withLock({ cancelled }) { throw CancellationError() }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            if let current, current.isRunning { current.terminate() }
        }
    }

    private func expire(_ child: Process) {
        lock.withLock {
            guard current === child, child.isRunning else { return }
            expired = true
            child.terminate()
        }
    }

    func run(_ data: Data, quick: Bool, timeout: TimeInterval) throws -> [Block] {
        try checkCancellation()
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = [quick ? Mode.fast.rawValue : Mode.accurate.rawValue]
        let input = Pipe()
        let output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        // Cancelling while a large image is still being written must not send
        // SIGPIPE to the app. Limit the change to this one file descriptor.
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw Failure.unavailable }
        do { try child.run() } catch { throw Failure.unavailable }
        lock.withLock {
            current = child
            expired = false
            if cancelled && child.isRunning { child.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self, weak child] in
            if let child { self?.expire(child) }
        }
        let sent: Bool
        do {
            try writer.write(contentsOf: data)
            sent = true
        } catch { sent = false }
        try? writer.close()
        let bytes = try? output.fileHandleForReading.readToEnd()
        child.waitUntilExit()
        let timedOut = lock.withLock {
            current = nil
            return expired
        }
        try checkCancellation()
        if timedOut { throw Failure.timeout }
        guard sent, child.terminationStatus == 0, let bytes,
            let reply = try? JSONDecoder().decode(Reply.self, from: bytes)
        else { throw Failure.unavailable }
        switch reply {
        case .text(let blocks): return blocks
        case .issue(let message): throw Issue(message)
        }
    }
}

final class LocalRecognizer: @unchecked Sendable {
    // Each request waits for its own child to exit before another can start.
    private let queue = DispatchQueue(
        label: "io.github.moimksa.glidelingo.vision", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private var retryAfter: TimeInterval = 0  // accessed on queue only
    private let accurateTimeout: TimeInterval
    private let fastTimeout: TimeInterval

    init(accurateTimeout: TimeInterval = 1.8, fastTimeout: TimeInterval = 3) {
        self.accurateTimeout = accurateTimeout
        self.fastTimeout = fastTimeout
    }

    func probe(_ sample: CGImage) {
        queue.async { [self] in
            guard let data = sample.png else { return }
            _ = try? accurate(data, worker: OCRWorker())
        }
    }

    private func accurate(_ data: Data, worker: OCRWorker) throws -> [Block]? {
        do {
            let blocks = try worker.run(data, quick: false, timeout: accurateTimeout)
            retryAfter = 0
            return blocks
        } catch is OCRWorker.Failure {
            // Avoid paying the full timeout for every subsequent screenshot.
            retryAfter = ProcessInfo.processInfo.systemUptime + 120
            return nil
        }
    }

    func read(_ image: CGImage, retryAccurate: Bool = false) async throws -> [Block] {
        let worker = OCRWorker()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    let result = Result {
                        try worker.checkCancellation()
                        guard let data = image.png else { throw Issue("图片无法编码，请重新截图。") }
                        if retryAccurate || ProcessInfo.processInfo.systemUptime >= retryAfter,
                            let blocks = try accurate(data, worker: worker)
                        {
                            return blocks
                        }
                        do {
                            return try worker.run(data, quick: true, timeout: fastTimeout)
                        } catch OCRWorker.Failure.timeout {
                            throw Issue("等待系统响应超时，请缩小选区后重试。")
                        } catch OCRWorker.Failure.unavailable {
                            throw Issue("系统文字识别暂时不可用，请稍后重试。")
                        }
                    }
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            worker.cancel()
        }
    }
}
