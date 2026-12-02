import Foundation

/// Public vehicle facts read from the logged-out biluppgifter.se vehicle page
/// (the MCP API doesn't provide these). Values are the raw Swedish strings;
/// use `SwedishTerms` to show them in English. Never contains owner data.
public struct VehiclePageFacts: Codable, Hashable, Sendable {
    /// biluppgifter.se's "Kan tillhöra Polisen" flag.
    public var police: Bool
    /// True only if the page explicitly reports the vehicle as stolen/wanted.
    public var reportedStolen: Bool
    public var status: String?
    public var body: String?
    public var gearbox: String?
    public var drive: String?
    public var horsepower: String?
    public var mileage: String?
    public var soldInSweden: String?

    public init(police: Bool = false, reportedStolen: Bool = false, status: String? = nil, body: String? = nil,
                gearbox: String? = nil, drive: String? = nil, horsepower: String? = nil,
                mileage: String? = nil, soldInSweden: String? = nil) {
        self.police = police; self.reportedStolen = reportedStolen; self.status = status; self.body = body
        self.gearbox = gearbox; self.drive = drive; self.horsepower = horsepower
        self.mileage = mileage; self.soldInSweden = soldInSweden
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

    public static func body(_ s: String) -> String {
        map(s, [
            "kombi": "Estate", "sedan": "Saloon", "halvkombi": "Hatchback", "suv": "SUV", "coupé": "Coupé",
            "cabriolet": "Convertible", "skåpbil": "Van", "pickup": "Pickup", "flakbil": "Flatbed",
            "mpv": "MPV", "husbil": "Motorhome", "minibuss": "Minibus",
        ])
    }

    public static func gearbox(_ s: String) -> String {
        map(s, ["automat": "Automatic", "manuell": "Manual"])
    }

    public static func drive(_ s: String) -> String {
        map(s, ["fyrhjulsdrift": "All-wheel drive", "tvåhjulsdrift": "Two-wheel drive",
                "framhjulsdrift": "Front-wheel drive", "bakhjulsdrift": "Rear-wheel drive",
                "awd": "All-wheel drive (AWD)", "4wd": "Four-wheel drive (4WD)",
                "fwd": "Front-wheel drive (FWD)", "rwd": "Rear-wheel drive (RWD)"])
    }

    public static func yesNo(_ s: String) -> String {
        map(s, ["ja": "Yes", "nej": "No"])
    }

    /// "14 157 mil" (Swedish mil = 10 km) → "141 570 km".
    public static func mileage(_ s: String) -> String {
        let digits = s.filter(\.isNumber)
        guard s.lowercased().contains("mil"), let mil = Int(digits) else { return s }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        f.usesGroupingSeparator = true
        return "\(f.string(from: NSNumber(value: mil * 10)) ?? String(mil * 10)) km"
    }

    /// "272 HK" → "272 hp".
    public static func horsepower(_ s: String) -> String {
        let digits = s.filter(\.isNumber)
        return digits.isEmpty ? s : "\(digits) hp"
    }

    private static func map(_ s: String, _ table: [String: String]) -> String {
        let key = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return table[key] ?? s.prefix(1).uppercased() + s.dropFirst()
    }
}
