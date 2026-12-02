import Foundation

/// Turns noisy per-frame readings into confident, de-duplicated plate events.
///
/// A plate is *confirmed* once it has been read `requiredHits` times within
/// `window` seconds with at least `minConfidence`. After a plate is confirmed it
/// is muted for `cooldown` seconds so a parked car does not trigger a new lookup
/// on every frame.
public struct PlateStabilizer: Sendable {
    public struct Config: Sendable, Equatable {
        public var requiredHits: Int
        public var window: TimeInterval
        public var minConfidence: Double
        public var cooldown: TimeInterval
        public init(requiredHits: Int = 2, window: TimeInterval = 2.0, minConfidence: Double = 75, cooldown: TimeInterval = 60) {
            self.requiredHits = requiredHits; self.window = window
            self.minConfidence = minConfidence; self.cooldown = cooldown
        }
    }

    public struct Confirmation: Sendable, Equatable {
        public var plate: String
        public var hits: Int
        public var averageConfidence: Double
    }

    public var config: Config
    private var sightings: [String: [(time: TimeInterval, confidence: Double)]] = [:]
    private var lastConfirmed: [String: TimeInterval] = [:]

    public init(config: Config = Config()) { self.config = config }

    /// Feeds one frame's readings. Returns the plates that became confirmed with this frame.
    public mutating func ingest(_ readings: [PlateReading], at now: TimeInterval) -> [Confirmation] {
        // Forget stale sightings.
        for (plate, list) in sightings {
            let kept = list.filter { now - $0.time <= config.window }
            sightings[plate] = kept.isEmpty ? nil : kept
        }

        var confirmed: [Confirmation] = []
        // One vote per plate per frame.
        var seen = Set<String>()
        for r in readings {
            guard let plate = r.plate, r.confidence >= config.minConfidence, seen.insert(plate).inserted else { continue }
            sightings[plate, default: []].append((now, r.confidence))
            guard let list = sightings[plate], list.count >= config.requiredHits else { continue }
            if let last = lastConfirmed[plate], now - last < config.cooldown { continue }
            lastConfirmed[plate] = now
            let avg = list.map(\.confidence).reduce(0, +) / Double(list.count)
            confirmed.append(Confirmation(plate: plate, hits: list.count, averageConfidence: avg))
            sightings[plate] = nil
        }
        return confirmed
    }

    /// Allows `plate` to be confirmed again immediately (e.g. user pressed "rescan").
    public mutating func forget(_ plate: String) { lastConfirmed[plate] = nil; sightings[plate] = nil }

    public mutating func reset() { sightings.removeAll(); lastConfirmed.removeAll() }
}
