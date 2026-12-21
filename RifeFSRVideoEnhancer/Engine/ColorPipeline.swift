//
//  ColorPipeline.swift
//  RifeFSRVideoEnhancer
//
//  色彩管線：從來源影格讀出真正的色彩描述，再原樣交給 AVAssetWriter。
//
//  舊版流程完全沒給 writer 任何色彩屬性，輸出檔因此缺少
//  colour primaries / transfer function / YCbCr matrix 標記。
//  播放器只能用預設矩陣去解讀色度，結果就是「亮度正常、對比正常、
//  但整體飽和度掉一截」——也就是畫面發灰、橘子變土黃的那種感覺。
//

import AVFoundation
import CoreMedia
import Foundation
import simd

enum ColorPipeline {

    /// SDR 安全預設值：BT.709 + 視頻範圍
    static let bt709: [String: String] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
    ]

    /// AVFoundation 認得的原色（primaries）
    /// 注意：`AVVideoColorPrimaries_EBU_3213` 只在 macOS 可用（API_UNAVAILABLE(ios)），不能放進來。
    private static let allowedPrimaries: Set<String> = [
        AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoColorPrimaries_SMPTE_C,
        AVVideoColorPrimaries_P3_D65,
        AVVideoColorPrimaries_ITU_R_2020
    ]

    /// AVFoundation 認得的轉移函數（transfer function）
    /// 注意：`AVVideoTransferFunction_SMPTE_240M_1995` 同樣是 macOS 專屬。
    private static let allowedTransfers: Set<String> = [
        AVVideoTransferFunction_ITU_R_709_2,
        AVVideoTransferFunction_Linear
    ]

    /// AVFoundation 認得的色度矩陣（YCbCr matrix）
    /// 注意：`AVVideoYCbCrMatrix_SMPTE_240M_1995` 也是 macOS 專屬。
    private static let allowedMatrices: Set<String> = [
        AVVideoYCbCrMatrix_ITU_R_709_2,
        AVVideoYCbCrMatrix_ITU_R_601_4,
        AVVideoYCbCrMatrix_ITU_R_2020
    ]

    /// 由來源影格的 format description 產生 writer 需要的色彩屬性。
    ///
    /// - Parameter formatDescription: `CMSampleBufferGetFormatDescription(sampleBuffer)`
    /// - Returns: 可直接放進 `AVVideoColorPropertiesKey` 的字典
    static func videoColorProperties(from formatDescription: CMFormatDescription?) -> [String: String] {
        guard let desc = formatDescription else { return bt709 }

        let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any] ?? [:]

        let rawPrimaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String
        let rawTransfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String
        let rawMatrix = extensions[kCMFormatDescriptionExtension_YCbCrMatrix as String] as? String

        // 單眼 HDR（PQ / HLG）素材目前仍走 8-bit BGRA 管線，動態範圍留不住。
        // 這種情況硬標成 HDR 只會被播放器二次拉亮，反而不如老實標成 SDR BT.709。
        if let transfer = rawTransfer,
           transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ
            || transfer == AVVideoTransferFunction_ITU_R_2100_HLG {
            return bt709
        }

        let primaries = (rawPrimaries.flatMap { allowedPrimaries.contains($0) ? $0 : nil })
            ?? AVVideoColorPrimaries_ITU_R_709_2
        let transfer = (rawTransfer.flatMap { allowedTransfers.contains($0) ? $0 : nil })
            ?? AVVideoTransferFunction_ITU_R_709_2
        let matrix = (rawMatrix.flatMap { allowedMatrices.contains($0) ? $0 : nil })
            ?? AVVideoYCbCrMatrix_ITU_R_709_2

        return [
            AVVideoColorPrimariesKey: primaries,
            AVVideoTransferFunctionKey: transfer,
            AVVideoYCbCrMatrixKey: matrix
        ]
    }

    /// 來源是否為全範圍（0-255）視訊，主要用於除錯輸出。
    static func isFullRange(from formatDescription: CMFormatDescription?) -> Bool {
        guard let desc = formatDescription,
              let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any],
              let value = extensions[kCMFormatDescriptionExtension_FullRangeVideo as String] as? Bool
        else { return false }
        return value
    }

    // MARK: - 廣色域 → sRGB 原色矩陣（線性光）

    /// P3-D65 → sRGB（D65，Bradford 已含在標準矩陣內）
    static let p3ToSRGB = simd_float3x3(
        simd_float3(1.224745, -0.042058, -0.019642),
        simd_float3(-0.224904, 1.042081, -0.078655),
        simd_float3(0.000000, -0.000000, 1.098537)
    )

    /// BT.2020 → sRGB
    static let bt2020ToSRGB = simd_float3x3(
        simd_float3(1.660227, -0.124554, -0.018155),
        simd_float3(-0.587548, 1.132926, -0.100603),
        simd_float3(-0.072839, -0.008350, 1.118998)
    )

    /// 判斷解碼出來的 RGB 數值屬於哪個色域，回傳「轉回 sRGB 原色」用的矩陣。
    ///
    /// 實測結論：`AVAssetReader` 對廣色域 / HDR 來源會 tone map 成 **Display P3** 的數值交出來。
    /// 若直接把這些數值當 BT.709 寫進檔案，播放器就會把 P3 數值當 sRGB 顯示——
    /// 這正是「亮度對、對比對、就是顏色淡了約 20%」的唯一原因。
    /// （把輸出色值當 P3 反推回 sRGB，與原片誤差僅 1/255，可確認。）
    static func primariesMatrix(from formatDescription: CMFormatDescription?) -> simd_float3x3? {
        guard let desc = formatDescription else { return nil }
        let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any] ?? [:]
        let rawPrimaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String

        guard let primaries = rawPrimaries else {
            // 沒有色彩標記：按 709 處理，不動
            return nil
        }
        if primaries == "ITU_R_709_2" || primaries == "EBU_3213"
            || primaries == "SMPTE_C" || primaries == "SMPTE_170M" {
            // 已經是 sRGB / BT.709 附近，不需要轉
            return nil
        }
        // P3-D65、ITU_R_2020 等廣色域：解碼器統一輸出 Display P3 數值
        return p3ToSRGB
    }

}
