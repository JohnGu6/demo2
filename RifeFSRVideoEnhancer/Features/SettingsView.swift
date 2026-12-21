import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showParams = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        Screen(title: "设置", subtitle: "帧造 \(version)") {
            appearanceCard
            switchCard
            defaultParamsCard
            storageCard
            engineCard
            aboutCard
        }
        .sheet(isPresented: $showParams) {
            ParamsSheet(clip: store.currentClip)
                .environmentObject(store)
        }
    }

    // MARK: - 外观

    private var appearanceCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "外观", caption: "跟系统走也行，锁死也行")
                SegmentBar(
                    items: Appearance.allCases,
                    title: { $0.title },
                    selection: Binding(
                        get: { store.settings.appearance },
                        set: { store.settings.appearance = $0 }
                    )
                )
            }
        }
    }

    // MARK: - 开关

    private var switchCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(spacing: 14) {
                ToggleLine(
                    icon: "photo.badge.arrow.down",
                    title: "跑完自动存相册",
                    subtitle: "关了也能在历史里手动存",
                    tint: Ink.mint,
                    isOn: Binding(
                        get: { store.settings.saveToPhotos },
                        set: { store.settings.saveToPhotos = $0 }
                    )
                )
                ToggleLine(
                    icon: "bell.badge",
                    title: "跑完通知我",
                    subtitle: "长任务不用一直盯着屏幕",
                    tint: Ink.amber,
                    isOn: Binding(
                        get: { store.settings.notifyOnFinish },
                        set: { store.settings.notifyOnFinish = $0 }
                    )
                )
                ToggleLine(
                    icon: "checkmark.seal",
                    title: "自动质量体检",
                    subtitle: "多花十几秒，换一份色差报告",
                    tint: Ink.violet,
                    isOn: Binding(
                        get: { store.settings.autoQC },
                        set: { store.settings.autoQC = $0 }
                    )
                )
                ToggleLine(
                    icon: "sun.max",
                    title: "处理时屏幕常亮",
                    subtitle: "锁屏会被系统挂起，长片建议开着",
                    tint: Ink.blue,
                    isOn: Binding(
                        get: { store.settings.keepAwake },
                        set: { store.settings.keepAwake = $0 }
                    )
                )
                ToggleLine(
                    icon: "hand.tap",
                    title: "触感反馈",
                    subtitle: nil,
                    tint: Ink.rose,
                    isOn: Binding(
                        get: { store.settings.haptics },
                        set: { store.settings.haptics = $0 }
                    )
                )
            }
        }
    }

    // MARK: - 默认参数

    private var defaultParamsCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "默认参数", caption: store.settings.defaultOptions.summary)
                Button {
                    showParams = true
                } label: {
                    HStack {
                        Text("修改默认参数")
                            .font(TypeScale.body)
                            .foregroundColor(Ink.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Ink.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 存储

    private var storageCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "存储", caption: "成品 + 源文件缓存")
                HStack(spacing: 8) {
                    StatTile(label: "已占用", value: Fmt.size(store.storageBytes), unit: nil, tint: Ink.violet)
                    StatTile(label: "成品", value: "\(store.history.count)", unit: "条", tint: Ink.mint)
                }
                Button {
                    store.clearCaches()
                } label: {
                    Text("清理已完成任务的源文件")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Ink.rose)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Ink.rose.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 引擎

    private var engineCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "引擎", caption: "全部在本机跑，不上传任何素材")
                InfoRow(icon: "cpu", title: "补帧模型", subtitle: "RIFE 4.7 · Core ML（仅算光流）", value: "v4.7")
                InfoRow(icon: "arrow.up.left.and.arrow.down.right", title: "超分", subtitle: "AMD FSR 1.0 (EASU + RCAS) / MetalFX", tint: Ink.blue, value: MetalEnhancerContext.isMetalFXSupportedOnDevice ? "双路" : "FSR1")
                InfoRow(icon: "paintpalette", title: "色彩", subtitle: "P3 / 2020 源自动转 BT.709 输出", tint: Ink.mint, value: "锁定")
                InfoRow(icon: "display", title: "编码", subtitle: "HEVC 优先，失败自动降级 H.264", tint: Ink.amber, value: "硬编")
            }
        }
    }

    // MARK: - 关于

    private var aboutCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "关于", caption: "帧造 FrameForge \(version)")
                Text("0.1 是第一个能用的版本：导入、补帧、超分、码率、体检、队列、历史都通了。10-bit、P3 母版、ProRes 这些还没做，参数页里标了「计划中」，没给你假开关。")
                    .font(TypeScale.caption)
                    .foregroundColor(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("补帧基于 RIFE (BSD-3)，超分基于 AMD FidelityFX FSR 1.0 (MIT)，Metal 反向 warp 与 Core ML 封装沿用上游工程。")
                    .font(.system(size: 10))
                    .foregroundColor(Ink.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
