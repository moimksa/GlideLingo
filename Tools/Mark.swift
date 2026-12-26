import SwiftUI

/// The two leaves share a curved spine. Coordinates are in a 160 × 140 artboard.
struct TranslateMark: View {
    private let midnight = Color(red: 0.045, green: 0.052, blue: 0.31)
    private let blue = Color(red: 0.08, green: 0.32, blue: 0.96)
    private let sky = Color(red: 0.1, green: 0.72, blue: 1)
    private let jade = Color(red: 0.18, green: 0.95, blue: 0.84)
    private let ice = Color(red: 0.87, green: 1, blue: 1)

    private func leaf(_ page: Leaf, _ colours: [Color], angle: UnitPoint = .topLeading) -> some View {
        page.fill(LinearGradient(colors: colours, startPoint: angle, endPoint: .bottom))
            .overlay(
                page.stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.83), .white.opacity(0.09),
                            midnight.opacity(0.2),
                        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.25))
    }

    var body: some View {
        ZStack {
            leaf(.binding, [blue, midnight, Color(red: 0.26, green: 0.19, blue: 0.82)])
                .shadow(color: midnight.opacity(0.22), radius: 6, y: 6)
            leaf(.under, [sky, blue, Color(red: 0.25, green: 0.17, blue: 0.86)])
            leaf(.left, [ice, jade, sky, blue])
            leaf(.right, [ice, sky, blue, midnight], angle: .topTrailing)
                .shadow(color: midnight.opacity(0.23), radius: 3, x: -2, y: 3)
            Leaf.light.fill(
                LinearGradient(
                    colors: [.white.opacity(0.85), .white.opacity(0.13), sky.opacity(0.04)],
                    startPoint: .topTrailing, endPoint: .bottomLeading))
            Leaf.fold.fill(
                LinearGradient(
                    colors: [.white.opacity(0.76), sky.opacity(0.14), midnight.opacity(0.42)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .frame(width: 160, height: 140)
        .compositingGroup()
        .shadow(color: blue.opacity(0.15), radius: 10, x: 3, y: 6)
    }
}

private enum Leaf: Shape {
    case binding, under, left, right, light, fold
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func move(_ x: CGFloat, _ y: CGFloat) { p.move(to: .init(x: x, y: y)) }
        func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            p.addCurve(to: .init(x: x, y: y), control1: .init(x: a, y: b), control2: .init(x: c, y: d))
        }
        switch self {
        case .binding:
            move(11, 57)
            curve(17, 69, 29, 95, 33, 109)
            curve(36, 117, 49, 115, 65, 125)
            curve(71, 129, 76, 130, 82, 126)
            curve(98, 116, 117, 112, 130, 112)
            curve(137, 112, 138, 108, 138, 102)
            curve(139, 85, 138, 65, 143, 46)
            curve(117, 61, 87, 62, 73, 80)
            curve(58, 64, 30, 60, 11, 57)
        case .under:
            move(68, 119)
            curve(92, 99, 113, 100, 127, 99)
            curve(132, 99, 133, 98, 134, 94)
            curve(136, 78, 139, 59, 147, 36)
            curve(100, 37, 70, 57, 68, 119)
        case .left:
            move(8, 39)
            curve(5, 34, 8, 30, 14, 31)
            curve(33, 34, 66, 40, 80, 61)
            curve(84, 72, 75, 98, 72, 121)
            curve(60, 107, 50, 105, 36, 102)
            curve(32, 101, 30, 99, 29, 94)
            curve(25, 75, 16, 52, 8, 39)
        case .right:
            move(71, 122)
            curve(66, 101, 65, 79, 74, 59)
            curve(84, 36, 116, 17, 148, 12)
            curve(154, 11, 157, 15, 154, 21)
            curve(142, 42, 136, 65, 127, 80)
            curve(118, 96, 94, 91, 71, 122)
        case .light:
            move(71, 121)
            curve(73, 84, 97, 62, 117, 51)
            curve(135, 41, 148, 30, 154, 18)
            curve(148, 39, 139, 62, 126, 77)
            curve(112, 91, 91, 90, 71, 121)
        case .fold:
            move(8, 37)
            curve(23, 54, 56, 49, 72, 75)
            curve(66, 93, 67, 105, 71, 121)
            curve(62, 109, 52, 97, 38, 86)
            curve(22, 72, 20, 51, 8, 37)
        }
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: rect.width / 160, y: rect.height / 140))
    }
}
