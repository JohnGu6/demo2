import Foundation

struct OutputEstimate {
    var width: Int
    var height: Int
    var fps: Double
    var bytes: Int64
    var bitrate: Double
    var upscaleDisabled: Bool
}

enum Estimator {
    static func output(
        options: TaskOptions,
        width: Int,
        height: Int,
        fps: Double,
        duration: Double
    ) -> OutputEstimate {
        let engine = options.engineOptions(rawWidth: width, rawHeight: height, sourceFPS: fps)
        let dims = engine.outputDisplayDimensions(displayWidth: width, displayHeight: height)
        let outputFPS = engine.outputFPS(for: fps)
        let raw = Double(dims.width * dims.height) * min(outputFPS, 120.0) * options.bitrate.scale
        let bitrate = min(max(raw, 12_000_000), 200_000_000)
        let bytes = Int64(bitrate * max(duration, 0.1) / 8.0)
        return OutputEstimate(
            width: dims.width,
            height: dims.height,
            fps: outputFPS,
            bytes: bytes,
            bitrate: bitrate,
            upscaleDisabled: options.superRes != .off && !engine.enableFsr
        )
    }
}
