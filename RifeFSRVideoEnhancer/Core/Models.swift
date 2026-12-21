import AVFoundation
import SwiftUI

// MARK: - 外观

enum Appearance: String, CaseIterable, Identifiable, Codable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - 超分方式

enum SuperResChoice: String, CaseIterable, Identifiable, Codable {
    case off, fsr, metal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "关"
        case .fsr: return "FSR1"
        case .metal: return "MetalFX"
        }
    }

    var detail: String {
        switch self {
        case .off: return "只做补帧，保留原始分辨率"
        case .fsr: return "EASU 边缘重建 + RCAS 锐化，通用性最好"
        case .metal: return "Apple 原生硬件超分，速度更快"
        }
    }
}

// MARK: - 码率档

enum BitrateQuality: Int, CaseIterable, Identifiable, Codable {
    case slim = 0, standard = 1, high = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .slim: return "省空间"
        case .standard: return "标准"
        case .high: return "高码率"
        }
    }

    /// bit / pixel / frame，直接喂给编码器。
    var scale: Double {
        switch self {
        case .slim: return 0.10
        case .standard: return 0.16
        case .high: return 0.22
        }
    }

    var hint: String {
        switch self {
        case .slim: return "体积约为标准档的 60%"
        case .standard: return "1080p60 约 20 Mbps"
        case .high: return "大色块与渐变最稳，体积最大"
        }
    }
}

// MARK: - 单个任务的参数

struct TaskOptions: Codable, Equatable {
    /// nil 表示不补帧；“保持原帧率”
    var rifeTargetFPS: Int? = 60
    var superRes: SuperResChoice = .fsr
    var upscaleFactor: Double = 2.0
    var bitrate: BitrateQuality = .standard
    /// nil = 不限制输出长边
    var maxEdge: Int? = nil

    var summary: String {
        var parts: [String] = []
        parts.append(rifeTargetFPS.map { "补帧 \($0)" } ?? "不补帧")
        if superRes == .off {
            parts.append("不超分")
        } else {
            parts.append("\(superRes.title) \(String(format: "%.1fx", upscaleFactor))")
        }
        parts.append(bitrate.title)
        return parts.joined(separator: " · ")
    }

    /// 按当前设置换算成引擎参数。
    func engineOptions(rawWidth: Int, rawHeight: Int, sourceFPS: Double) -> EnhancementOptions {
        var options = EnhancementOptions()

        // 补帧：把“目标帧率”折算成整数倍，受 120fps 上限约束
        if let target = rifeTargetFPS, target > Int(sourceFPS.rounded()) {
            let valid = EnhancementOptions.validMultipliers(for: sourceFPS)
            let ideal = Double(target) / max(sourceFPS, 1)
            if let pick = valid.min(by: { abs(Double($0) - ideal) < abs(Double($1) - ideal) }) {
                options.enableRife = true
                options.rifeMultiplier = pick
            }
        }

        // 超分：按输出长边上限选倍数，超了就退到 1.5x，再超就干脆不超分
        if superRes != .off {
            var factor = upscaleFactor
            if let cap = maxEdge {
                let longEdge = Double(max(rawWidth, rawHeight))
                while factor > 1.01 && longEdge * factor > Double(cap) + 0.5 {
                    factor = factor > 1.6 ? 1.5 : 1.0
                }
            }
            if factor >= 1.4 {
                options.enableFsr = true
                options.upscaleAlgorithm = (superRes == .metal && MetalEnhancerContext.isMetalFXSupportedOnDevice)
                    ? .appleMetalFX
                    : .amdFsr1
                options.fsrScale = factor >= 1.9 ? .x2_0 : .x1_5
            }
        }

        options.bitrateScale = bitrate.scale
        return options
    }
}

// MARK: - 任务状态

enum TaskState: String, Codable {
    case waiting, running, done, failed, paused

    var title: String {
        switch self {
        case .waiting: return "排队中"
        case .running: return "处理中"
        case .done: return "已完成"
        case .failed: return "失败"
        case .paused: return "已暂停"
        }
    }

    var color: Color {
        switch self {
        case .waiting: return Ink.tertiary
        case .running: return Ink.blue
        case .done: return Ink.mint
        case .failed: return Ink.rose
        case .paused: return Ink.amber
        }
    }
}

