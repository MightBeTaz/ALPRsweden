import Foundation

/// Status items read from the logged-out biluppgifter.se vehicle page (the MCP
/// API doesn't provide them): police flag, stolen notice and road-use status.
/// Never contains owner data.
public struct VehiclePageFacts: Codable, Hashable, Sendable {
    /// biluppgifter.se's "Kan tillhöra Polisen" flag.
    public var police: Bool
    /// True only if the page explicitly reports the vehicle as stolen/wanted.
    public var reportedStolen: Bool
    /// Road-use status as written on the page, e.g. "I trafik" or "Avställd".
    public var status: String?

    public init(police: Bool = false, reportedStolen: Bool = false, status: String? = nil) {
        self.police = police; self.reportedStolen = reportedStolen; self.status = status
    }

    /// Road-use status, if known: true = registered for road use ("I trafik").
    public var registeredForRoadUse: Bool? {
        guard let s = status?.lowercased() else { return nil }
        if s.contains("i trafik") || s.contains("påställd") { return true }
        if s.contains("avställd") || s.contains("avregistrerad") || s.contains("avförd") || s.contains("skrotad") { return false }
        return nil
    }
}

/// Swedish → English for the values biluppgifter.se returns.
public enum SwedishTerms {
    public static func vehicleType(_ s: String) -> String {
        map(s, [
            "personbil": "Passenger car", "lätt lastbil": "Light truck", "lastbil": "Truck", "buss": "Bus",
            "motorcykel": "Motorcycle", "moped": "Moped", "husbil": "Motorhome", "husvagn": "Caravan",
            "släp": "Trailer", "släpvagn": "Trailer", "traktor": "Tractor", "epa": "A-tractor",
            "motorredskap": "Motorised equipment", "terränghjuling": "ATV", "snöskoter": "Snowmobile",
            "terrängskoter": "Snowmobile", "terrängvagn": "Off-road vehicle",
        ])
    }

    public static func colour(_ s: String) -> String {
        map(s, [
            "vit": "White", "svart": "Black", "grå": "Grey", "silver": "Silver", "blå": "Blue", "röd": "Red",
            "grön": "Green", "gul": "Yellow", "brun": "Brown", "beige": "Beige", "orange": "Orange",
            "lila": "Purple", "rosa": "Pink", "turkos": "Turquoise", "guld": "Gold", "flerfärgad": "Multicoloured",
        ])
    }

    public static func fuel(_ s: String) -> String {
        map(s, [
            "bensin": "Petrol", "diesel": "Diesel", "el": "Electric", "elhybrid": "Hybrid",
            "elhybrid bensin": "Hybrid (petrol)", "elhybrid diesel": "Hybrid (diesel)",
            "laddhybrid": "Plug-in hybrid", "laddhybrid bensin": "Plug-in hybrid (petrol)",
            "laddhybrid diesel": "Plug-in hybrid (diesel)", "gas": "Gas", "etanol": "Ethanol",
            "vätgas": "Hydrogen", "biogas": "Biogas",
        ])
    }

    public static func status(_ s: String) -> String {
        let l = s.lowercased()
        if l.contains("i trafik") { return "Registered for road use" }
        if l.contains("påställd") { return "Registered for road use" }
        if l.contains("avställd") { return "Off the road (temporarily deregistered)" }
        if l.contains("avregistrerad") || l.contains("avförd") { return "Deregistered" }
        if l.contains("skrotad") { return "Scrapped" }
        return s
    }

    private static func map(_ s: String, _ table: [String: String]) -> String {
        let key = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return table[key] ?? s.prefix(1).uppercased() + s.dropFirst()
    }
}
