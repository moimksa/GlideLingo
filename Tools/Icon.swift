import AppKit
import SwiftUI

// Derive every size of the macOS icon from the vector mark.
private struct IconArtwork: View {
    var small: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 43, style: .continuous)
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(white: 0.99),
                        Color(red: 0.94, green: 0.98, blue: 1),
                        Color(red: 0.76, green: 0.84, blue: 0.96),
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
            RadialGradient(
                colors: [Color.white.opacity(0.5), .clear], center: .topLeading, startRadius: 0,
                endRadius: 168
            )
            .clipShape(shape)
            shape.strokeBorder(
                LinearGradient(
                    colors: [.white, .white.opacity(0.05), .white.opacity(0.48)],
                    startPoint: .top, endPoint: .bottom), lineWidth: 2.4)
            TranslateMark().scaleEffect(small ? 1.05 : 0.93).offset(y: -1)
        }
        .frame(width: 172, height: 172)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.18), radius: 2.8, y: 2)
        .frame(width: 204, height: 204)
    }
}

@main
struct IconBuilder {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        for base in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let image = ImageRenderer(content: IconArtwork(small: base < 64))
                image.scale = CGFloat(base * scale) / 204
                guard let cg = image.cgImage,
                    let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
                try data.write(to: output.appendingPathComponent(name))
            }
        }
    }
}
