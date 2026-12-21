import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct WorkbenchView: View {
    @EnvironmentObject private var store: AppStore
    @State private var photoItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showParams = false
    @State private var isLoading = false

    private var clip: QueueTask? { store.currentClip }
    private var options: TaskOptions { store.settings.defaultOptions }

    private var estimate: OutputEstimate? {
        guard let clip else { return nil }
        return Estimator.output(
            options: options,
            width: clip.width,
            height: clip.height,
            fps: clip.fps,
            duration: clip.effectiveDuration
        )
    }

    private var canRun: Bool {
        guard let clip else { return false }
        let engine = options.engineOptions(rawWidth: clip.width, rawHeight: clip.height, sourceFPS: clip.fps)
        return engine.isAnyEnabled && !isLoading && !store.isRunning
    }

    var body: some View {
        Screen(
            title: "帧造",
            subtitle: "本地补帧 · 超分 · 不动色彩",
            trailing: AnyView(themeButton)
        ) {
            heroCard
            paramsCard
            if let estimate, let clip {
                estimateCard(estimate, clip: clip)
            }
            actionArea
            footnote
        }
        .sheet(isPresented: $showParams) {
            ParamsSheet(clip: clip)
                .environmentObject(store)
        }
        .sheet(item: $store.pendingImport) { task in
            ImportSheet(task: task)
                .environmentObject(store)
        }
        .fileImporter(
            isPresented: $showFiles,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            handleFileResult(result)
        }
        .onChange(of: photoItem) { newValue in
            guard let newValue else { return }
            Task { await loadFromPhotos(newValue) }
        }
    }

    // MARK: - 头

    private var themeButton: some View {
        Button {
            store.tap()
            withAnimation(.easeInOut(duration: 0.2)) {
                switch store.settings.appearance {
                case .system: store.settings.appearance = .light
                case .light: store.settings.appearance = .dark
                case .dark: store.settings.appearance = .system
                }
            }
        } label: {
            Image(systemName: appearanceIcon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Ink.primary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.ultraThinMaterial))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var appearanceIcon: String {
        switch store.settings.appearance {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    // MARK: - 素材卡

    private var heroCard: some View {
        GlassCard(radius: 26, padding: 14) {
            VStack(spacing: 12) {
                if let clip {
                    HStack(spacing: 13) {
                        Thumb(image: store.thumbs[clip.id], width: 76, height: 76, radius: 18)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(clip.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Ink.primary)
                                .lineLimit(1)
                            Text(clip.specText)
                                .font(TypeScale.mono)
                                .foregroundColor(Ink.secondary)
                            HStack(spacing: 6) {
                                TagPill(text: clip.hasAudio ? "含音轨" : "无音轨", tint: Ink.mint)
                                if clip.trimRange != nil {
                                    TagPill(text: "已裁剪 \(Fmt.duration(clip.effectiveDuration))", tint: Ink.amber)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle().fill(Ink.violet.opacity(0.12)).frame(width: 58, height: 58)
                            Image(systemName: "film.stack")
                                .font(.system(size: 22, weight: .light))
                                .foregroundColor(Ink.violet)
                        }
                        Text("先选一段视频")
                            .font(TypeScale.cardTitle)
                            .foregroundColor(Ink.primary)
                        Text("相册或「文件」都行，导入后会先给你看规格再决定跑不跑")
                            .font(TypeScale.caption)
                            .foregroundColor(Ink.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                HStack(spacing: 8) {
                    PhotosPicker(selection: $photoItem, matching: .videos, photoLibrary: .shared()) {
                        pickerLabel(icon: "photo.on.rectangle.angled", text: clip == nil ? "从相册选" : "换一段")
                    }
                    Button {
                        store.tap()
                        showFiles = true
                    } label: {
                        pickerLabel(icon: "folder", text: "文件")
                    }
                    .buttonStyle(.plain)
                    if isLoading {
                        ProgressView().scaleEffect(0.8)
                    }
                }
            }
        }
    }

    private func pickerLabel(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .semibold))
        }
        .foregroundColor(Ink.violet)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Ink.violet.opacity(0.12))
        )
    }

    // MARK: - 参数摘要

    private var paramsCard: some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(spacing: 14) {
                SectionHeader(
                    title: "这次怎么处理",
                    caption: options.summary,
                    actionTitle: "调整",
                    action: {
                        store.tap()
                        showParams = true
                    }
                )

                VStack(spacing: 10) {
                    InfoRow(
                        icon: "speedometer",
                        title: "补帧",
                        subtitle: "RIFE 4.7 · 最高 120fps",
                        value: options.rifeTargetFPS.map { "\($0)fps" } ?? "关闭"
                    )
                    InfoRow(
                        icon: "arrow.up.left.and.arrow.down.right",
                        title: "超分",
                        subtitle: options.superRes.detail,
                        tint: Ink.blue,
                        value: options.superRes == .off ? "关闭" : String(format: "%.1fx", options.upscaleFactor)
                    )
                    InfoRow(
                        icon: "gauge.with.dots.needle.33percent",
                        title: "码率",
                        subtitle: options.bitrate.hint,
                        tint: Ink.mint,
                        value: options.bitrate.title
                    )
                    InfoRow(
                        icon: "crop",
                        title: "输出长边上限",
                        subtitle: "超了就自动退档，不会硬拉到爆",
                        tint: Ink.amber,
                        value: options.maxEdge.map { "\($0)px" } ?? "原始"
                    )
                }
            }
        }
    }

    // MARK: - 预估

    private func estimateCard(_ estimate: OutputEstimate, clip: QueueTask) -> some View {
        GlassCard(radius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "跑完大概是这样", caption: "数字按当前参数推算，实际会有一点浮动")
                HStack(spacing: 8) {
                    StatTile(label: "输出尺寸", value: Fmt.dims(estimate.width, estimate.height), unit: nil, tint: Ink.violet)
                    StatTile(label: "帧率", value: Fmt.fps(estimate.fps), unit: "fps", tint: Ink.blue)
                }
                HStack(spacing: 8) {
                    StatTile(label: "时长", value: Fmt.duration(clip.effectiveDuration), unit: nil, tint: Ink.mint)
                    StatTile(label: "预估体积", value: Fmt.size(estimate.bytes), unit: nil, tint: Ink.amber)
                }
                if estimate.upscaleDisabled {
                    Text("按长边上限算下来放不下超分，这单只会补帧。想超分就把上限调大或关掉。")
                        .font(TypeScale.caption)
                        .foregroundColor(Ink.amber)
                }
            }
        }
    }

    // MARK: - 主操作

    private var actionArea: some View {
        VStack(spacing: 9) {
            PrimaryButton(
                title: isLoading ? "读取中…" : "开始处理",
                subtitle: store.isRunning ? "队列正在跑，跑完再发" : (canRun ? "\(Fmt.dims(estimate?.width ?? 0, estimate?.height ?? 0)) · \(Fmt.fps(estimate?.fps ?? 0))fps" : "先选一段视频"),
                icon: "bolt.fill",
                enabled: canRun
            ) {
                store.tap()
                guard var clip = clip else { return }
                clip.options = options
                store.commitImport(clip, startNow: true)
            }

            Button {
                store.tap()
                guard var clip = clip else { return }
                clip.options = options
                store.commitImport(clip, startNow: false)
                store.banner = "已加入队列"
            } label: {
                Text("只加入队列")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Ink.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .disabled(!canRun)
            .opacity(canRun ? 1 : 0.4)
        }
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("输出统一 BT.709，源画面是 P3 也会先转回来，不会再出现掉色。")
            if let report = store.latestReport {
                Text("上次成品色差 Δ\(String(format: "%.1f", report.deltaRGB))，判为「\(report.grade)」。")
            }
        }
        .font(TypeScale.caption)
        .foregroundColor(Ink.tertiary)
        .padding(.horizontal, 4)
    }

    // MARK: - 导入

    private func loadFromPhotos(_ item: PhotosPickerItem) async {
        isLoading = true
        defer { isLoading = false }
        do {
            guard let picked = try await item.loadTransferable(type: PickedVideoFile.self) else {
                store.lastError = "这个视频读不出来，换一个试试"
                return
            }
            await store.ingest(url: picked.url)
            try? FileManager.default.removeItem(at: picked.url)
        } catch {
            store.lastError = "相册导入失败：\(error.localizedDescription)"
        }
        photoItem = nil
    }

    private func handleFileResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            Task {
                isLoading = true
                await store.ingest(url: url, suggestedName: url.deletingPathExtension().lastPathComponent)
                if accessed { url.stopAccessingSecurityScopedResource() }
                isLoading = false
            }
        case .failure(let error):
            store.lastError = "文件导入失败：\(error.localizedDescription)"
        }
    }
}
