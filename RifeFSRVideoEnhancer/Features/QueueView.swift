import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var store: AppStore

    private var pending: [QueueTask] { store.queueTasks.filter { $0.state != .done } }
    private var finished: [QueueTask] { store.queueTasks.filter { $0.state == .done } }

    var body: some View {
        Screen(
            title: "队列",
            subtitle: subtitle,
            trailing: AnyView(
                HStack(spacing: 6) {
                    if store.isRunning {
                        Button {
                            store.pauseQueue()
                        } label: {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Ink.amber)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Ink.amber.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            store.startQueue()
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Ink.violet)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Ink.violet.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.waitingCount == 0)
                    }
                }
            )
        ) {
            if store.queueTasks.isEmpty {
                GlassCard(radius: 24, padding: 8) {
                    EmptyState(
                        icon: "square.stack.3d.up.slash",
                        title: "队列是空的",
                        detail: "在「处理」里选一段视频，选「只加入队列」就能攒着一起跑"
                    )
                }
            } else {
                summaryCard

                VStack(spacing: 8) {
                    ForEach(store.queueTasks) { task in
                        QueueRow(task: task)
                            .environmentObject(store)
                    }
                }

                if !finished.isEmpty {
                    Button {
                        store.clearFinished()
                    } label: {
                        Text("清理 \(finished.count) 条已完成")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Ink.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var subtitle: String {
        if store.isRunning {
            return "正在跑 \(store.activeTask?.name ?? "…")"
        }
        return pending.isEmpty ? "没有待处理任务" : "\(pending.count) 条待处理"
    }

    private var summaryCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StatTile(label: "待处理", value: "\(store.waitingCount)", unit: "条", tint: Ink.violet)
                    StatTile(label: "已完成", value: "\(finished.count)", unit: "条", tint: Ink.mint)
                    StatTile(
                        label: "总时长",
                        value: Fmt.duration(pending.reduce(0) { $0 + $1.effectiveDuration }),
                        unit: nil,
                        tint: Ink.blue
                    )
                }
                if !store.isRunning && store.waitingCount > 0 {
                    PrimaryButton(title: "开始跑队列", subtitle: "按顺序一条一条来", icon: "play.fill") {
                        store.startQueue()
                    }
                }
            }
        }
    }
}

// MARK: - 单条任务

struct QueueRow: View {
    @EnvironmentObject private var store: AppStore
    var task: QueueTask

    private var isActive: Bool { store.activeTaskID == task.id }

    var body: some View {
        GlassCard(radius: 20, padding: 12, material: false) {
            VStack(spacing: 10) {
                HStack(spacing: 11) {
                    Thumb(image: store.thumbs[task.id], width: 50, height: 50, radius: 13)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Ink.primary)
                            .lineLimit(1)
                        Text(task.specText)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(Ink.tertiary)
                        Text(task.options.summary)
                            .font(.system(size: 11))
                            .foregroundColor(Ink.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    TagPill(text: task.state.title, tint: task.state.color, filled: task.state == .running)
                }

                if isActive, let progress = store.progress {
                    VStack(spacing: 5) {
                        ProgressBar(value: progress.fractionCompleted, height: 6)
                        HStack {
                            Text(progress.stageDescription)
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int(progress.fractionCompleted * 100))%")
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Ink.tertiary)
                    }
                }

                if task.state == .failed, let error = task.errorText {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Ink.rose)
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundColor(Ink.rose)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isActive { store.showProcessing = true }
        }
        .contextMenu {
            if task.state == .failed || task.state == .paused {
                Button {
                    store.retry(task.id)
                } label: {
                    Label("重新排队", systemImage: "arrow.clockwise")
                }
            }
            if task.state == .waiting {
                Button {
                    store.removeTask(task.id)
                } label: {
                    Label("从队列移除", systemImage: "trash")
                }
            }
            if task.state == .done {
                Button {
                    store.clearFinished()
                } label: {
                    Label("清理已完成", systemImage: "checkmark.circle")
                }
            }
        }
    }
}
