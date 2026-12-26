import AppKit
import Vision

extension CGImage {
    var pixelSize: CGSize { CGSize(width: width, height: height) }
    var logicalBounds: CGRect { CGRect(origin: .zero, size: pixelSize) }
    var appImage: NSImage { NSImage(cgImage: self, size: pixelSize) }
    var png: Data? { NSBitmapImageRep(cgImage: self).representation(using: .png, properties: [:]) }
}

struct Block {
    var text: String
    var box: CGRect
    var lines: [CGRect]
    var height: CGFloat
    var translation = ""
    var bold = false
    var quick = false
}

enum Recognition {
    private static let warm = DispatchSemaphore(value: 0)
    private static let queue = DispatchQueue(
        label: "io.github.moimksa.glidelingo.highaccuracy", qos: .userInitiated)
    static func preheat() {
        let warmup = Typeset.bitmap(size: CGSize(width: 360, height: 84)) {
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 360, height: 84).fill()
            ("Translation GlideLingo" as NSString).draw(
                at: NSPoint(x: 12, y: 14),
                withAttributes: [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: NSColor.black])
        }
        prepare(warmup)
    }
    static func prepare(_ sample: CGImage) {
        queue.async {
            _ = try? runVision(sample)
            warm.signal()
        }
    }
    static var ready: Bool {
        if warm.wait(timeout: .now()) == .success {
            warm.signal()
            return true
        }
        return false
    }
    private final class Decision: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<[Block], Error>?
        init(_ c: CheckedContinuation<[Block], Error>) { continuation = c }
        func finish(_ result: Result<[Block], Error>) {
            lock.lock()
            let value = continuation
            continuation = nil
            lock.unlock()
            value?.resume(with: result)
        }
        func isPending() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return continuation != nil
        }
    }
    static func local(_ image: CGImage) async throws -> [Block] {
        try await withCheckedThrowingContinuation { continuation in
            let ticket = Decision(continuation)
            let pool = DispatchQueue.global(qos: .userInitiated)
            queue.async {
                if ticket.isPending() { ticket.finish(Result { try runVision(image) }) }
            }
            pool.asyncAfter(deadline: .now() + (ready ? 2.0 : 0.8)) {
                if ticket.isPending() {
                    if let fast = try? runVision(image, quick: true), !fast.isEmpty {
                        ticket.finish(.success(fast))
                    }
                }
            }
            pool.asyncAfter(deadline: .now() + 15) {
                ticket.finish(.failure(Issue("多语种识别尚未就绪，请稍后重试。")))
            }
        }
    }
    static func runVision(_ image: CGImage, quick: Bool = false) throws -> [Block] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = quick ? .fast : .accurate
        req.recognitionLanguages =
            quick
            ? ["en-US", "fr-FR", "de-DE", "es-ES"]
            : ["en-US", "zh-Hans", "zh-Hant", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]
        req.automaticallyDetectsLanguage = !quick
        req.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([req])
        try Task.checkCancellation()
        let items: [Block] = (req.results ?? []).compactMap { r in
            guard let candidate = r.topCandidates(1).first, !candidate.string.cleaned.isEmpty else {
                return nil
            }
            if quick && candidate.confidence < 0.32 { return nil }
            let b = r.boundingBox
            let rect = VNImageRectForNormalizedRect(
                CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), image.width, image.height
            ).intersection(image.logicalBounds)
            guard rect.width > 2 && rect.height > 3 else { return nil }
            let box =
                quick
                ? rect.insetBy(dx: -1.0, dy: -rect.height * 0.065).intersection(image.logicalBounds) : rect
            return Block(text: candidate.string.cleaned, box: box, lines: [box], height: box.height)
        }
        guard !items.isEmpty else { throw Issue("没识别到文字，请放大原文后重截。") }
        guard items.count <= 650 else { throw Issue("文字区域过多，请分区截图。") }
        var result = group(items)
        if quick {
            for i in result.indices { result[i].quick = true }
        }
        return result
    }

    // Coordinates use the top left of the bitmap as their origin throughout this file.
    static func group(_ items: [Block]) -> [Block] {
        let sorted = items.sorted {
            $0.box.midY == $1.box.midY ? $0.box.minX < $1.box.minX : $0.box.midY < $1.box.midY
        }
        var grouped: [Block] = []
        for row in sorted {
            let b = row.box
            var index: Int?
            var distance: CGFloat = .infinity
            for i in grouped.indices.reversed() {
                let g = grouped[i]
                let a = g.lines.last!
                let h = max(a.height, b.height)
                let gap = b.minY - a.maxY
                let indent = abs(b.minX - g.box.minX)
                if gap < -h * 0.33 || gap > h * 0.43 || indent > h * 0.84
                    || min(a.height, b.height) < h * 0.69
                {
                    continue
                }
                if g.lines.count >= 9
                    || row.text.range(of: #"^([•●▪‣]|[-*]\s|\d+[.)]\s)"#, options: .regularExpression) != nil
                {
                    continue
                }
                let looksNew = row.text.first?.isUppercase == true && !g.text.hasSuffix("-")
                if g.lines.count > 1 && a.width < g.box.width * 0.81 && (looksNew || gap > h * 0.14) {
                    continue
                }
                if a.width < b.width * 0.55 && looksNew && a.width < h * 20 { continue }
                if gap > h * 0.20 && (looksNew || g.text.last.map({ ".?!。！？".contains($0) }) == true) {
                    continue
                }
                if (a.width < h * 6 && b.width < h * 6) && (looksNew || gap > h * 0.14) { continue }
                // Don't form a bounding box that would cover a neighboring column.
                let union = g.box.union(b).insetBy(dx: 2, dy: 2)
                guard
                    !grouped.indices.contains(where: {
                        $0 != i && grouped[$0].box.insetBy(dx: 2, dy: 2).intersects(union)
                    })
                else { continue }
                let score = abs(gap) + indent * 0.5
                if score < distance {
                    distance = score
                    index = i
                }
            }
            if let i = index {
                var g = grouped[i]
                if g.text.hasSuffix("-") && row.text.first?.isLowercase == true {
                    g.text.removeLast()
                } else if let last = g.text.last, let first = row.text.first, last.isASCII || first.isASCII {
                    g.text += " "
                }
                g.text += row.text
                g.box = g.box.union(b)
                g.height = (g.height * CGFloat(g.lines.count) + b.height) / CGFloat(g.lines.count + 1)
                g.lines.append(b)
                grouped[i] = g
            } else {
                grouped.append(row)
            }
        }
        let heights = items.map(\.height).sorted()
        if !heights.isEmpty {
            for i in grouped.indices {
                grouped[i].bold = grouped[i].height > 1.14 * heights[heights.count / 2]
            }
        }
        return grouped
    }
}

