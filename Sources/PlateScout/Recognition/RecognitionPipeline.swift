import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import PlateScoutCore
import QuartzCore

/// Everything produced for one processed frame. Delivered on the main queue.
struct PipelineOutput {
    var analysis: FrameAnalysis
    var confirmations: [PlateStabilizer.Confirmation]
    /// The frame exactly as it was given to the engine (only when debugging is on).
    var debugImage: CGImage?
    /// Crops of newly confirmed plates, keyed by plate text.
    var plateCrops: [String: CGImage]
    var engineName: String
    var totalMs: Double
    var processedSize: CGSize
    var timestamp: CFTimeInterval
    var error: String?
}

/// Pulls frames from the camera, throttles them, runs the active engine and
/// feeds the stabilizer. Runs on the camera's frame queue; results are posted
/// to the main queue through `onOutput`.
final class RecognitionPipeline: @unchecked Sendable {
    struct Settings {
        var maxFPS: Double = 8
        var maxWidth: Int = 1280
        var roi: NormalizedRect?
        var allowPersonal = false
        var stabilizer = PlateStabilizer.Config()
        var debugEnabled = false
        /// Digital zoom for distant plates (1 = off).
        var zoom = ZoomTransform()
        var enhancement: ImageEnhancement = .off
    }

    var onOutput: ((PipelineOutput) -> Void)?

    private let lock = NSLock()
    private var _settings = Settings()
    private var _engine: PlateEngine?
    private var _paused = false

    // Frame-queue-only state.
    private var stabilizer = PlateStabilizer()
    private let converter = FrameConverter()
    private var lastProcessed: CFTimeInterval = 0
    private var lastDebugImage: CFTimeInterval = 0

    var settings: Settings {
        get { lock.withLock { _settings } }
        set { lock.withLock { _settings = newValue } }
    }

    var engine: PlateEngine? {
        get { lock.withLock { _engine } }
        set { lock.withLock { _engine = newValue } }
    }

    var paused: Bool {
        get { lock.withLock { _paused } }
        set { lock.withLock { _paused = newValue } }
    }

    private var pendingForget: [String] = []
    private var pendingReset = false

    /// Lets a plate be confirmed again right away.
    func forget(_ plate: String) { lock.withLock { pendingForget.append(plate) } }
    func resetStabilizer() { lock.withLock { pendingReset = true } }

    /// Called on the camera frame queue.
    func handle(_ pixelBuffer: CVPixelBuffer, time: CMTime) {
        let (s, engine, paused, forget, reset): (Settings, PlateEngine?, Bool, [String], Bool) = lock.withLock {
            defer { pendingForget.removeAll(); pendingReset = false }
            return (_settings, _engine, _paused, pendingForget, pendingReset)
        }
        if reset { stabilizer.reset() }
        forget.forEach { stabilizer.forget($0) }
        stabilizer.config = s.stabilizer

        let now = CACurrentMediaTime()
        guard !paused, let engine, now - lastProcessed >= 1.0 / max(s.maxFPS, 0.5) else { return }
        lastProcessed = now

        do {
            let zooming = s.zoom.zoom > 1.01
            let crop = zooming ? s.zoom.crop : CGRect(x: 0, y: 0, width: 1, height: 1)
            let output: PipelineOutput = try converter.prepare(pixelBuffer, crop: crop, zoom: s.zoom.zoom,
                                                               maxWidth: s.maxWidth, needBGR: engine.needsBGR,
                                                               enhancement: s.enhancement) { frame in
                // When zooming, the crop itself is the scan area. OpenALPR gets the cropped pixels;
                // Vision gets the crop as its region of interest on the full frame.
                let roi: NormalizedRect? = zooming
                    ? (engine.usesPreparedPixels ? nil
                       : NormalizedRect(x: frame.crop.minX, y: frame.crop.minY, width: frame.crop.width, height: frame.crop.height))
                    : s.roi
                let local = try engine.analyze(frame, roi: roi, allowPersonal: s.allowPersonal)

                // Readings in full-frame coordinates (for overlays, stabilizer and history).
                var analysis = local
                if engine.usesPreparedPixels && zooming {
                    let c = frame.crop
                    analysis.readings = local.readings.map { r in
                        var r = r
                        r.polygon = r.polygon.map { PlatePoint(x: c.minX + $0.x * c.width, y: c.minY + $0.y * c.height) }
                        return r
                    }
                }
                let confirmations = stabilizer.ingest(analysis.readings, at: now)

                var image: CGImage?
                let wantDebug = s.debugEnabled && now - lastDebugImage >= 0.1
                if wantDebug || !confirmations.isEmpty { image = FrameConverter.makeImage(frame.bgra) }
                if wantDebug { lastDebugImage = now }

                var crops: [String: CGImage] = [:]
                if let image {
                    // `image` shows the prepared pixels, so crop with prepared-pixel coordinates.
                    let c = frame.crop
                    let source: [PlateReading] = engine.usesPreparedPixels ? local.readings
                        : analysis.readings.map { r in
                            var r = r
                            r.polygon = r.polygon.map { PlatePoint(x: ($0.x - c.minX) / c.width, y: ($0.y - c.minY) / c.height) }
                            return r
                        }
                    for c in confirmations {
                        if let r = source.first(where: { $0.plate == c.plate }), !r.polygon.isEmpty,
                           let crop = image.cropped(normalized: r.boundingBox) {
                            crops[c.plate] = crop
                        }
                    }
                }
                return PipelineOutput(analysis: analysis, confirmations: confirmations,
                                      debugImage: wantDebug ? image : nil, plateCrops: crops,
                                      engineName: engine.displayName,
                                      totalMs: (CACurrentMediaTime() - now) * 1000,
                                      processedSize: CGSize(width: frame.width, height: frame.height),
                                      timestamp: now, error: nil)
            }
            DispatchQueue.main.async { self.onOutput?(output) }
        } catch {
            let output = PipelineOutput(analysis: FrameAnalysis(readings: [], imageWidth: 0, imageHeight: 0, processingTimeMs: 0),
                                        confirmations: [], debugImage: nil, plateCrops: [:], engineName: engine.displayName,
                                        totalMs: 0, processedSize: .zero, timestamp: now, error: error.localizedDescription)
            DispatchQueue.main.async { self.onOutput?(output) }
        }
    }
}
