import SwiftUI

struct Bar: View {
    @ObservedObject var shot: Shot
    @ObservedObject var desk: Desk
    @Environment(\.colorScheme) private var scheme
    @Namespace private var animation
    var body: some View {
        VStack(spacing: 0) {
            if !shot.failure.isEmpty {
                HStack(spacing: 7) {
                    if shot.stoppedByUser {
                        Image(systemName: "stop.circle").foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    }
                    Text(shot.failure).font(.system(size: 12)).lineLimit(2).help(shot.failure)
                    Spacer(minLength: 3)
                    Button(shot.retryLabel) { shot.retry() }.disabled(shot.active)
                        .foregroundStyle(Color.accentColor)
                        .help(shot.useWholeRetry ? "用已识别的文字重新请求完整译文，可能产生费用。" : "重试当前步骤")
                    GlyphButton(system: "xmark", label: "关闭提示", width: 22, size: 10) {
                        shot.failure = ""
                        shot.positionBar()
                    }
                }.padding(.horizontal, 15).frame(height: 44)
            } else if shot.offersRepair {
                HStack(spacing: 7) {
                    Image(systemName: "character.bubble").foregroundStyle(.secondary)
                    Text("有 \(shot.untranslated.count) 段仍是英文")
                    Spacer()
                    Button("补译") { shot.process(repair: true) }
                        .foregroundStyle(Color.accentColor)
                        .help("仅重新翻译这些段落。使用云端服务可能产生费用。")
                    GlyphButton(system: "xmark", label: "忽略提示", width: 22, size: 10) {
                        shot.dismissRepair()
                    }
                }.padding(.horizontal, 15).frame(height: 44)
            }
            HStack(spacing: 6) {
                if shot.active {
                    ProgressView().controlSize(.small).padding(.leading, 8)
                    Text(shot.progress).lineLimit(1).layoutPriority(1)
                    if shot.canStop, let start = shot.translationStart {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let elapsed = Int(ProcessInfo.processInfo.systemUptime - start)
                            if elapsed >= 3 {
                                Text("\(elapsed) 秒").font(.system(size: 11)).monospacedDigit()
                                    .foregroundStyle(.secondary).fixedSize()
                            }
                        }.fixedSize()
                        GlyphButton(system: "stop.circle", label: "停止翻译，保留原文", width: 25, size: 16) {
                            shot.stopTranslation()
                        }
                    }
                } else if shot.textOnly && !shot.blocks.isEmpty {
                    Button {
                        shot.translateExtraction()
                    } label: {
                        Label("翻译", systemImage: "character.bubble").padding(.horizontal, 13).frame(
                            height: 30)
                    }.buttonStyle(InkButton()).help("使用 " + desk.preferences.provider.title + " 翻译")
                } else if shot.needsKey {
                    Button("设置翻译服务") { shot.configure() }
                        .fontWeight(.semibold).padding(.leading, 9)
                } else if shot.hasResult {
                    HStack(spacing: 0) {
                        mode("原图", true)
                        mode("译图", false)
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .help("按住空格查看原图")
                    LanguageChoice(target: shot.target, compact: true) {
                        shot.target = $0
                        shot.process()
                    }
                } else if !shot.blocks.isEmpty && shot.failure.isEmpty {
                    Button("翻译") { shot.translateExtraction() }.padding(.leading, 9)
                } else if shot.failure.isEmpty {
                    Button("重新识别") { shot.process(recognize: true) }.padding(.leading, 9)
                }
                Spacer(minLength: 1)
                if !shot.feedback.isEmpty {
                    Label(shot.feedback, systemImage: "checkmark").lineLimit(1)
                } else if !shot.blocks.isEmpty {
                    let source = shot.showingOriginal
                    Button {
                        shot.copy(!source)
                    } label: {
                        Label(source ? "复制原文" : "复制译文", systemImage: "doc.on.doc")
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 9).frame(height: 31)
                    }.buttonStyle(QuietButton()).fixedSize().help(source ? "复制识别的文字  ⌘C" : "复制全部译文  ⌘C")
                }
                more
                Divider().frame(height: 16).padding(.horizontal, 2)
                GlyphButton(system: "xmark", label: "关闭  Esc", width: 30, size: 13) { shot.close() }
            }
            .padding(.horizontal, 10).frame(height: 46)
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(.plain)
        .foregroundStyle(.primary.opacity(0.84))
        .background { SystemLanguageHost(bridge: shot.local) }
        .background {
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            shape.fill(.ultraThinMaterial)
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: scheme == .dark
                                ? [.black.opacity(0.4), .black.opacity(0.26)]
                                : [
                                    .white.opacity(0.94 - desk.appearance.transparency * 0.23),
                                    .white.opacity(0.80 - desk.appearance.transparency * 0.32),
                                ],
                            startPoint: .top, endPoint: .bottom))
                )
                .overlay(
                    shape.strokeBorder(
                        scheme == .dark ? .white.opacity(0.18) : .black.opacity(0.13), lineWidth: 0.75)
                )
                .overlay(
                    shape.inset(by: 0.8).strokeBorder(
                        .white.opacity(scheme == .dark ? 0.09 : 0.78), lineWidth: 0.9))
        }
        .padding(3)
    }

    private var more: some View {
        Menu {
            if !shot.blocks.isEmpty { Button("复制原文") { shot.copy(false) } }
            if shot.hasResult {
                Button("复制双语") { shot.copyPairs() }
                Button("复制译图") { shot.copyPicture() }
                Button("保存译图…") { shot.save() }
            }
            Divider()
            if shot.canUseApple {
                Button("本次用 Apple 翻译…") { shot.useAppleOnce() }
                    .help("停止当前请求，使用已识别的原文。首次使用可能需要下载语言包。")
                if desk.preferences.provider == .deepseek {
                    Button("查看 DeepSeek 服务状态…") {
                        if let url = URL(string: "https://status.deepseek.com/") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Divider()
            }
            if !shot.textOnly {
                Button("重新翻译") { shot.process(recognize: shot.blocks.isEmpty) }.disabled(
                    shot.active || shot.needsKey)
            }
            Button("本机重识别") { shot.process(recognize: true, retryAccurate: true) }
                .disabled(shot.active)
            if !shot.textOnly && desk.preferences.provider == .deepseek {
                Button("云端重识别…") { shot.confirmCloud() }.disabled(shot.active)
            }
            Divider()
            Button("重新截图") {
                shot.close()
                Desk.shared.beginCapture(ocrOnly: shot.textOnly)
            }
            if !shot.active, !shot.timings.rows.isEmpty {
                Menu("本次耗时") {
                    ForEach(shot.timings.rows, id: \.self) { row in Text(row) }
                }
            }
            Button("设置…") { shot.configure() }.disabled(shot.active)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).frame(
                width: 29, height: 29)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().tint(.primary)
            .accessibilityLabel("更多操作").help("更多操作")
    }
    private func mode(_ title: String, _ mode: Bool) -> some View {
        let active = shot.showingOriginal == mode
        return Button {
            shot.peek(mode)
        } label: {
            Text(title).frame(width: 49, height: 27)
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .background {
                    if active {
                        Capsule().fill(Color.white.opacity(scheme == .dark ? 0.19 : 0.9))
                            .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                            .matchedGeometryEffect(id: "mode", in: animation)
                    }
                }
                .contentShape(Capsule())
        }.accessibilityAddTraits(active ? [.isSelected] : [])
            .animation(.easeOut(duration: 0.14), value: active)
    }
}

struct Pair: View {
    let block: Block
    @State private var copied = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                line("原文", block.text)
                if !block.translation.isEmpty {
                    Divider().opacity(0.55)
                    line("译文", block.translation)
                }
            }.padding(18)
        }.scrollIndicators(.hidden)
            .frame(
                width: 358,
                height: min(
                    390,
                    CGFloat(block.text.count + block.translation.count) / 19 * 21
                        + (block.translation.isEmpty ? 105 : 172)))
    }
    func line(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).fontWeight(.medium)
                Spacer()
                GlyphButton(
                    system: copied == label ? "checkmark" : "doc.on.doc", label: "复制\(label)", width: 24,
                    size: 13
                ) {
                    copyText(text)
                    copied = label
                }
            }.font(.system(size: 12)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 15)).lineSpacing(4).textSelection(.enabled).fixedSize(
                horizontal: false, vertical: true)
        }
    }
}
