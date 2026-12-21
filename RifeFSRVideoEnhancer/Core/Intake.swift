import AVFoundation
import Photos
import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 相簿导入

/// 磁盘直写式 Transferable，避免把整段视频读进内存。
struct PickedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("Pick_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

// MARK: - 本地存储

enum Storage {
    static var appSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FrameForge", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var sources: URL { sub("Sources") }
    static var thumbs: URL { sub("Thumbs") }

    /// 成品放在 Documents 下，开了文件共享后可直接在「文件」App 里取。
    static var outputs: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("帧造输出", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static func sub(_ name: String) -> URL {
        let url = appSupport.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func newSourceURL(ext: String) -> URL {
        sources.appendingPathComponent("src_\(UUID().uuidString).\(ext.isEmpty ? "mov" : ext)")
    }

    static func newOutputURL() -> URL {
        outputs.appendingPathComponent("帧造_\(timestamp()).mp4")
    }

    static func newTempVideoURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("trim_\(UUID().uuidString).mov")
    }

    static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: Date())
    }

    /// 把外部/临时文件搬进 App 自己的目录，重启后队列还能用。
    static func adopt(_ url: URL) throws -> URL {
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        let dest = newSourceURL(ext: ext)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    static func sizeOnDisk() -> Int64 {
        var total: Int64 = 0
        for root in [appSupport, outputs] {
            guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let item as URL in en {
                let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                total += Int64(size)
            }
        }
        return total
    }

    /// 清掉源文件与缩略图缓存，成品保留。
    static func clearSources() {
        for root in [sources, thumbs] {
            let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
    }
}

// MARK: - 视频工具

enum Intake {
    static func thumbnail(for url: URL, at seconds: Double = 0.2, maxSize: CGFloat = 520) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSize, height: maxSize)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.4, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.4, preferredTimescale: 600)
        if let (cg, _) = try? await generator.image(at: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) {
            return UIImage(cgImage: cg)
        }
        if let (cg, _) = try? await generator.image(at: .zero) {
            return UIImage(cgImage: cg)
        }
        return nil
    }

    /// 用 passthrough 先把选中区间切出来，再交给引擎，画质零损失。
    static func trim(url: URL, range: CMTimeRange) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw EnhancementError.encodingFailed("当前视频不支持裁剪")
        }
        let out = Storage.newTempVideoURL()
        try? FileManager.default.removeItem(at: out)
        session.outputURL = out
        session.outputFileType = .mov
        session.timeRange = range

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously {
                switch session.status {
                case .completed:
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: EnhancementError.cancelled)
                default:
                    continuation.resume(throwing: session.error ?? EnhancementError.encodingFailed("裁剪失败"))
                }
            }
        }
        return out
    }

    static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw EnhancementError.encodingFailed("相簿写入权限没开，去「设置 → 帧造 → 照片」打开即可")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