struct Ink {
    let background: NSColor
    let foreground: NSColor
    let weight: NSFont.Weight
}

// Approximate the local paper color by the most frequent RGB bin. The source is
// sampled once, before any translation is painted. Useful for dark and light UI.
private struct Pixels {
    let rgba: [UInt8]
    let w: Int
    let h: Int
    init?(image: CGImage) {
        w = image.width
        h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let width = w
        let height = h
        let ok = bytes.withUnsafeMutableBytes { data -> Bool in
            guard
                let ctx = CGContext(
                    data: data.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(image.logicalBounds)
            ctx.draw(image, in: image.logicalBounds)
            return true
        }
        guard ok else { return nil }
        rgba = bytes
    }
    func ink(_ b: CGRect) -> Ink {
        var bins = [Int: (n: Int, r: Int, g: Int, b: Int)]()
        let step = max(1, Int(sqrt(b.width * b.height / 6500)))
        var total = 0
        for y in stride(from: max(0, Int(b.minY)), to: min(Int(b.maxY), h), by: step) {
            for x in stride(from: max(0, Int(b.minX)), to: min(Int(b.maxX), w), by: step) {
                let p = (y * w + x) * 4
                let r = Int(rgba[p])
                let g = Int(rgba[p + 1])
                let b = Int(rgba[p + 2])
                let key = (r >> 4) * 256 + (g >> 4) * 16 + (b >> 4)
                let z = bins[key] ?? (0, 0, 0, 0)
                bins[key] = (z.0 + 1, z.1 + r, z.2 + g, z.3 + b)
                total += 1
            }
        }
        let c = bins.values.max { $0.n < $1.n } ?? (n: 1, r: 255, g: 255, b: 255)
        let scale = 1 / CGFloat(c.n * 255)
        let bg = NSColor(
            srgbRed: CGFloat(c.r) * scale, green: CGFloat(c.g) * scale, blue: CGFloat(c.b) * scale, alpha: 1)
        let light = (CGFloat(c.r) * 0.299 + CGFloat(c.g) * 0.587 + CGFloat(c.b) * 0.114) * scale > 0.56
        let fg = light ? NSColor(white: 0.08, alpha: 1) : NSColor.white
        return Ink(
            background: bg, foreground: fg,
            weight: CGFloat(c.n) / CGFloat(max(total, 1)) < 0.69 ? .semibold : .regular)
    }
}

enum Typeset {
    // Each render has an independent bitmap and graphics context. Keep text
    // measurement and compositing off the main actor, including the final pass.
    static func compose(_ image: CGImage, _ blocks: [Block]) async -> CGImage {
        autoreleasepool { render(image, blocks) }
    }

