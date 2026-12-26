import AppKit

// Two solid leaves and a clear spine stay legible at menu bar size.
// Template rendering follows the menu bar's own contrast and highlight.
enum MenuIcon {
    static func make() -> NSImage {
        let image = NSImage(size: .init(width: 19, height: 17), flipped: true) { _ in
            let book = NSBezierPath()
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
            func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
                book.curve(to: point(x, y), controlPoint1: point(a, b), controlPoint2: point(c, d))
            }
            book.move(to: point(0.65, 4.4))
            curve(0.4, 3.7, 0.7, 3.3, 1.6, 3.45)
            curve(4.6, 3.9, 6.95, 5, 8.25, 6.55)
            curve(7.45, 9, 7.33, 11.7, 7.9, 14.5)
            curve(6.8, 13.5, 5.3, 13, 3.9, 12.65)
            curve(3.25, 12.5, 3, 12.2, 2.9, 11.7)
            curve(2.25, 8.7, 1.65, 6.6, 0.65, 4.4)
            book.close()
            book.move(to: point(9.4, 15))
            curve(8.1, 8.6, 10.15, 3.15, 17.5, 1.65)
            curve(18.25, 1.5, 18.65, 1.9, 18.3, 2.65)
            curve(16.85, 5.85, 16.25, 8.7, 15.75, 11.3)
            curve(15.6, 12, 15.25, 12.45, 14.4, 12.6)
            curve(12.5, 12.95, 10.8, 13.65, 9.4, 15)
            book.close()
            NSColor.black.setFill()
            book.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GlideLingo"
        return image
    }
}
