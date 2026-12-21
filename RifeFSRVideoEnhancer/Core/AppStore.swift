import AVFoundation
import Combine
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class AppStore: ObservableObject {

    // MARK: - 状态

    @Published var settings: AppPreferences = AppPreferences() {
        didSet { save(settings, to: Self.settingsFile) }
    }

    @Published var queueTasks: [QueueTask] = [] {
        didSet { save(queueTasks, to: Self.queueFile) }
    }

    @Published var history: [HistoryRecord] = [] {
        didSet { save(history, to: Self.historyFile) }
    }

    @Published var progress: ProcessingProgress?
    @Published var activeTaskID: UUID?
    @Published var isRunning = false
    @Published var isPaused = false
    @Published var showProcessing = false
    @Published var lastError: String?
    @Published var banner: String?

    @Published var pendingImport: QueueTask?
    @Published var currentClip: QueueTask?
    @Published var thumbs: [UUID: UIImage] = [:]
    @Published var historyThumbs: [UUID: UIImage] = [:]
    @Published var storageBytes: Int64 = 0
    @Published var isMeasuring = false

    private var loopTask: Task<Void, Never>?
    private var cancelToken: PipelineCancelToken?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    private static let settingsFile = Storage.appSupport.appendingPathComponent("settings.json")
    private static let queueFile = Storage.appSupport.appendingPathComponent("queue.json")
    private static let historyFile = Storage.appSupport.appendingPathComponent("history.json")

    private static let nameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH.mm"
        return formatter
    }()

    // MARK: - 初始化

    init() {
        settings = Self.load(AppPreferences.self, from: Self.settingsFile) ?? AppPreferences()
        let storedQueue = Self.load([QueueTask].self, from: Self.queueFile) ?? []
        // 上次没跑完的任务回到队列，而不是卡在“处理中”
        queueTasks = storedQueue.map { task in
            var copy = task
            if copy.state == .running { copy.state = .waiting }
            if !FileManager.default.fileExists(atPath: copy.sourcePath) { copy.state = .failed; copy.errorText = "源文件已不存在" }
            return copy
        }
        history = Self.load([HistoryRecord].self, from: Self.historyFile) ?? []
        storageBytes = Storage.sizeOnDisk()
        loadHistoryThumbs()

        if let last = queueTasks.last { currentClip = last }
    }

    // MARK: - 派生值

    var activeTask: QueueTask? {
        guard let activeTaskID else { return nil }
        return queueTasks.first { $0.id == activeTaskID }
    }

    var waitingCount: Int {
        queueTasks.filter { $0.state == .waiting || $0.state == .paused }.count
    }

    var latestReport: QCReport? {
        history.first?.report
    }

    // MARK: - 导入

    /// 把选中的视频搬进 App 目录，读元数据，生成待确认任务。
    @discardableResult
    func ingest(url: URL, suggestedName: String? = nil) async -> Bool {
        do {
            let adopted = try Storage.adopt(url)
            let metadata = try await VideoMetadata.load(from: adopted)
            let fallback = "片段 \(Self.nameFormatter.string(from: Date()))"
            let name = suggestedName ?? fallback

            var task = QueueTask(
                sourcePath: adopted.path,
                name: name.isEmpty ? "未命名片段" : name,
                durationSeconds: metadata.durationSeconds,
                fps: metadata.nominalFPS,
                width: metadata.displayWidth,
                height: metadata.displayHeight,
                hasAudio: metadata.hasAudio,
                options: settings.defaultOptions
            )
            if let thumb = metadata.thumbnail {
                thumbs[task.id] = thumb
            }
            task.trimStart = 0
            task.trimEnd = metadata.durationSeconds
            pendingImport = task
            currentClip = task
            storageBytes = Storage.sizeOnDisk()
            return true
        } catch {
            lastError = "读取视频失败：\(error.localizedDescription)"
            return false
        }
    }

    /// 确认导入：进队列，可选立刻开跑。
    func commitImport(_ task: QueueTask, startNow: Bool) {
        var queued = task
        queued.state = .waiting
        queued.errorText = nil
        queueTasks.append(queued)
        currentClip = queued
        pendingImport = nil
        storageBytes = Storage.sizeOnDisk()

        if startNow {
            // 等导入弹窗收掉再起跑，避免两个 sheet 抢同一个展示位
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                self?.startQueue()
            }
        }
    }

    func cancelImport() {
        if let pending = pendingImport {
            try? FileManager.default.removeItem(at: pending.url)
            thumbs[pending.id] = nil
        }
        pendingImport = nil
    }

    /// 参数页保存后，把新参数同步给“当前素材”和还在排队的同源任务。
    func applyOptions(_ options: TaskOptions) {
        settings.defaultOptions = options
        if var clip = currentClip {
            clip.options = options
            currentClip = clip
        }
        if var pending = pendingImport {
            pending.options = options
            pendingImport = pending
        }
        for index in queueTasks.indices where queueTasks[index].state == .waiting {
            queueTasks[index].options = options
        }
    }

    // MARK: - 队列

    func enqueue(url: URL) async {
        guard await ingest(url: url) else { return }
        if let task = pendingImport {
            commitImport(task, startNow: false)
            banner = "已加入队列"
        }
    }

    func startQueue() {
        guard !isRunning else { return }
        guard queueTasks.contains(where: { $0.state == .waiting || $0.state == .paused }) else { return }
        isPaused = false
        isRunning = true
        showProcessing = true
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "FrameForge", expirationHandler: nil)
        loopTask = Task { [weak self] in
            await self?.drain()
        }
    }

    func pauseQueue() {
        isPaused = true
        cancelToken?.cancel()
    }

    func resumeQueue() {
        guard !isRunning else { return }
        startQueue()
    }

    func cancelActiveAndStop() {
        isPaused = true
        cancelToken?.cancel()
        loopTask?.cancel()
        endRun()
    }

    func retry(_ id: UUID) {
        guard let index = queueTasks.firstIndex(where: { $0.id == id }) else { return }
        queueTasks[index].state = .waiting
        queueTasks[index].errorText = nil
        if !isRunning { startQueue() }
    }

    func removeTask(_ id: UUID) {
        guard let index = queueTasks.firstIndex(where: { $0.id == id }) else { return }
        if queueTasks[index].state == .running { cancelToken?.cancel() }
        let task = queueTasks.remove(at: index)
        thumbs[id] = nil
        try? FileManager.default.removeItem(at: task.url)
    }

    func clearFinished() {
        let finished = queueTasks.filter { $0.state == .done }
        queueTasks.removeAll { $0.state == .done }
        for task in finished { try? FileManager.default.removeItem(at: task.url) }
    }

    // MARK: - 处理循环

    private func drain() async {
        while !isPaused && !Task.isCancelled {
            guard let next = queueTasks.first(where: { $0.state == .waiting || $0.state == .paused }) else { break }
            await process(taskID: next.id)
        }
        endRun()
    }

    private func process(taskID: UUID) async {
        guard let index = queueTasks.firstIndex(where: { $0.id == taskID }) else { return }
        queueTasks[index].state = .running
        queueTasks[index].errorText = nil
        let task = queueTasks[index]

        activeTaskID = taskID
        progress = ProcessingProgress(
            fractionCompleted: 0,
            processedOutputFrames: 0,
            estimatedTotalOutputFrames: max(1, Int(task.effectiveDuration * task.fps)),
            currentProcessingFPS: 0,
            stageDescription: "正在加载素材…"
        )

        var trimmedURL: URL?
        do {
            var metadata = try await VideoMetadata.load(from: task.url)
            if let range = task.trimRange {
                let trimmed = try await Intake.trim(url: task.url, range: range)
                trimmedURL = trimmed
                metadata = try await VideoMetadata.load(from: trimmed)
            }

            let engineOptions = task.options.engineOptions(
                rawWidth: metadata.rawWidth,
                rawHeight: metadata.rawHeight,
                sourceFPS: metadata.nominalFPS
            )
            guard engineOptions.isAnyEnabled else { throw EnhancementError.noEnhancementSelected }

            let token = PipelineCancelToken()
            cancelToken = token

            let result = try await VideoEnhancementPipeline.processVideo(
                metadata: metadata,
                options: engineOptions,
                cancelToken: token
            ) { [weak self] update in
                Task { @MainActor in
                    guard let self, self.activeTaskID == taskID else { return }
                    self.progress = update
                }
            }

            try await finish(taskID: taskID, task: task, result: result, source: metadata, originalURL: task.url)
        } catch {
            var cancelled = false
            if let enhancement = error as? EnhancementError, case .cancelled = enhancement { cancelled = true }
            if error is CancellationError { cancelled = true }

            if let index = queueTasks.firstIndex(where: { $0.id == taskID }) {
                if cancelled {
                    queueTasks[index].state = isPaused ? .paused : .waiting
                } else {
                    queueTasks[index].state = .failed
                    queueTasks[index].errorText = error.localizedDescription
                    lastError = error.localizedDescription
                }
            }
        }

        if let trimmedURL { try? FileManager.default.removeItem(at: trimmedURL) }
        cancelToken = nil
        activeTaskID = nil
        progress = nil
    }

    private func finish(taskID: UUID, task: QueueTask, result: EnhancementResult, source: VideoMetadata, originalURL: URL) async throws {
        let destination = Storage.newOutputURL()
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: result.outputURL, to: destination)

        let thumb = await Intake.thumbnail(for: destination, at: 0.3)
        var thumbPath: String?
        if let thumb, let data = thumb.jpegData(compressionQuality: 0.82) {
            let path = Storage.thumbs.appendingPathComponent("thumb_\(UUID().uuidString).jpg")
            try? data.write(to: path)
            thumbPath = path.path
        }

        var report: QCReport?
        if settings.autoQC {
            report = await QCService.compare(source: originalURL, output: destination)
        }

        let record = HistoryRecord(
            name: task.name,
            outputPath: destination.path,
            thumbPath: thumbPath,
            width: result.outputDisplayWidth,
            height: result.outputDisplayHeight,
            fps: result.outputFPS,
            durationSeconds: source.durationSeconds,
            fileSizeBytes: Int64(result.fileSizeBytes),
            elapsedSeconds: result.elapsedSeconds,
            optionsSummary: task.options.summary,
            sourcePath: originalURL.path,
            report: report
        )
        history.insert(record, at: 0)
        if let thumb { historyThumbs[record.id] = thumb }
        thumbs[taskID] = thumb

        if let index = queueTasks.firstIndex(where: { $0.id == taskID }) {
            queueTasks[index].state = .done
        }

        if settings.saveToPhotos {
            do {
                try await Intake.saveToPhotos(destination)
            } catch {
                banner = "已生成，但存相册失败：\(error.localizedDescription)"
            }
        }

        notify("《\(record.name)》处理完成", body: "\(Fmt.dims(record.width, record.height)) · \(Fmt.fps(record.fps))fps · \(Fmt.size(record.fileSizeBytes))")
        storageBytes = Storage.sizeOnDisk()
    }

    private func endRun() {
        isRunning = false
        isPaused = false
        showProcessing = false
        UIApplication.shared.isIdleTimerDisabled = false
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
        if !queueTasks.contains(where: { $0.state == .waiting || $0.state == .running || $0.state == .paused }) {
            banner = "队列已清空，成品都在「历史」里"
        }
        storageBytes = Storage.sizeOnDisk()
    }

    // MARK: - 体检

    func measure(recordID: UUID) async {
        guard let index = history.firstIndex(where: { $0.id == recordID }) else { return }
        let record = history[index]
        isMeasuring = true
        let report = await QCService.compare(
            source: URL(fileURLWithPath: record.sourcePath),
            output: URL(fileURLWithPath: record.outputPath)
        )
        isMeasuring = false
        guard let report else {
            banner = "体检失败：原片或成品读不到视频轨"
            return
        }
        var updated = record
        updated.report = report
        history[index] = updated
        banner = "体检完成：色差 Δ\(String(format: "%.1f", report.deltaRGB))"
    }

    func measureLatest() async {
        guard let id = history.first?.id else { return }
        await measure(recordID: id)
    }

    // MARK: - 历史

    func saveToPhotos(_ record: HistoryRecord) async {
        do {
            try await Intake.saveToPhotos(record.url)
            banner = "已存入相册"
        } catch {
            lastError = error.localizedDescription
        }
    }

    func deleteRecord(_ record: HistoryRecord) {
        try? FileManager.default.removeItem(at: record.url)
        if let thumbPath = record.thumbPath {
            try? FileManager.default.removeItem(atPath: thumbPath)
        }
        historyThumbs[record.id] = nil
        history.removeAll { $0.id == record.id }
        storageBytes = Storage.sizeOnDisk()
    }

    func clearHistory() {
        for record in history {
            try? FileManager.default.removeItem(at: record.url)
            if let thumbPath = record.thumbPath { try? FileManager.default.removeItem(atPath: thumbPath) }
        }
        history.removeAll()
        historyThumbs.removeAll()
        storageBytes = Storage.sizeOnDisk()
    }

    func clearCaches() {
        // 已完成任务的源文件没用了，删掉腾空间；队列里还没跑的原片不动
        for task in queueTasks where task.state == .done {
            try? FileManager.default.removeItem(at: task.url)
        }
        storageBytes = Storage.sizeOnDisk()
        banner = "已清理已完成任务的源文件"
    }

    // MARK: - 通知 / 触感

    func notify(_ title: String, body: String) {
        guard settings.notifyOnFinish else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            )
            center.add(request, withCompletionHandler: nil)
        }
    }

    func tap() {
        guard settings.haptics else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    // MARK: - 持久化

    private func save<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private func loadHistoryThumbs() {
        for record in history {
            guard let path = record.thumbPath, let image = UIImage(contentsOfFile: path) else { continue }
            historyThumbs[record.id] = image
        }
    }
}
