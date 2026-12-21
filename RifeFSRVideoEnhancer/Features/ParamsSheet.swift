import SwiftUI

struct ParamsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var clip: QueueTask?

    @State private var options: TaskOptions
    @State private var maxEdgeProxy: Int

    init(clip: QueueTask?) {
        self.clip = clip
        let stored = UserDefaults.standard.data(forKey: "ff.lastOptions")
            .flatMap { try? JSONDecoder().decode(TaskOptions.self, from: $0) }
        let initial = clip?.options ?? stored ?? TaskOptions()
        _options = State(initialValue: initial)
        _maxEdgeProxy = State(initialValue: initial.maxEdge ?? 0)
    }

    private var sourceFPS: Double { clip?.fps ?? 30 }
    private var sourceWidth: Int { clip?.width ?? 1920 }
    private var sourceHeight: Int { clip?.height ?? 1080 }

    private var estimate: OutputEstimate {
        Estimator.output(
            options: options,
            width: sourceWidth,
            height: sourceHeight,
            fps: sourceFPS,
            duration: clip?.effectiveDuration ?? 30
        )
    }

    private var rifeItems: [Int] { [0, 60, 120] }
    private var rifeProxy: Binding<Int> {
        Binding(
            get: { options.rifeTargetFPS ?? 0 },
            set: { options.rifeTargetFPS = $0 == 0 ? nil : $0 }
        )
    }

    private var scaleItems: [Double] { [1.5, 2.0] }

    var body: some View {
        NavigationView {
            ZStack {
                ScreenBackground()
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        rifeCard
                        upscaleCard
                        bitrateCard
                        limitCard
                        experimentalCard
                        previewCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("处理参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let data = try? JSONEncoder().encode(options) {
                            UserDefaults.standard.set(data, forKey: "ff.lastOptions")
                        }
                        store.applyOptions(options)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 补帧

    private var rifeCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "补帧", caption: "RIFE 4.7 逐帧插值，源片 \(Fmt.fps(sourceFPS))fps")

                SegmentBar(items: rifeItems, title: { $0 == 0 ? "关闭" : "\($0)fps" }, selection: rifeProxy)

                if let target = options.rifeTargetFPS {
                    let mult = Int((Double(target) / max(sourceFPS, 1)).rounded())
                    Text(mult <= 1
                         ? "源片已经是 \(Fmt.fps(sourceFPS))fps，选这一档等于不补帧。"
                         : "按 \(max(mult, 1)) 倍插值，输出 \(Fmt.fps(min(Double(target), 120)))fps。")
                        .font(TypeScale.caption)
                        .foregroundColor(mult <= 1 ? Ink.amber : Ink.tertiary)
                } else {
                    Text("不补帧，只做超分或纯重编码。")
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                }
            }
        }
    }

    // MARK: - 超分

    private var upscaleCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "超分", caption: options.superRes.detail)

                SegmentBar(
                    items: SuperResChoice.allCases,
                    title: { $0.title },
                    selection: Binding(
                        get: { options.superRes },
                        set: { options.superRes = $0 }
                    )
                )

                if options.superRes != .off {
                    HStack(spacing: 8) {
                        ForEach(scaleItems, id: \.self) { item in
                            let on = abs(options.upscaleFactor - item) < 0.01
                            Button {
                                options.upscaleFactor = item
                            } label: {
                                Text(item == 1.5 ? "1.5x" : "2.0x")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(on ? .white : Ink.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(on ? AnyShapeStyle(Ink.brandFlat) : AnyShapeStyle(Ink.violet.opacity(0.10)))
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if options.superRes == .metal && !MetalEnhancerContext.isMetalFXSupportedOnDevice {
                        Text("这台设备的 GPU 不支持 MetalFX，会自动回落到 FSR1。")
                            .font(TypeScale.caption)
                            .foregroundColor(Ink.amber)
                    } else {
                        Text(options.superRes == .metal
                             ? "MetalFX 更快，锐度略硬；边缘细节建议还是 FSR1。"
                             : "FSR1 通用性最好，边缘重建质量更稳。")
                            .font(TypeScale.caption)
                            .foregroundColor(Ink.tertiary)
                    }
                }
            }
        }
    }

    // MARK: - 码率

    private var bitrateCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "码率", caption: options.bitrate.hint)
                SegmentBar(
                    items: BitrateQuality.allCases,
                    title: { $0.title },
                    selection: Binding(
                        get: { options.bitrate },
                        set: { options.bitrate = $0 }
                    )
                )
                Text("码率太低时，最先崩的是色度。大色块、渐变天空建议直接「高码率」。")
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.tertiary)
            }
        }
    }

    // MARK: - 分辨率上限

    private var limitCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "输出长边上限", caption: "防止 2x 之后超出硬件编码器")
                SegmentBar(
                    items: [0, 1920, 2560, 3840],
                    title: { value in
                        switch value {
                        case 1920: return "1080p"
                        case 2560: return "2K"
                        case 3840: return "4K"
                        default: return "原始"
                        }
                    },
                    selection: Binding(
                        get: { maxEdgeProxy },
                        set: { value in
                            maxEdgeProxy = value
                            options.maxEdge = value == 0 ? nil : value
                        }
                    )
                )
                Text("只有超分后的尺寸超过上限才会退档：先退到 1.5x，再放不下就不超分。")
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.tertiary)
            }
        }
    }

    // MARK: - 实验

    private var experimentalCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "还没开放", caption: "v0.2 再上，这里先占位不装样子")
                InfoRow(icon: "square.stack.3d.down.right", title: "10-bit 输出", subtitle: "需要换 HEVC Main10 编码链", tint: Ink.tertiary, value: "计划中")
                InfoRow(icon: "paintpalette", title: "P3 / 2020 母版输出", subtitle: "交付级色域元数据", tint: Ink.tertiary, value: "计划中")
                InfoRow(icon: "film", title: "ProRes 中间片", subtitle: "剪辑用无损导出", tint: Ink.tertiary, value: "计划中")
            }
        }
    }

    // MARK: - 预览

    private var previewCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "换算结果")
                HStack(spacing: 8) {
                    StatTile(label: "尺寸", value: Fmt.dims(estimate.width, estimate.height), unit: nil, tint: Ink.violet)
                    StatTile(label: "帧率", value: Fmt.fps(estimate.fps), unit: "fps", tint: Ink.blue)
                    StatTile(label: "体积", value: Fmt.size(estimate.bytes), unit: nil, tint: Ink.mint)
                }
                if estimate.upscaleDisabled {
                    Text("按当前上限，超分放不下，会被自动关掉。")
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.amber)
                }
            }
        }
    }
}
