import AppKit
import SwiftUI

enum OutlineColor: String, CaseIterable, Identifiable {
    case borderless, ink, snow, sky, iris, mint, amber
    var id: String { rawValue }
    var title: String {
        switch self {
        case .borderless: return "无边框"
        case .ink: return "黑色"
        case .snow: return "白色"
        case .sky: return "晴空蓝"
        case .iris: return "鸢尾紫"
        case .mint: return "薄荷绿"
        case .amber: return "琥珀橙"
        }
    }
    var color: NSColor {
        switch self {
        case .borderless: return .clear
        case .ink: return NSColor(white: 0.065, alpha: 1)
        case .snow: return .white
        case .sky: return NSColor(srgbRed: 0.22, green: 0.64, blue: 1, alpha: 1)
        case .iris: return NSColor(srgbRed: 0.56, green: 0.48, blue: 0.98, alpha: 1)
        case .mint: return NSColor(srgbRed: 0.06, green: 0.73, blue: 0.64, alpha: 1)
        case .amber: return NSColor(srgbRed: 0.97, green: 0.61, blue: 0.16, alpha: 1)
        }
    }
}

struct Appearance: Equatable {
    static let standard = Appearance()
    var transparency: Double = 0.65
    var outline: OutlineColor = .borderless
    static func load(from store: UserDefaults = .standard) -> Appearance {
        let level = store.object(forKey: "glassTransparency") as? Double ?? standard.transparency
        let color = OutlineColor(rawValue: store.string(forKey: "captureBorder") ?? "") ?? .borderless
        return Appearance(transparency: min(max(0, level), 1), outline: color)
    }
    func save(to store: UserDefaults = .standard) {
        store.set(transparency, forKey: "glassTransparency")
        store.set(outline.rawValue, forKey: "captureBorder")
    }
    // Keep the native blur behind text, even at the clearest setting.
    var backdropAlpha: CGFloat { 1 - max(0, transparency - 0.42) * 0.33 }
    func tint(dark: Bool, field: Bool) -> Color {
        let remaining = 1 - transparency
        if field {
            let strength = 0.045 + 0.92 * pow(remaining, 1.45)
            return (dark ? Color(white: 0.13) : Color.white).opacity(strength)
        }
        return (dark ? Color(white: 0.085) : Color(white: 0.985))
            .opacity(0.92 * remaining * remaining)
    }
}

struct AppearanceControls: View {
    @Binding var appearance: Appearance
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 15) {
                Text("玻璃透明度").fontWeight(.medium)
                Slider(value: $appearance.transparency, in: 0...1, step: 0.05)
                    .labelsHidden()
                    .accessibilityLabel("玻璃透明度")
                    .disabled(solid)
                Text(appearance.transparency, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
            if solid {
                Text("系统已开启「降低透明度」，玻璃效果已暂停。").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 9) {
                Text("截图边框").fontWeight(.medium).frame(width: 70, alignment: .leading)
                ForEach(OutlineColor.allCases) { value in
                    let selected = appearance.outline == value
                    Button {
                        appearance.outline = value
                    } label: {
                        if value == .borderless {
                            Text(value.title).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(
                                    selected ? Color(nsColor: .windowBackgroundColor) : Color.primary
                                )
                                .padding(.horizontal, 11).frame(height: 26)
                                .background(
                                    selected ? Color.primary : Color.primary.opacity(0.055), in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(.primary.opacity(0.09)))
                        } else {
                            let color = Color(nsColor: value.color)
                            ZStack {
                                Circle().fill(color)
                                    .overlay(Circle().strokeBorder(.primary.opacity(0.17), lineWidth: 0.85))
                                    .frame(width: 18, height: 18)
                                if selected {
                                    Circle().strokeBorder(
                                        value == .snow || value == .ink ? Color.primary : color,
                                        lineWidth: 1.55)
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(value == .snow ? Color.black : Color.white)
                                }
                            }.frame(width: 24, height: 24).contentShape(Circle())
                        }
                    }.buttonStyle(.plain)
                        .accessibilityLabel(value.title).accessibilityAddTraits(selected ? .isSelected : [])
                        .help(value.title)
                }
                Spacer(minLength: 0)
                Button {
                    appearance = .standard
                } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .disabled(appearance == .standard).accessibilityLabel("恢复默认")
                .help("恢复默认透明度和截图边框")
            }
        }.font(.system(size: 13))
    }
}

struct CapturePreview: View {
    let style: OutlineColor
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.78, green: 0.91, blue: 0.94), Color(red: 0.62, green: 0.68, blue: 0.88),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 5) {
                Text("截图翻译").font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 10).frame(height: 21)
                    .background(.white.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(.black.opacity(0.12), lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.10), radius: 4, y: 1)
                Text("Translate right where you read.")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .padding(.horizontal, 16).frame(height: 37)
                    .background(.white.opacity(0.91), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                            Color(nsColor: style.color), lineWidth: 1.3)
                    )
                    .shadow(color: .black.opacity(0.13), radius: 6, y: 2)
            }.foregroundStyle(Color(white: 0.14))
        }.frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
    }
}
