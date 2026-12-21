import AVFoundation
import CoreGraphics
import Foundation
import UIKit

/// 质量体检：从原片与成品各抽几帧，量同一块高饱和区域的平均值，用色差判断“有没有掉色”。
/// 只做客观测量，不做主观打分。
enum QCService {

    private struct FrameStat {
        var mean: (Double, Double, Double)
        var saturation: Double
        var top: (Double, Double, Double)
    }

    static func compare(source: URL, output: URL) async -> QCReport? {
        let sourceFrames = await sample(url: source)
        let outputFrames = await sample(url: output)
        guard !sourceFrames.isEmpty, !outputFrames.isEmpty else { return nil }

        func average(_ frames: [FrameStat]) -> (mean: (Double, Double, Double), sat: Double, top: (Double, Double, Double)) {
            let n = Double(frames.count)
            var r = 0.0, g = 0.0, b = 0.0, s = 0.0, tr = 0.0, tg = 0.0, tb = 0.0
            for f in frames {
                r += f.mean.0; g += f.mean.1; b += f.mean.2
                s += f.saturation
                tr += f.top.0; tg += f.top.1; tb += f.top.2
            }
            return ((r / n, g / n, b / n), s / n, (tr / n, tg / n, tb / n))
        }

        let src = average(sourceFrames)
        let out = average(outputFrames)

        let delta = max(
            abs(src.top.0 - out.top.0),
            abs(src.top.1 - out.top.1),
            abs(src.top.2 - out.top.2)
        )

        let sourcePrimaries = await primariesLabel(source)
        let outputPrimaries = await primariesLabel(output)

        return QCReport(
            sourcePrimaries: sourcePrimaries,
            outputPrimaries: outputPrimaries,
            sourceSaturation: src.sat,
            outputSaturation: out.sat,
            sourceTopRGB: [Int(src.top.0.rounded()), Int(src.top.1.rounded()), Int(src.top.2.rounded())],
            outputTopRGB: [Int(out.top.0.rounded()), Int(out.top.1.rounded()), Int(out.top.2.rounded())],
            deltaRGB: (delta * 10).rounded() / 10,
            deltaSaturation: ((out.sat - src.sat) * 1000).rounded() / 1000,
            measuredFrames: min(sourceFrames.count, outputFrames.count)
        )
    }

    static func primariesLabel(_ url: URL) async -> String {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let descriptions = try? await track.load(.formatDescriptions),
              let first = descriptions.first,
              let extensions = CMFormatDescriptionGetExtensions(first) as? [String: Any] else {
            return "未标注"
        }
        let raw = (extensions["ColorPrimaries"] as? String) ?? ""
        let upper = raw.uppercased()
        if upper.contains("2020") { return "BT.2020" }
        if upper.contains("P3") { return "Display P3" }
        if upper.contains("709") { return "BT.709" }
        if upper.contains("601") || upper.contains("SMPTE_C") { return "BT.601" }
        return raw.isEmpty ? "未标注" : raw
    }

    // MARK: - 采样

    private static func sample(url: URL) async -> [FrameStat] {
        let asset = AVURLAsset(url: url)
        guard (try? await asset.loadTracks(withMediaType: .video).first) != nil else { return [] }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        guard duration.isFinite, duration > 0.2 else { return [] }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        // 原片与成品时长不同（补帧不改时长，裁剪会改），都用相对位置取帧
        let fractions: [Double] = [0.15, 0.45, 0.75]
        var stats: [FrameStat] = []
        for fraction in fractions {
            let seconds = max(0.05, duration * fraction)
            guard let (cg, _) = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) else { continue }
            if let stat = measure(cg) { stats.append(stat) }
        }
        return stats
    }

    private static func measure(_ image: CGImage) -> FrameStat? {
        let side = 64
        var buffer = [UInt8](repeating: 0, count: side * side * 4)

        let drawn: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let context = CGContext(
                    data: base,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var sumR = 0.0, sumG = 0.0, sumB = 0.0, sumSat = 0.0
        var samples: [(Double, Double, Double, Double)] = []
        samples.reserveCapacity(side * side)

        for index in stride(from: 0, to: buffer.count, by: 4) {
            let r = Double(buffer[index])
            let g = Double(buffer[index + 1])
            let b = Double(buffer[index + 2])
            let maxV = max(r, max(g, b))
            let minV = min(r, min(g, b))
            let sat = maxV > 1 ? (maxV - minV) / maxV : 0
            sumR += r; sumG += g; sumB += b; sumSat += sat
            samples.append((sat, r, g, b))
        }

        let count = Double(samples.count)
        guard count > 0 else { return nil }

        let sorted = samples.sorted { $0.0 > $1.0 }
        let topCount = max(1, sorted.count / 10)
        var topR = 0.0, topG = 0.0, topB = 0.0
        for i in 0..<topCount {
            topR += sorted[i].1; topG += sorted[i].2; topB += sorted[i].3
        }
        let n = Double(topCount)

        return FrameStat(
            mean: (sumR / count, sumG / count, sumB / count),
            saturation: sumSat / count,
            top: (topR / n, topG / n, topB / n)
        )
    }
}
