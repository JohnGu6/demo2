import SwiftUI

struct ImportSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: QueueTask
    @State private var startNow = true

    init(task: QueueTask) {
        _draft = State(initialValue: task)
    }

    private var estimate: OutputEstimate {
        Estimator.output(
            options: draft.options,
            width: draft.width,
            height: draft.height,
            fps: draft.fps,
            duration: draft.effectiveDuration
        )
    }

    private var duration: Double { max(draft.durationSeconds, 0.6) }

    var body: some View {
        NavigationView {
            ZStack {
                ScreenBackground()
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        headCard
                        trimCard
                        estimateCard
                        actionArea
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("确认素材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        store.cancelImport()
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 头部

    private var headCard: some View {
        GlassCard(radius: 24, padding: 14) {
            VStack(spacing: 12) {
                HStack(spacing: 13) {
                    Thumb(image: store.thumbs[draft.id], width: 72, height: 72, radius: 16)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(draft.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Ink.primary)
                            .lineLimit(2)
                        Text(draft.specText)
                            .font(TypeScale.mono)
                            .foregroundColor(Ink.secondary)
                        HStack(spacing: 6) {
                            TagPill(text: draft.hasAudio ? "含音轨" : "无音轨", tint: Ink.mint)
                            TagPill(text: draft.options.summary, tint: Ink.violet)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - 裁剪

    private var trimCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "裁剪区间",
                    caption: "只处理选中的这一段，画质不二次损失",
                    actionTitle: "整段",
                    action: {
                        draft.trimStart = 0
                        draft.trimEnd = draft.durationSeconds
                    }
                )

                HStack {
                    Text("起点 \(Fmt.duration(draft.trimStart))")
                    Spacer()
                    Text("终点 \(Fmt.duration(draft.trimEnd))")
                }
                .font(TypeScale.mono)
                .foregroundColor(Ink.secondary)

                Slider(
                    value: Binding(
                        get: { draft.trimStart },
                        set: { draft.trimStart = min($0, max(0, draft.trimEnd - 0.5)) }
                    ),
                    in: 0...max(0.1, duration - 0.5)
                )
                .tint(Ink.violet)

                Slider(
                    value: Binding(
                        get: { draft.trimEnd },
                        set: { draft.trimEnd = max($0, min(duration, draft.trimStart + 0.5)) }
                    ),
                    in: 0.5...duration
                )
                .tint(Ink.blue)

                Text("当前选中 \(Fmt.duration(draft.effectiveDuration))")
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.tertiary)
            }
        }
    }

    // MARK: - 预估

    private var estimateCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "将输出", caption: draft.options.summary)
                HStack(spacing: 8) {
                    StatTile(label: "尺寸", value: Fmt.dims(estimate.width, estimate.height), unit: nil, tint: Ink.violet)
                    StatTile(label: "帧率", value: Fmt.fps(estimate.fps), unit: "fps", tint: Ink.blue)
                    StatTile(label: "体积", value: Fmt.size(estimate.bytes), unit: nil, tint: Ink.mint)
                }
            }
        }
    }

    // MARK: - 操作

    private var actionArea: some View {
        VStack(spacing: 9) {
            PrimaryButton(title: "开始处理", subtitle: "跑完自动存相册", icon: "bolt.fill") {
                store.tap()
                store.commitImport(draft, startNow: true)
            }
            Button {
                store.tap()
                store.commitImport(draft, startNow: false)
                store.banner = "已加入队列"
            } label: {
                Text("只加入队列")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Ink.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
        }
    }
}
