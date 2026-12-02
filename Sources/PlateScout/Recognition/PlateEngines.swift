import CoreGraphics
import Foundation
import PlateScoutCore
import Vision

/// A recognition backend.
protocol PlateEngine: AnyObject {
    var displayName: String { get }
    /// Extra details shown in the viewfinder (library path, config, ...).
    var details: [String: String] { get }
    var needsBGR: Bool { get }
    /// True if readings are relative to the prepared (cropped) pixels; false if the
    /// engine already reports full-frame coordinates.
    var usesPreparedPixels: Bool { get }
    func analyze(_ frame: PreparedFrame, roi: NormalizedRect?, allowPersonal: Bool) throws -> FrameAnalysis
}

// MARK: - OpenALPR

final class OpenALPRPlateEngine: PlateEngine {
    let recognizer: OpenALPRRecognizer
    var displayName: String { "OpenALPR" }
    var needsBGR: Bool { true }
    var usesPreparedPixels: Bool { true }
    var details: [String: String] {
        ["Library": recognizer.installation.library,
         "Config": recognizer.installation.config,
         "Runtime data": recognizer.installation.runtimeData,
         "Country / region": "\(recognizer.country) / \(recognizer.region)"]
    }

    init(customPrefix: String?, country: String, region: String, tuning: OpenALPRTuning, configDirectory: URL) throws {
        recognizer = try OpenALPRRecognizer(customPrefix: customPrefix, country: country, region: region,
                                            tuning: tuning, configDirectory: configDirectory)
    }

    func analyze(_ frame: PreparedFrame, roi: NormalizedRect?, allowPersonal: Bool) throws -> FrameAnalysis {
        guard let bgr = frame.bgr else { return FrameAnalysis(readings: [], imageWidth: frame.width, imageHeight: frame.height, processingTimeMs: 0) }
        var pixelROI: (x: Int, y: Int, width: Int, height: Int)?
        if let roi {
            pixelROI = (Int(roi.x * Double(frame.width)), Int(roi.y * Double(frame.height)),
                        Int(roi.width * Double(frame.width)), Int(roi.height * Double(frame.height)))
        }
        return try recognizer.analyzeBGR(bgr, width: frame.width, height: frame.height, roi: pixelROI, allowPersonal: allowPersonal)
    }
}

// MARK: - Apple Vision fallback

/// Uses Apple's on-device text recognition and keeps strings that look like
/// Swedish plates. No plate detector, so it is less precise than OpenALPR, but
/// it needs nothing installed.
final class VisionPlateEngine: PlateEngine {
    var displayName: String { "Apple Vision" }
    var needsBGR: Bool { false }
    var usesPreparedPixels: Bool { false }
    var details: [String: String] { ["Mode": accurate ? "Accurate" : "Fast", "Note": "Text recognition + Swedish plate filter"] }
    var accurate = true

    func analyze(_ frame: PreparedFrame, roi: NormalizedRect?, allowPersonal: Bool) throws -> FrameAnalysis {
        let start = CFAbsoluteTimeGetCurrent()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.02
        if let roi {
            // Vision uses a bottom-left origin.
            request.regionOfInterest = CGRect(x: roi.x, y: 1 - roi.y - roi.height, width: roi.width, height: roi.height)
        }
        let handler = VNImageRequestHandler(cvPixelBuffer: frame.pixelBuffer, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        var readings: [PlateReading] = []

        func polygon(_ o: VNRecognizedTextObservation) -> [PlatePoint] {
            // Convert to full-image normalized coordinates with a top-left origin.
            func map(_ p: CGPoint) -> PlatePoint {
                var x = p.x, y = p.y
                if let roi {
                    x = roi.x + x * roi.width
                    y = (1 - roi.y - roi.height) + y * roi.height
                }
                return PlatePoint(x: x, y: 1 - y)
            }
            return [map(o.topLeft), map(o.topRight), map(o.bottomRight), map(o.bottomLeft)]
        }

        func reading(from cands: [PlateCandidate], poly: [PlatePoint]) -> PlateReading? {
            guard let best = SwedishPlate.best(from: cands, allowPersonal: allowPersonal) else { return nil }
            return PlateReading(rawText: cands.first?.text ?? best.plate, plate: best.plate, confidence: best.score,
                                polygon: poly, candidates: cands, processingTimeMs: 0)
        }

        var used = Set<Int>()
        for (i, o) in observations.enumerated() {
            let cands = o.topCandidates(5).map { PlateCandidate(text: $0.string, confidence: Double($0.confidence) * 100, matchesTemplate: false) }
            if let r = reading(from: cands, poly: polygon(o)) { readings.append(r); used.insert(i) }
        }

        // Plates are sometimes split into "ABC" and "123": try joining neighbours on one line.
        for (i, a) in observations.enumerated() where !used.contains(i) {
            for (j, b) in observations.enumerated() where j != i && !used.contains(j) {
                let ab = a.boundingBox, bb = b.boundingBox
                let sameLine = abs(ab.midY - bb.midY) < ab.height * 0.5
                let gap = bb.minX - ab.maxX
                guard sameLine, gap > -ab.height * 0.2, gap < ab.height * 1.5,
                      let ta = a.topCandidates(1).first, let tb = b.topCandidates(1).first else { continue }
                let cand = PlateCandidate(text: ta.string + tb.string,
                                          confidence: Double(min(ta.confidence, tb.confidence)) * 100, matchesTemplate: false)
                let pa = polygon(a), pb = polygon(b)
                if let r = reading(from: [cand], poly: [pa[0], pb[1], pb[2], pa[3]]) {
                    readings.append(r); used.insert(i); used.insert(j)
                }
            }
        }

        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
        return FrameAnalysis(readings: readings, imageWidth: CVPixelBufferGetWidth(frame.pixelBuffer),
                             imageHeight: CVPixelBufferGetHeight(frame.pixelBuffer), processingTimeMs: ms,
                             rawJSON: observations.map { $0.topCandidates(1).first?.string ?? "" }.joined(separator: "\n"))
    }
}
