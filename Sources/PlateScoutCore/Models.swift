import Foundation

/// A point in normalized image coordinates (0...1, origin top-left).
public struct NormalizedPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// One OCR alternative for a detected plate.
public struct PlateCandidate: Codable, Hashable, Sendable {
    public var text: String
    public var confidence: Double
    public var matchesTemplate: Bool
    public init(text: String, confidence: Double, matchesTemplate: Bool) {
        self.text = text; self.confidence = confidence; self.matchesTemplate = matchesTemplate
    }
}

/// A plate found in a single frame by a recognition engine.
public struct PlateReading: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID = UUID()
    /// Best raw text reported by the engine.
    public var rawText: String
    /// Best text after Swedish-format validation / OCR correction, if any candidate was valid.
    public var plate: String?
    public var confidence: Double
    /// Corner polygon in normalized coordinates (usually 4 points, clockwise from top-left).
    public var polygon: [NormalizedPoint]
    public var candidates: [PlateCandidate]
    public var processingTimeMs: Double

    public init(rawText: String, plate: String?, confidence: Double, polygon: [NormalizedPoint],
                candidates: [PlateCandidate], processingTimeMs: Double) {
        self.rawText = rawText; self.plate = plate; self.confidence = confidence
        self.polygon = polygon; self.candidates = candidates; self.processingTimeMs = processingTimeMs
    }

    /// Bounding box of the polygon in normalized coordinates.
    public var boundingBox: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let xs = polygon.map(\.x), ys = polygon.map(\.y)
        return (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
    }
}

/// Result of running an engine on one frame.
public struct FrameAnalysis: Sendable {
    public var readings: [PlateReading]
    public var imageWidth: Int
    public var imageHeight: Int
    public var processingTimeMs: Double
    public var rawJSON: String?
    public init(readings: [PlateReading], imageWidth: Int, imageHeight: Int, processingTimeMs: Double, rawJSON: String? = nil) {
        self.readings = readings; self.imageWidth = imageWidth; self.imageHeight = imageHeight
        self.processingTimeMs = processingTimeMs; self.rawJSON = rawJSON
    }
}

// MARK: - biluppgifter.se data

/// `structuredContent` of the `get_vehicle` MCP tool.
public struct VehicleInfo: Codable, Hashable, Sendable {
    public var regnr: String
    public var name: String?
    public var modelYear: Int?
    public var type: String?
    public var color: String?
    public var fuel: String?
    public var url: String?

    public init(regnr: String, name: String? = nil, modelYear: Int? = nil, type: String? = nil,
                color: String? = nil, fuel: String? = nil, url: String? = nil) {
        self.regnr = regnr; self.name = name; self.modelYear = modelYear; self.type = type
        self.color = color; self.fuel = fuel; self.url = url
    }

    /// First word of the name, used as make for market searches ("Volvo XC60 ..." -> "Volvo").
    public var make: String? { name?.split(separator: " ").first.map(String.init) }
}

/// `structuredContent` of the `get_vehicle_owner` MCP tool. Never contains names or addresses.
public struct OwnerInfo: Codable, Hashable, Sendable {
    public var regnr: String
    public var ownerType: String?
    public var city: String?
    public var ownedSince: String?
    public var protected: Bool?
    public var url: String?
    public var loginUrl: String?

    public init(regnr: String, ownerType: String? = nil, city: String? = nil, ownedSince: String? = nil,
                protected: Bool? = nil, url: String? = nil, loginUrl: String? = nil) {
        self.regnr = regnr; self.ownerType = ownerType; self.city = city; self.ownedSince = ownedSince
        self.protected = protected; self.url = url; self.loginUrl = loginUrl
    }

    public var ownedSinceDate: Date? {
        guard let ownedSince else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: ownedSince) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(ownedSince.prefix(10)))
    }
}

/// One ad from the `search_vehicle_classifieds` MCP tool.
public struct MarketAd: Codable, Hashable, Sendable {
    public var title: String?
    public var year: Int?
    public var mileage: String?
    public var price: String?
    public var grade: Double?
    public var level: String?
    public var levelTone: String?
    public var priceVsSimilarPct: Double?
    public var fuel: String?
    public var hp: String?
    public var seller: String?
    public var city: String?
    public var thumbnail: String?
    public var url: String?
}

public struct MarketResult: Codable, Hashable, Sendable {
    public var total: Int
    public var marketUrl: String?
    public var ads: [MarketAd]
    public init(total: Int, marketUrl: String?, ads: [MarketAd]) {
        self.total = total; self.marketUrl = marketUrl; self.ads = ads
    }
}

/// Everything known about one plate, assembled from several MCP calls.
public struct VehicleReport: Codable, Hashable, Sendable, Identifiable {
    public var id: String { plate }
    public var plate: String
    public var vehicle: VehicleInfo?
    public var owner: OwnerInfo?
    /// Current ad for this exact vehicle, if it is listed for sale.
    public var listing: MarketResult?
    /// Similar vehicles for sale (same make/model), if enabled.
    public var similar: MarketResult?
    /// Human readable problems (tool errors, network failures). Non-empty does not mean nothing was found.
    public var messages: [String]
    public var fetchedAt: Date

    public init(plate: String, vehicle: VehicleInfo? = nil, owner: OwnerInfo? = nil, listing: MarketResult? = nil,
                similar: MarketResult? = nil, messages: [String] = [], fetchedAt: Date = Date()) {
        self.plate = plate; self.vehicle = vehicle; self.owner = owner; self.listing = listing
        self.similar = similar; self.messages = messages; self.fetchedAt = fetchedAt
    }

    public var isFound: Bool { vehicle != nil }
    public var isForSale: Bool { (listing?.ads.isEmpty == false) }
    public var pageURL: URL? { (vehicle?.url ?? owner?.url).flatMap(URL.init(string:)) }
}
