import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var d: Desk
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @FocusState private var focused: Bool
    @State private var dropping = false
    @State private var inputHeight: CGFloat = ComposerSize.editorMin
    @State private var answerHeight: CGFloat = 28
    @State private var copied = false
    @State private var moreBelow = false
    private var layout: ComposerSize {
        let bottom: CGFloat
        if d.busy {
            bottom = 90
        } else if !d.error.isEmpty {
            bottom = 116
        } else if !d.output.isEmpty {
            bottom = max(90, answerHeight + 60)
        } else {
            bottom = 0
        }
        return ComposerSize(editor: inputHeight, answer: bottom)
    }

    var body: some View {
        GeometryReader { proxy in
            let sizing = layout
            VStack(spacing: 0) {
                composer(height: sizing.editorHeight(in: proxy.size.height))
                if sizing.answer > 0 {
                    answer
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, ComposerSize.inset)
            .padding(.top, ComposerSize.top)
            .padding(.bottom, ComposerSize.inset)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .onChange(of: scheme) { _, _ in
                // AppKit updates the toolbar's safe area during the appearance change.
                DispatchQueue.main.async { d.fitContent(sizing) }
            }
            .task(id: sizing) {
                await Task.yield()
                if !Task.isCancelled { d.fitContent(sizing) }
            }
        }
        .background { SystemLanguageHost(bridge: d.local) }
        .background { WindowReflection(appearance: d.appearance).ignoresSafeArea() }
        .onChange(of: solid) { _, _ in d.refreshGlass() }
        .overlay(alignment: .top) {
            if !d.hint.isEmpty {
                Text(d.hint).font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 16).padding(.vertical, 9).liquid(Capsule()).padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .onTapGesture { d.hint = "" }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: d.hint)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(.primary.opacity(0.4), style: StrokeStyle(lineWidth: 1.6, dash: [6, 4]))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $dropping, perform: d.dropPhoto)
        .sheet(
            isPresented: $d.showSettings,
            onDismiss: {
                d.appearance = .load()
                if let shot = d.shot, shot.panel.isVisible == false {
                    shot.restoreAfterSettings()
                } else {
                    focused = true
                }
            }
        ) { KeySheet(d: d) }
        .onAppear { focused = true }
        .onChange(of: d.focusToken) { _, _ in focused = true }
        .onChange(of: d.output) { _, value in
            copied = false
            moreBelow = false
            if value.isEmpty { answerHeight = 28 }
        }
    }

    private func composer(height: CGFloat) -> some View {
        let panel = RoundedRectangle(cornerRadius: 27, style: .continuous)
        return VStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                if d.input.isEmpty {
                    Text("输入文字或粘贴图片")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.top, 1)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $d.input)
                    .accessibilityLabel("原文")
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($focused)
                    .tint(.primary)
                    .background {
                        Text(d.input.isEmpty ? " " : d.input + " ")
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 5)
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { value in
                                inputHeight = max(ComposerSize.editorMin, ceil(value) + 7)
                            }
                            .hidden().accessibilityHidden(true)
                    }
            }
            .font(.system(size: 17))
            .lineSpacing(5)
            .frame(height: height)
            .padding(.horizontal, 7)
            HStack(spacing: 7) {
                addMenu
                service
                Spacer(minLength: 3)
                if d.input.count > 7200 {
                    Text("\(d.input.count)/8000").font(.system(size: 11).monospacedDigit()).lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(d.input.count > 8000 ? Color.red : Color.secondary)
                }
                LanguageChoice(target: d.target) { d.target = $0 }
                Button {
                    if d.busy { d.resetOutput() } else { d.translate() }
                } label: {
                    Image(systemName: d.busy ? "stop.fill" : "arrow.up")
                        .font(.system(size: d.busy ? 13 : 19, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(InkButton())
                .disabled(d.input.cleaned.isEmpty)
                .accessibilityLabel(d.busy ? "停止" : "翻译")
                .help(d.busy ? "停止翻译  ⌘↩" : "回车翻译，⇧↩ 换行")
            }
        }
        .padding(.horizontal, 13).padding(.top, 18).padding(.bottom, 12)
        .background(d.appearance.tint(dark: scheme == .dark, field: true), in: panel)
        .liquid(panel, clear: true)
        .overlay {
            panel.strokeBorder(
                LinearGradient(
                    colors: [
                        .white.opacity(scheme == .dark ? 0.30 : 0.80), .clear,
                        .white.opacity(scheme == .dark ? 0.12 : 0.40),
                    ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1
            ).allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.09 : 0.04), radius: 9, y: 4)
    }

    private var service: some View {
        Menu {
            ForEach(Provider.allCases) { provider in
                Button {
                    d.choose(provider)
                } label: {
                    if provider == d.preferences.provider {
                        Label(provider.title, systemImage: "checkmark")
                    } else {
                        Text(provider.title)
                    }
                }
            }
            Divider()
            Button("管理服务…") { d.settings() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: d.preferences.provider == .apple ? "apple.logo" : "globe")
                Text(d.preferences.provider.title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 5).frame(height: 30).contentShape(Capsule())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel("翻译服务，" + d.preferences.provider.title)
            .help("切换服务，按回车重新翻译")
    }
    private var addMenu: some View {
        Menu {
            Button {
                d.capture()
            } label: {
                Label(
                    TranslationShortcut.capture.title + "    " + TranslationShortcut.capture.keys,
                    systemImage: "viewfinder")
            }
            Button {
                d.extractText()
            } label: {
                Label("截图取字", systemImage: "text.viewfinder")
            }
            Button {
                d.importPhoto()
            } label: {
                Label("导入图片…", systemImage: "photo")
            }
            .keyboardShortcut("o", modifiers: .command)
            Button {
                d.pasteImage()
            } label: {
                Label("粘贴图片", systemImage: "doc.on.clipboard")
            }
            Divider()
            Button {
                d.pasteText()
            } label: {
                Label("粘贴文字", systemImage: "text.alignleft")
            }
        } label: {
            Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.85))
                .contentShape(Circle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize().tint(.primary)
            .accessibilityLabel("添加内容").help("截图、导入或粘贴")
    }

    @ViewBuilder private var answer: some View {
        if d.busy {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text("翻译中…").font(.system(size: 15)).foregroundStyle(.secondary)
            }.padding(.horizontal, 25).padding(.top, 21)
        } else if !d.error.isEmpty {
            VStack(spacing: 13) {
                Text(d.error).font(.system(size: 15)).multilineTextAlignment(.center).textSelection(.enabled)
                HStack(spacing: 15) {
                    Button("设置") { d.settings() }
                    Button("重试") { d.translate() }
                }.controlSize(.large)
            }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    Text(d.output)
                        .font(.system(size: 18))
                        .lineSpacing(6)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { value in
                            answerHeight = ceil(value) + 4
                        }
                }
                .frame(maxHeight: answerHeight)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.visibleRect.maxY < geometry.contentSize.height - 2
                } action: { _, show in
                    moreBelow = show
                }
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        if moreBelow {
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                .frame(height: 12)
                        }
                    }
                }
                .scrollIndicators(.never)
                .id(d.answerID)
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    GlyphButton(system: copied ? "checkmark" : "doc.on.doc", label: "复制译文") {
                        copyText(d.output)
                        copied = true
                    }
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if !Task.isCancelled { copied = false }
                    }
                    GlyphButton(system: "doc.on.clipboard", label: "复制双语") {
                        copyText(d.input + "\n\n" + d.output)
                        d.note("已复制双语")
                    }
                    GlyphButton(system: "arrow.turn.down.left", label: "用作原文") { d.useTranslation() }
                    GlyphButton(system: "arrow.clockwise", label: "重新翻译") { d.translate() }
                }.foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 21)
            .padding(.top, 20)
            .padding(.bottom, 2)
        }
    }
}
