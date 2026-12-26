import SwiftUI

// The window blends with the desktop via AppKit. Controls sample that
// background with native SwiftUI glass, or a thin material on older systems.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive: Bool
    var clear: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    @ViewBuilder func body(content: Content) -> some View {
        if solid {
            content.background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.16), lineWidth: 1).allowsHitTesting(false))
        } else if #available(macOS 26.0, *) {
            content.glassEffect((clear ? Glass.clear : Glass.regular).interactive(interactive), in: shape)
        } else {
            content.background(clear ? Material.ultraThin : Material.thin, in: shape)
                .overlay(
                    shape.strokeBorder(.white.opacity(scheme == .dark ? 0.16 : 0.66), lineWidth: 0.85)
                        .allowsHitTesting(false))
        }
    }
}
extension View {
    func liquid<S: InsettableShape>(_ shape: S, interactive: Bool = false, clear: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive, clear: clear))
    }
}
struct InkButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        return configuration.label
            .foregroundStyle(dark ? Color.black : Color.white)
            .background((dark ? Color.white : Color.black).opacity(enabled ? 0.92 : 0.26), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(enabled ? 0.14 : 0.05), lineWidth: 0.75))
            .opacity(configuration.isPressed ? 0.76 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: enabled)
    }
}
struct QuietButton: ButtonStyle {
    var outlined = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Highlight(
            label: configuration.label, pressed: configuration.isPressed, outlined: outlined, enabled: enabled
        )
    }
    private struct Highlight<Label: View>: View {
        let label: Label
        let pressed: Bool
        let outlined: Bool
        let enabled: Bool
        @State private var over = false
        var body: some View {
            label.contentShape(Capsule())
                .background(
                    Color.primary.opacity(pressed ? 0.14 : (over && enabled ? 0.075 : 0)), in: Capsule()
                )
                .overlay {
                    if outlined {
                        Capsule().strokeBorder(.primary.opacity(0.15), lineWidth: 0.85).allowsHitTesting(
                            false)
                    }
                }
                .opacity(enabled ? 1 : 0.4)
                .onHover { over = $0 }
                .animation(.easeOut(duration: 0.14), value: over)
        }
    }
}

struct GlyphButton: View {
    let system: String
    let label: String
    var width: CGFloat = 30
    var size: CGFloat = 14
    var outlined = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: system).font(.system(size: size, weight: .medium))
                .frame(width: width, height: width)
        }.buttonStyle(QuietButton(outlined: outlined)).accessibilityLabel(label).help(label)
    }
}

struct LanguageChoice: View {
    let target: Target
    var compact = false
    let select: (Target) -> Void
    @State private var over = false
    var body: some View {
        Menu {
            ForEach(Target.allCases) { value in
                Button {
                    if value != target { select(value) }
                } label: {
                    if value == target {
                        Label(value.rawValue, systemImage: "checkmark")
                    } else {
                        Text(value.rawValue)
                    }
                }
                if value == .auto { Divider() }
            }
        } label: {
            HStack(spacing: 6) {
                if !compact {
                    Image(systemName: target == .auto ? "arrow.left.arrow.right" : "globe")
                        .font(.system(size: 13, weight: .medium))
                }
                Text(target.rawValue).font(.system(size: compact ? 13 : 14, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(
                    .secondary)
            }.padding(.horizontal, compact ? 8 : 11).frame(height: compact ? 30 : 34)
                .contentShape(Capsule())
                .background(.primary.opacity(over ? 0.075 : 0), in: Capsule())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .tint(.primary).foregroundStyle(.primary)
            .onHover { over = $0 }
            .help("翻译方向").accessibilityLabel("翻译方向，\(target.rawValue)")
    }
}

// Thin, softly colored reflections that sit over behind-window blur.
struct WindowReflection: View {
    let appearance: Appearance
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        let dark = scheme == .dark
        ZStack {
            if solid {
                Color(nsColor: .windowBackgroundColor)
            } else {
                appearance.tint(dark: dark, field: false)
                LinearGradient(
                    colors: [
                        .white.opacity(dark ? 0.032 : 0.15), .clear, .black.opacity(dark ? 0.07 : 0.016),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(
                    colors: [Color(red: 0.40, green: 0.73, blue: 0.98).opacity(dark ? 0.09 : 0.11), .clear],
                    center: UnitPoint(x: 0.04, y: 0.80), startRadius: 5, endRadius: 344)
                RadialGradient(
                    colors: [Color(red: 0.64, green: 0.52, blue: 0.96).opacity(dark ? 0.07 : 0.085), .clear],
                    center: UnitPoint(x: 0.99, y: 0.13), startRadius: 0, endRadius: 315)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(dark ? 0.2 : 0.63), .clear,
                            .white.opacity(dark ? 0.15 : 0.37),
                        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}