    static func bitmap(size: CGSize, draw: () -> Void) -> CGImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let base = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: base.cgContext, flipped: true)
        base.cgContext.translateBy(x: 0, y: size.height)
        base.cgContext.scaleBy(x: 1, y: -1)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
    static func render(_ original: CGImage, _ blocks: [Block]) -> CGImage {
        guard let px = Pixels(image: original) else { return original }
        return bitmap(size: original.pixelSize) {
            original.appImage.draw(
                in: original.logicalBounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true,
                hints: nil)
            var jobs = [(Block, Ink, CGRect)]()
            for (i, b) in blocks.enumerated() where !b.translation.isEmpty && b.translation != b.text {
                let ink = px.ink(b.lines.first ?? b.box)
                let pad = max(1, round(b.height * 0.045))
                var box = b.box.insetBy(dx: -pad, dy: -pad)
                if b.lines.count == 1 && b.box.width < b.height * 14 {
                    let obstacles = blocks.enumerated().filter { j, other in
                        i != j && other.box.minX >= b.box.maxX && other.box.maxY > b.box.minY
                            && other.box.minY < b.box.maxY
                    }
                    let edge =
                        obstacles.map { $0.element.box.minX - pad * 2 }.min() ?? CGFloat(original.width)
                    box.size.width = max(box.width, min(edge - box.minX, box.width * 1.35))
                }
                ink.background.setFill()
                for line in b.lines { line.insetBy(dx: -pad, dy: -pad).integral.fill() }
                jobs.append((b, ink, box.intersection(original.logicalBounds)))
            }
            for (b, ink, rect) in jobs {
                drawString(b.translation, in: rect, maximum: b.height * 0.94, ink: ink, bold: b.bold)
            }
        }
    }
    static func drawString(_ text: String, in rect: CGRect, maximum: CGFloat, ink: Ink, bold: Bool) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let value = text as NSString
        func formatted(_ size: CGFloat) -> ([NSAttributedString.Key: Any], CGSize) {
            let attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: ink.foreground,
                .font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : ink.weight),
                .paragraphStyle: style,
            ]
            return (
                attributes,
                value.boundingRect(
                    with: CGSize(width: rect.width, height: 100000), options: opts, attributes: attributes
                ).size
            )
        }
        var lo: CGFloat = min(3, maximum)
        var hi = max(lo, maximum)
        for _ in 0..<10 {
            let mid = (lo + hi) / 2
            let size = formatted(mid).1
            if size.height <= rect.height + 0.3 && size.width <= rect.width + 0.3 {
                lo = mid
            } else {
                hi = mid
            }
        }
        let (attrs, measured) = formatted(lo)
        var area = rect
        area.origin.y += max(0, round((rect.height - measured.height) * 0.42))
        area.size.height = ceil(measured.height) + 2
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect.insetBy(dx: 0, dy: -0.5)).addClip()
        value.draw(with: area, options: opts, attributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }
}
