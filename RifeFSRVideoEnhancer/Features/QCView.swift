import SwiftUI

struct QCView: View {
    @EnvironmentObject private var store: AppStore

    private var reports: [(record: HistoryRecord, report: QCReport)] {
        store.history.compactMap { record in
            guard let report = record.report else { return nil }
            return (record, report)
        }
    }

    var body: some View {
        Screen(title: "质量体检", subtitle: "只看数字，不猜感觉") {
            if let first = reports.first {
                verdictCard(record: first.record, report: first.report)
                detailCard(report: first.report)
                recheckButton(record: first.record)
                if reports.count > 1 {
                    recentCard(Array(reports.dropFirst().prefix(5)))
                }
            } else {
                GlassCard(radius: 24, padding: 8) {
                    EmptyState(
                        icon: "checkmark.seal",
                        title: "还没有体检报告",
                        detail: "跑完一条视频会自动体检；也可以到「历史」里对任意成品重新测一次"
                    )
                }
            }
        }
    }

    // MARK: - 结论

    private func verdictCard(record: HistoryRecord, report: QCReport) -> some View {
        GlassCard(radius: 28, padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Ink.tertiary)
                            .lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Δ\(String(format: "%.1f", report.deltaRGB))")
                                .font(.system(size: 40, weight: .bold).monospacedDigit())
                                .foregroundColor(report.gradeColor)
                            Text("/ 255")
                                .font(TypeScale.caption)
                                .foregroundColor(Ink.tertiary)
                        }
                        Text("高饱和区域最大通道偏差")
                            .font(TypeScale.caption)
                            .foregroundColor(Ink.secondary)
                    }
                    Spacer()
                    TagPill(text: report.grade, tint: report.gradeColor, filled: true)
                }

                HStack(spacing: 8) {
                    rgbChip(title: "原片", text: report.sourceRGBText, tint: Ink.secondary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Ink.tertiary)
                    rgbChip(title: "成品", text: report.rgbText, tint: report.gradeColor)
                }

                Text(report.advice)
                    .font(TypeScale.body)
                    .foregroundColor(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("取 \(report.measuredFrames) 帧、按饱和度前 10% 的像素求均值，所以只看得出“颜色对不对”，不代表锐度好坏。")
                    .font(.system(size: 10))
                    .foregroundColor(Ink.tertiary)
            }
        }
    }

    private func rgbChip(title: String, text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Ink.tertiary)
            Text(text)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundColor(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.10))
        )
    }

    // MARK: - 明细

    private func detailCard(report: QCReport) -> some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(spacing: 13) {
                SectionHeader(title: "色彩链路", caption: "这条是之前掉色的根因，现在逐帧对齐了")

                HStack(spacing: 6) {
                    TagPill(text: "源 \(report.sourcePrimaries)", tint: Ink.blue)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Ink.tertiary)
                    TagPill(text: "输出 \(report.outputPrimaries)", tint: Ink.mint)
                    Spacer()
                }

                VStack(spacing: 9) {
                    saturationRow(label: "原片饱和度", value: report.sourceSaturation, tint: Ink.secondary)
                    saturationRow(label: "成品饱和度", value: report.outputSaturation, tint: Ink.violet)
                }

                HStack {
                    Text("饱和度变化")
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                    Spacer()
                    Text(String(format: "%+.1f%%", report.deltaSaturation * 100))
                        .font(TypeScale.mono)
                        .foregroundColor(Ink.secondary)
                }
            }
        }
    }

    private func saturationRow(label: String, value: Double, tint: Color) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(label)
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.tertiary)
                Spacer()
                Text(String(format: "%.0f%%", value * 100))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(Ink.secondary)
            }
            ProgressBar(
                value: min(max(value, 0), 1),
                height: 5,
                tint: LinearGradient(colors: [tint, tint.opacity(0.5)], startPoint: .leading, endPoint: .trailing)
            )
        }
    }

    // MARK: - 复测

    private func recheckButton(record: HistoryRecord) -> some View {
        PrimaryButton(
            title: store.isMeasuring ? "测量中…" : "重新体检",
            subtitle: "重新抽帧比对，不动成品",
            icon: "arrow.triangle.2.circlepath",
            enabled: !store.isMeasuring
        ) {
            Task { await store.measure(recordID: record.id) }
        }
    }

    // MARK: - 历史报告

    private func recentCard(_ items: [(record: HistoryRecord, report: QCReport)]) -> some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "更早的体检", caption: "按时间倒序")
                ForEach(items, id: \.record.id) { item in
                    HStack(spacing: 10) {
                        Thumb(image: store.historyThumbs[item.record.id], width: 36, height: 36, radius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.record.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Ink.primary)
                                .lineLimit(1)
                            Text(item.record.specText)
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundColor(Ink.tertiary)
                        }
                        Spacer()
                        TagPill(text: "Δ\(String(format: "%.1f", item.report.deltaRGB))", tint: item.report.gradeColor)
                    }
                }
            }
        }
    }
}
