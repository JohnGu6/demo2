import SwiftUI
import UIKit

// MARK: - 颜色

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    /// 明暗自适应：light / dark 各给一个 hex。
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            UIColor(hexValue: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hexValue: UInt32) {
        self.init(
            red: CGFloat((hexValue >> 16) & 0xFF) / 255.0,
            green: CGFloat((hexValue >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hexValue & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

/// 全局色板：只在极少数语义上用品牌色，其余全交给材质与层次。
enum Ink {
    static let violet = Color(hex: 0x7C5CFF)
    static let blue = Color(hex: 0x3FA9FF)
    static let mint = Color(hex: 0x2FD3A8)
    static let amber = Color(hex: 0xFFB020)
    static let rose = Color(hex: 0xFF5C7A)

    static let primary = Color.adaptive(0x0F1219, 0xF3F5FA)
    static let secondary = Color.adaptive(0x5B6273, 0x9AA3B5)
    static let tertiary = Color.adaptive(0x8D95A6, 0x6E7688)

    static let canvasTop = Color.adaptive(0xF8F9FD, 0x080A10)
    static let canvasBottom = Color.adaptive(0xEDF1FB, 0x111524)

    static var brand: LinearGradient {
        LinearGradient(colors: [violet, blue], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var brandFlat: LinearGradient {
        LinearGradient(colors: [violet, blue], startPoint: .leading, endPoint: .trailing)
    }

    static var mintFlat: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x38E0B4), Color(hex: 0x19B7C9)], startPoint: .leading, endPoint: .trailing)
    }

    /// 卡片/底栏的白色描边强度按明暗切换。
    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.62)
    }

    static func cardTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.30)
    }
}

// MARK: - 背景

struct ScreenBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Ink.canvasTop, Ink.canvasBottom],
                startPoint: .top,
                endPoint: .bottom
            )

            Circle()
                .fill(Ink.violet.opacity(scheme == .dark ? 0.26 : 0.18))
                .frame(width: 360, height: 360)
                .blur(radius: 96)
                .offset(x: -130, y: -300)

            Circle()
                .fill(Ink.blue.opacity(scheme == .dark ? 0.20 : 0.16))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: 150, y: -140)

            Circle()
                .fill(Ink.mint.opacity(scheme == .dark ? 0.12 : 0.12))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: 120, y: 380)
        }
        .ignoresSafeArea()
    }
}

// MARK: - 液态玻璃卡片

struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme

    var radius: CGFloat
    var padding: CGFloat
    var material: Bool
    let content: Content

    init(
        radius: CGFloat = 24,
        padding: CGFloat = 16,
        material: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.radius = radius
        self.padding = padding
        self.material = material
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background {
                if material {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.ultraThinMaterial)
                } else {
                    // 长列表用低成本模拟，避免滚动掉帧
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Ink.cardTint(scheme))
                }
            }
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.08 : 0.42),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Ink.hairline(scheme), Color.white.opacity(0.02)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.45 : 0.08), radius: 18, x: 0, y: 10)
    }
}

// MARK: - 字号

enum TypeScale {
    static let hero = Font.system(size: 26, weight: .bold)
    static let title = Font.system(size: 19, weight: .semibold)
    static let cardTitle = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 14, weight: .regular)
    static let value = Font.system(size: 15, weight: .semibold)
    static let caption = Font.system(size: 12, weight: .regular)
    static let mono = Font.system(size: 13, weight: .medium).monospacedDigit()
    static let monoBig = Font.system(size: 30, weight: .bold).monospacedDigit()
}

// MARK: - 页面骨架

struct Screen<Content: View>: View {
    var title: String?
    var subtitle: String?
    var trailing: AnyView?
    let content: Content

    init(
        title: String? = nil,
        subtitle: String? = nil,
        trailing: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let title {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(TypeScale.hero)
                                .foregroundColor(Ink.primary)
                            if let subtitle {
                                Text(subtitle)
                                    .font(TypeScale.caption)
                                    .foregroundColor(Ink.secondary)
                            }
                        }
                        Spacer()
                        if let trailing { trailing }
                    }
                    .padding(.bottom, 2)
                }

                content
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
    }
}
