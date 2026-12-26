import AppKit
import SwiftUI

// The repository artwork shares the exact mark used in the application icon.
private struct Cover: View {
    let ink = Color(red: 0.06, green: 0.12, blue: 0.21)
    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [
                    Color(red: 0.98, green: 0.99, blue: 1),
                    Color(red: 0.87, green: 0.96, blue: 0.98), Color(red: 0.69, green: 0.82, blue: 1),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color(red: 0.51, green: 0.92, blue: 0.88).opacity(0.7), .clear],
                center: UnitPoint(x: 0.62, y: -0.25), startRadius: 5, endRadius: 344)
            RadialGradient(
                colors: [Color(red: 0.66, green: 0.68, blue: 1).opacity(0.8), .clear],
                center: UnitPoint(x: 1, y: 1.15), startRadius: 5, endRadius: 304)
            ZStack {
                ForEach(0..<5) { i in
                    Ellipse().stroke(.white.opacity(i < 3 ? 0.74 : 0.48), lineWidth: 0.95)
                        .frame(width: CGFloat(285 + 95 * i), height: CGFloat(122 + 61 * i))
                        .rotationEffect(.degrees(-28))
                }
                Circle().fill(.white).frame(width: 9, height: 9).offset(x: 89, y: -107)
                Circle().fill(.white).frame(width: 6, height: 6).offset(x: -171, y: 51)
                Circle().fill(ink.opacity(0.5)).frame(width: 4, height: 4).offset(x: 142, y: 74)
                TranslateMark().scaleEffect(1.55).offset(y: -3)
            }.frame(width: 420, height: 294).offset(x: 475)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Capsule().fill(Color(red: 0.04, green: 0.53, blue: 0.52)).frame(width: 22, height: 3)
                    Text("TRANSLATION   /   macOS").tracking(1.7)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(
                            ink.opacity(0.63))
                }.padding(.bottom, 13)
                Text("GlideLingo").tracking(-2.8)
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .foregroundStyle(ink).padding(.bottom, 7)
                Text("Translate right where you read.")
                    .font(.system(size: 23, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.70))
            }.offset(x: 61, y: -4)
        }
        .frame(width: 920, height: 295)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
@main struct CoverArt {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let preview = ImageRenderer(content: Cover().environment(\.colorScheme, .light))
        preview.scale = 2
        guard let output = preview.cgImage,
            let png = NSBitmapImageRep(cgImage: output).representation(using: .png, properties: [:])
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        // Export just the rendered artwork, without optional text or EXIF chunks.
        var cover = Data(png.prefix(8))
        var start = 8
        while start + 12 <= png.count {
            let length = png[start..<start + 4].reduce(0) { ($0 << 8) + Int($1) }
            let end = start + 12 + length
            guard end <= png.count else { throw CocoaError(.fileWriteUnknown) }
            let type = String(decoding: png[start + 4..<start + 8], as: UTF8.self)
            if !["eXIf", "tEXt", "iTXt", "zTXt", "tIME"].contains(type) {
                cover.append(png[start..<end])
            }
            start = end
        }
        guard start == png.count else { throw CocoaError(.fileWriteUnknown) }
        try cover.write(to: URL(fileURLWithPath: "docs/images/cover.png"), options: .atomic)
    }
}
