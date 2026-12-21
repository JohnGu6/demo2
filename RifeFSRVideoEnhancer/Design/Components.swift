import SwiftUI
import UIKit

// MARK: - 小标签

struct TagPill: View {
    var text: String
    var tint: Color = Ink.violet
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(filled ? .white : tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background {
                if filled {
                    Capsule().fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Capsule().fill(tint.opacity(0.14))
                }
            }
    }
}

// MARK: - 段落标题

struct SectionHeader: View {
    var title: String
    var caption: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TypeScale.cardTitle)
                    .foregroundColor(Ink.primary)
                if let caption {
                    Text(caption)
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Ink.violet)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 按钮

struct PrimaryButton: View {
    var title: String
    var subtitle: String? = nil
    var icon: String = "play.fill"
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .opacity(0.82)
                    }
                }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, subtitle == nil ? 15 : 12)
            .background {
                Capsule(style: .continuous)
                    .fill(Ink.brandFlat)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
                    }
                    .shadow(color: Ink.violet.opacity(enabled ? 0.42 : 0.0), radius: 16, x: 0, y: 8)
            }
            .opacity(enabled ? 1 : 0.42)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct GhostButton: View {
    var title: String
    var icon: String? = nil
    var tint: Color = Ink.secondary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(tint.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 分段控件（胶囊滑块）

struct SegmentBar<Item: Hashable>: View {
    var items: [Item]
    var title: (Item) -> String
    @Binding var selection: Item
    var compact: Bool = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        selection = item
                    }
                } label: {
                    Text(title(item))
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .foregroundColor(on ? .white : Ink.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, compact ? 7 : 9)
                        .background {
                            if on {
                                Capsule()
                                    .fill(Ink.brandFlat)
                                    .matchedGeometryEffect(id: "seg", in: ns)
                                    .shadow(color: Ink.violet.opacity(0.35), radius: 8, x: 0, y: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.adaptive(0x0F1219, 0xFFFFFF).opacity(0.06)))
    }
}

// MARK: - 行

struct InfoRow: View {
    var icon: String
    var title: String
    var subtitle: String? = nil
    var tint: Color = Ink.violet
    var value: String? = nil

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TypeScale.body)
                    .foregroundColor(Ink.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if let value {
                Text(value)
                    .font(TypeScale.mono)
                    .foregroundColor(Ink.secondary)
            }
        }
    }
}

struct ToggleLine: View {
    var icon: String
    var title: String
    var subtitle: String? = nil
    var tint: Color = Ink.violet
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TypeScale.body)
                    .foregroundColor(Ink.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Ink.violet)
        }
    }
}

// MARK: - 进度条

struct ProgressBar: View {
    var value: Double
    var height: CGFloat = 8
    var tint: LinearGradient = Ink.brandFlat

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.adaptive(0x0F1219, 0xFFFFFF).opacity(0.08))
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

// MARK: - 数字格子

struct StatTile: View {
    var label: String
    var value: String
    var unit: String? = nil
    var tint: Color = Ink.violet

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(TypeScale.caption)
                .foregroundColor(Ink.tertiary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(TypeScale.monoBig)
                    .foregroundColor(Ink.primary)
                if let unit {
                    Text(unit)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .padding(.horizontal, 14)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tint.opacity(0.08))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(tint.opacity(0.16), lineWidth: 1)
                }
        }
    }
}

// MARK: - 空状态

struct EmptyState: View {
    var icon: String
    var title: String
    var detail: String
    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Ink.violet.opacity(0.10))
                    .frame(width: 62, height: 62)
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .light))
                    .foregroundColor(Ink.violet)
            }
            Text(title)
                .font(TypeScale.cardTitle)
                .foregroundColor(Ink.primary)
            Text(detail)
                .font(TypeScale.caption)
                .foregroundColor(Ink.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

// MARK: - 缩略图

struct Thumb: View {
    var image: UIImage? = nil
    var width: CGFloat = 54
    var height: CGFloat = 54
    var radius: CGFloat = 14

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Ink.violet.opacity(0.12)
                    Image(systemName: "film")
                        .font(.system(size: 16, weight: .light))
                        .foregroundColor(Ink.violet.opacity(0.7))
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
        }
    }
}

// MARK: - 格式化

enum Fmt {
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func fps(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.05 {
            return "\(Int(value.rounded()))"
        }
        return String(format: "%.2f", value)
    }

    static func size(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1024.0 / 1024.0
        if mb >= 1024 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.0f MB", mb)
    }

    static func mbps(_ bitsPerSecond: Double) -> String {
        guard bitsPerSecond.isFinite, bitsPerSecond > 0 else { return "—" }
        if bitsPerSecond >= 1_000_000 {
            return String(format: "%.1f Mbps", bitsPerSecond / 1_000_000)
        }
        return String(format: "%.0f kbps", bitsPerSecond / 1_000)
    }

    static func dims(_ w: Int, _ h: Int) -> String {
        "\(w)×\(h)"
    }
}
