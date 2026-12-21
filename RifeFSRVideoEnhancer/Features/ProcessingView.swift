import SwiftUI

struct ProcessingView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var percent: Int {
        Int(((store.progress?.fractionCompleted ?? 0) * 100).rounded())
    }

    private var remainingText: String {
        guard let progress = store.progress,
              progress.fractionCompleted > 0.01,
              progress.currentProcessingFPS > 0.5 else {
            return "估算中"
        }
        let left = Double(progress.estimatedTotalOutputFrames - progress.processedOutputFrames)
        let seconds = max(0, left / progress.currentProcessingFPS)
        return "约 \(Fmt.duration(seconds))"
    }

    var body: some View {
        ZStack {
            ScreenBackground()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let task = store.activeTask, let progress = store.progress {
                        runningCard(task: task, progress: progress)
                    } else {
                        finishedCard
                    }
                    queueHint
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
        }
    }

    // MARK: - 处理中

    private func runningCard(task: QueueTask, progress: ProcessingProgress) -> some View {
        GlassCard(radius: 28, padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("处理中")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Ink.violet)
                        Text(task.name)
                            .font(TypeScale.title)
                            .foregroundColor(Ink.primary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text("\(percent)%")
                        .font(.system(size: 34, weight: .bold).monospacedDigit())
                        .foregroundColor(Ink.primary)
                }

                ProgressBar(value: progress.fractionCompleted, height: 10)

                Text(progress.stageDescription)
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.secondary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    StatTile(
                        label: "已写帧",
                        value: "\(progress.processedOutputFrames)",
                        unit: "/ \(progress.estimatedTotalOutputFrames)",
                        tint: Ink.violet
                    )
                    StatTile(
                        label: "速度",
                        value: String(format: "%.1f", progress.currentProcessingFPS),
                        unit: "fps",
                        tint: Ink.blue
                    )
                    StatTile(label: "剩余", value: remainingText, unit: nil, tint: Ink.mint)
                }

                HStack(spacing: 10) {
                    Button {
                        store.pauseQueue()
                        dismiss()
                        store.banner = "已暂停，回队列可以继续"
                    } label: {
                        Text("暂停")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Ink.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Ink.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.cancelActiveAndStop()
                        dismiss()
                    } label: {
                        Text("停止")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Ink.rose)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Ink.rose.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 结束

    private var finishedCard: some View {
        GlassCard(radius: 28, padding: 24) {
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(Ink.mint.opacity(0.14)).frame(width: 74, height: 74)
                    Image(systemName: "checkmark")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(Ink.mint)
                }
                Text(store.isRunning ? "正在切换下一条…" : "这一轮跑完了")
                    .font(TypeScale.title)
                    .foregroundColor(Ink.primary)
                if let record = store.history.first {
                    Text("\(record.name) · \(record.specText)")
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                        .multilineTextAlignment(.center)
                }
                PrimaryButton(title: "看看成品", subtitle: "去「历史」里取，已存相册", icon: "square.and.arrow.up") {
                    dismiss()
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var queueHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundColor(Ink.amber)
            Text(store.isRunning
                 ? "队列里还有 \(store.waitingCount) 条。iOS 允许后台跑一会儿，锁屏久了会被系统挂起，建议插着电亮屏跑。"
                 : "处理时保持屏幕常亮已开启，可以在「设置」关掉。")
                .font(TypeScale.caption)
                .foregroundColor(Ink.tertiary)
        }
        .padding(.horizontal, 4)
    }
}
