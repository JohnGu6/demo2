import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirmClear = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    var body: some View {
        Screen(
            title: "历史",
            subtitle: store.history.isEmpty ? "还没有成品" : "\(store.history.count) 条成品 · 占用 \(Fmt.size(store.storageBytes))",
            trailing: AnyView(
                Button {
                    confirmClear = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Ink.secondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Ink.secondary.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .disabled(store.history.isEmpty)
                .opacity(store.history.isEmpty ? 0.4 : 1)
            )
        ) {
            if store.history.isEmpty {
                GlassCard(radius: 24, padding: 8) {
                    EmptyState(
                        icon: "clock.arrow.circlepath",
                        title: "这里会攒下每一条成品",
                        detail: "文件存在「文件 App › 我的 iPhone › 帧造 › 帧造输出」，用巨魔装的话可以直接拖出来"
                    )
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(store.history) { record in
                        row(record)
                    }
                }
            }
        }
        .confirmationDialog("清空全部成品？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空 \(store.history.count) 条", role: .destructive) {
                store.clearHistory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("文件会从设备上删掉，无法恢复。")
        }
    }

    private func row(_ record: HistoryRecord) -> some View {
        GlassCard(radius: 20, padding: 12, material: false) {
            VStack(spacing: 10) {
                HStack(spacing: 11) {
                    Thumb(image: store.historyThumbs[record.id], width: 56, height: 56, radius: 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Ink.primary)
                            .lineLimit(1)
                        Text(record.specText)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(Ink.secondary)
                        Text("\(record.optionsSummary) · \(Self.timeFormatter.string(from: record.createdAt))")
                            .font(.system(size: 10))
                            .foregroundColor(Ink.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let report = record.report {
                        TagPill(text: "Δ\(String(format: "%.1f", report.deltaRGB))", tint: report.gradeColor)
                    }
                }

                HStack(spacing: 8) {
                    ShareLink(item: record.url) {
                        actionLabel(icon: "square.and.arrow.up", text: "分享/存文件")
                    }
                    Button {
                        Task { await store.saveToPhotos(record) }
                    } label: {
                        actionLabel(icon: "photo.badge.arrow.down", text: "存相册")
                    }
                    .buttonStyle(.plain)
                    Button {
                        Task { await store.measure(recordID: record.id) }
                    } label: {
                        actionLabel(icon: "checkmark.seal", text: "体检")
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.deleteRecord(record)
                    } label: {
                        actionLabel(icon: "trash", text: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func actionLabel(icon: String, text: String?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            if let text {
                Text(text).font(.system(size: 11, weight: .semibold))
            }
        }
        .foregroundColor(Ink.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Capsule().fill(Ink.secondary.opacity(0.10)))
    }
}
