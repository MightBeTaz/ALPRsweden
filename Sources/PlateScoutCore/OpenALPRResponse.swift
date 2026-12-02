import Foundation

/// The JSON document returned by `openalpr_recognize_rawimage` / `alpr -j`.
public struct OpenALPRResponse: Decodable, Sendable {
    public struct Point: Decodable, Sendable { public var x: Double; public var y: Double }
    public struct Candidate: Decodable, Sendable {
        public var plate: String
        public var confidence: Double
        public var matches_template: Int?
    }
    public struct Result: Decodable, Sendable {
        public var plate: String
        public var confidence: Double
        public var matches_template: Int?
        public var region: String?
        public var processing_time_ms: Double?
        public var coordinates: [Point]
        public var candidates: [Candidate]?
    }

    public var img_width: Int
    public var img_height: Int
    public var processing_time_ms: Double?
    public var results: [Result]

    public static func decode(_ json: String) throws -> OpenALPRResponse {
        try JSONDecoder().decode(OpenALPRResponse.self, from: Data(json.utf8))
    }

    /// Converts the raw OpenALPR results into normalized `PlateReading`s, choosing a
    /// Swedish-valid plate from the candidate list for each result.
    public func readings(allowPersonal: Bool = false) -> [PlateReading] {
        let w = Double(max(img_width, 1)), h = Double(max(img_height, 1))
        return results.map { r in
            var cands = (r.candidates ?? []).map {
                PlateCandidate(text: $0.plate, confidence: $0.confidence, matchesTemplate: ($0.matches_template ?? 0) == 1)
            }
            if cands.isEmpty {
                cands = [PlateCandidate(text: r.plate, confidence: r.confidence, matchesTemplate: (r.matches_template ?? 0) == 1)]
            }
            let best = SwedishPlate.best(from: cands, allowPersonal: allowPersonal)
            return PlateReading(
                rawText: r.plate,
                plate: best?.plate,
                confidence: best?.score ?? r.confidence,
                polygon: r.coordinates.map { NormalizedPoint(x: $0.x / w, y: $0.y / h) },
                candidates: cands,
                processingTimeMs: r.processing_time_ms ?? 0
            )
        }
    }

    public func analysis(allowPersonal: Bool = false, rawJSON: String? = nil) -> FrameAnalysis {
        FrameAnalysis(readings: readings(allowPersonal: allowPersonal), imageWidth: img_width,
                      imageHeight: img_height, processingTimeMs: processing_time_ms ?? 0, rawJSON: rawJSON)
    }
}