// MARK: - 队列任务

struct QueueTask: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var sourcePath: String
    var name: String
    var durationSeconds: Double
    var fps: Double
    var width: Int
    var height: Int
    var hasAudio: Bool
    var options: TaskOptions
    /// 裁剪区间（秒）；trimEnd <= trimStart 表示整段
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var state: TaskState = .waiting
    var errorText: String? = nil
    var createdAt: Date = Date()

    var url: URL { URL(fileURLWithPath: sourcePath) }

    var trimRange: CMTimeRange? {
        guard trimEnd > trimStart + 0.2 else { return nil }
        return CMTimeRange(
            start: CMTime(seconds: trimStart, preferredTimescale: 600),
            duration: CMTime(seconds: trimEnd - trimStart, preferredTimescale: 600)
        )
    }

    var effectiveDuration: Double {
        trimRange == nil ? durationSeconds : max(0.2, trimEnd - trimStart)
    }

    var specText: String {
        "\(Fmt.dims(width, height)) · \(Fmt.fps(fps))fps · \(Fmt.duration(effectiveDuration))"
    }
}

// MARK: - 质量体检报告

struct QCReport: Codable, Equatable {
    var sourcePrimaries: String
    var outputPrimaries: String
    var sourceSaturation: Double
    var outputSaturation: Double
    var sourceTopRGB: [Int]
    var outputTopRGB: [Int]
    var deltaRGB: Double
    var deltaSaturation: Double
    var measuredFrames: Int
    var createdAt: Date = Date()

    var rgbText: String {
        "\(outputTopRGB.first ?? 0)/\(outputTopRGB.count > 1 ? outputTopRGB[1] : 0)/\(outputTopRGB.count > 2 ? outputTopRGB[2] : 0)"
    }

    var sourceRGBText: String {
        "\(sourceTopRGB.first ?? 0)/\(sourceTopRGB.count > 1 ? sourceTopRGB[1] : 0)/\(sourceTopRGB.count > 2 ? sourceTopRGB[2] : 0)"
    }

    /// 色差判定：Δ≤3 基本看不出，Δ≤8 可接受，再大就要查。
    var grade: String {
        if deltaRGB <= 3.0 { return "一致" }
        if deltaRGB <= 8.0 { return "轻微偏移" }
        return "明显偏色"
    }

    var gradeColor: Color {
        if deltaRGB <= 3.0 { return Ink.mint }
        if deltaRGB <= 8.0 { return Ink.amber }
        return Ink.rose
    }

    var advice: String {
        if deltaRGB <= 3.0 {
            return "色彩还原正常，和原片逐像素比对误差在 3/255 以内，可以放心发。"
        }
        if deltaRGB <= 8.0 {
            return "有轻微偏移，多是编码器色度抽样导致。对颜色敏感的素材建议把码率调到「高码率」再跑一次。"
        }
        return "偏色明显。先确认原片色域标签（P3 / BT.2020），若原片是 P3 而预览工具按 sRGB 显示，属于播放器差异，可忽略。"
    }
}

// MARK: - 历史记录

struct HistoryRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var outputPath: String
    var thumbPath: String? = nil
    var width: Int
    var height: Int
    var fps: Double
    var durationSeconds: Double
    var fileSizeBytes: Int64
    var elapsedSeconds: Double
    var optionsSummary: String
    var sourcePath: String
    var report: QCReport? = nil
    var createdAt: Date = Date()

    var url: URL { URL(fileURLWithPath: outputPath) }

    var bitrateMbps: Double {
        guard durationSeconds > 0 else { return 0 }
        return Double(fileSizeBytes) * 8.0 / durationSeconds / 1_000_000.0
    }

    var specText: String {
        "\(Fmt.dims(width, height)) · \(Fmt.fps(fps))fps · \(String(format: "%.1f Mbps", bitrateMbps))"
    }
}

// MARK: - 设置

struct AppPreferences: Codable, Equatable {
    var appearance: Appearance = .system
    var saveToPhotos: Bool = true
    var notifyOnFinish: Bool = true
    var autoQC: Bool = true
    var keepAwake: Bool = true
    var defaultOptions = TaskOptions()
    var haptics: Bool = true
}
