import AppKit

enum Sample {
    static let input =
        "The Moon does not produce its own light. What we see is sunlight reflected from its surface."
    static let chinese = "月球本身并不发光。我们看到的月光，其实是月球表面反射的阳光。"
    static let blocks: [Block] = [
        Block(
            text: "Why does the Moon shine?", box: CGRect(x: 516, y: 118, width: 796, height: 78),
            lines: [CGRect(x: 516, y: 118, width: 796, height: 78)], height: 64, translation: "月亮为什么会发光？",
            bold: true),
        Block(
            text: input, box: CGRect(x: 516, y: 230, width: 770, height: 94),
            lines: [CGRect(x: 516, y: 230, width: 770, height: 94)], height: 36, translation: chinese),
        Block(
            text: "As the Moon orbits Earth, the portion of its sunlit side we can see changes.",
            box: CGRect(x: 516, y: 348, width: 770, height: 94),
            lines: [CGRect(x: 516, y: 348, width: 770, height: 94)], height: 36,
            translation: "月球绕地球运行时，我们能看到的亮面也在变化。"),
    ]
    static let original: CGImage = Typeset.bitmap(size: CGSize(width: 1360, height: 508)) {
        let bounds = CGRect(x: 0, y: 0, width: 1360, height: 508)
        let night = NSColor(srgbRed: 0.09, green: 0.14, blue: 0.25, alpha: 1)
        let paper = NSColor(srgbRed: 0.993, green: 0.989, blue: 0.98, alpha: 1)
        paper.setFill()
        bounds.fill()
        let area = CGRect(x: 0, y: 0, width: 454, height: 508)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: area).addClip()
        NSGradient(starting: night, ending: NSColor(srgbRed: 0.10, green: 0.24, blue: 0.34, alpha: 1))!.draw(
            in: area, angle: 40)
        for i in 0..<124 {
            let r = CGFloat(1 + i % 4)
            NSColor.white.withAlphaComponent(0.2 + CGFloat(i % 6) * 0.09).setFill()
            NSBezierPath(
                ovalIn: CGRect(
                    x: (i * i * 43 + i * 136 + 12) % 449, y: (i * 79 + i * i * 27 + 121) % 507, width: Int(r),
                    height: Int(r))
            ).fill()
        }
        let moon = CGRect(x: 109, y: 139, width: 236, height: 236)
        for dist in [36.0, 91.0, 151.0] {
            let path = NSBezierPath(ovalIn: moon.insetBy(dx: -dist, dy: -dist))
            NSColor.white.withAlphaComponent(0.22).setStroke()
            path.lineWidth = 1.3
            path.stroke()
        }
        NSColor(srgbRed: 1, green: 0.53, blue: 0.37, alpha: 1).setFill()
        NSBezierPath(ovalIn: CGRect(x: 57, y: 115, width: 19, height: 19)).fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: moon).addClip()
        NSGradient(
            starting: NSColor(srgbRed: 1, green: 0.96, blue: 0.79, alpha: 1),
            ending: NSColor(srgbRed: 0.98, green: 0.68, blue: 0.48, alpha: 1))!.draw(in: moon, angle: 130)
        for i in 0..<67 {
            let r = i * i % 41 + 6
            NSColor.brown.withAlphaComponent(0.09).setFill()
            NSBezierPath(
                ovalIn: CGRect(
                    x: 95 + (i * i * 13 + 7) % 235, y: 122 + (i * 53 + 11) % 242, width: r, height: r)
            ).fill()
        }
        night.withAlphaComponent(0.96).setFill()
        NSBezierPath(ovalIn: moon.offsetBy(dx: 69, dy: -38)).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (x, y, s) in [(346, 105, 17), (87, 339, 12), (370, 391, 8), (201, 62, 7)] {
            NSColor.white.setFill()
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: y - s))
            for (a, b) in [(2, -2), (s, 0), (2, 2), (0, s), (-2, 2), (-s, 0), (-2, -2)] {
                path.line(to: NSPoint(x: x + a, y: y + b))
            }
            path.close()
            path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        ("LUNAR NOTES     /     01" as NSString).draw(
            at: CGPoint(x: 516, y: 60),
            withAttributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .semibold), .kern: 3,
                .foregroundColor: NSColor(srgbRed: 0.67, green: 0.28, blue: 0.19, alpha: 1),
            ])
        for b in blocks {
            let font =
                b.bold
                ? NSFont(name: "Georgia-Bold", size: 53) ?? .boldSystemFont(ofSize: 53)
                : .systemFont(ofSize: 32, weight: .regular)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 5
            (b.text as NSString).draw(
                with: b.box, options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.foregroundColor: night, .font: font, .paragraphStyle: style])
        }
    }
    static let translated = Typeset.render(original, blocks)
}
