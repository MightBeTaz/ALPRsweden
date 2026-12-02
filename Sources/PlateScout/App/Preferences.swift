import Foundation
import Observation
import PlateScoutCore

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum FontStyle: String, Codable, CaseIterable, Identifiable {
    case standard, rounded, monospaced, serif
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum EngineChoice: String, Codable, CaseIterable, Identifiable {
    /// OpenALPR if installed, otherwise Apple Vision.
    case automatic
    case openALPR
    case vision
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return "Automatic (OpenALPR, fall back to Vision)"
        case .openALPR: return "OpenALPR only"
        case .vision: return "Apple Vision only"
        }
    }
}

enum CaptureResolution: String, Codable, CaseIterable, Identifiable {
    case hd720, hd1080, uhd4K
    var id: String { rawValue }
    var label: String {
        switch self { case .hd720: return "720p"; case .hd1080: return "1080p"; case .uhd4K: return "4K" }
    }
}

/// A rectangle in normalized (0...1, top-left origin) frame coordinates.
struct NormalizedRect: Codable, Equatable {
    var x: Double = 0.1, y: Double = 0.25, width: Double = 0.8, height: Double = 0.5
}

/// Every user setting, persisted as one JSON blob in UserDefaults.
/// New fields must have defaults so older saved blobs keep decoding.
struct Preferences: Codable, Equatable {
    // Appearance
    /// Bumped when defaults change in a way old saved settings should adopt.
    var prefsVersion: Int = 3
    var themePreset: String = ThemePreset.noir.rawValue
    /// The one accent colour (logo, icons, highlights). Set from the colour wheel in the top bar.
    var accentHex: String = "#FF8A00"
    var showIntro: Bool = true
    var appearance: AppearanceMode = .dark
    var cornerRadius: Double = 6
    var fontStyle: FontStyle = .standard
    var compact: Bool = false
    var showConfidence: Bool = true
    var sidebarCollapsed: Bool = false
    var sidebarWidth: Double = 320

    // Camera
    var cameraID: String?
    var autoSwitchToContinuity: Bool = true
    var mirrorPreview: Bool = false
    var resolution: CaptureResolution = .hd1080
    var showPreviewOverlay: Bool = true

    // Recognition
    var engine: EngineChoice = .automatic
    var openALPRPrefix: String = ""
    var country: String = "eu"
    var region: String = "se"
    var maxFPS: Double = 8
    var maxProcessingWidth: Int = 1280
    var minConfidence: Double = 75
    var requiredHits: Int = 2
    var cooldownSeconds: Double = 60
    var allowPersonalPlates: Bool = false
    var useROI: Bool = false
    var roi: NormalizedRect = NormalizedRect()

    // Lookup
    var endpoint: String = BiluppgifterService.defaultEndpoint.absoluteString
    var autoLookup: Bool = true
    var includeListing: Bool = true
    var includeSimilar: Bool = false
    var cacheMinutes: Double = 15
    var playSound: Bool = true
    var historyLimit: Int = 200

    // Police alert (reads biluppgifter.se's "Kan tillhöra Polisen" flag)
    var policeAlerts: Bool = true
    var policeAlertSeconds: Double = 20
    var policeSound: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        // Decode field by field with fallbacks, so adding settings never wipes old ones.
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func d<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
        themePreset = d(.themePreset, themePreset); accentHex = d(.accentHex, accentHex)
        showIntro = d(.showIntro, showIntro); appearance = d(.appearance, appearance)
        cornerRadius = d(.cornerRadius, cornerRadius); fontStyle = d(.fontStyle, fontStyle)
        compact = d(.compact, compact); showConfidence = d(.showConfidence, showConfidence)
        sidebarCollapsed = d(.sidebarCollapsed, sidebarCollapsed); sidebarWidth = d(.sidebarWidth, sidebarWidth)
        cameraID = (try? c.decodeIfPresent(String.self, forKey: .cameraID)) ?? nil
        autoSwitchToContinuity = d(.autoSwitchToContinuity, autoSwitchToContinuity)
        mirrorPreview = d(.mirrorPreview, mirrorPreview); resolution = d(.resolution, resolution)
        showPreviewOverlay = d(.showPreviewOverlay, showPreviewOverlay)
        engine = d(.engine, engine); openALPRPrefix = d(.openALPRPrefix, openALPRPrefix)
        country = d(.country, country); region = d(.region, region); maxFPS = d(.maxFPS, maxFPS)
        maxProcessingWidth = d(.maxProcessingWidth, maxProcessingWidth); minConfidence = d(.minConfidence, minConfidence)
        requiredHits = d(.requiredHits, requiredHits); cooldownSeconds = d(.cooldownSeconds, cooldownSeconds)
        allowPersonalPlates = d(.allowPersonalPlates, allowPersonalPlates); useROI = d(.useROI, useROI); roi = d(.roi, roi)
        endpoint = d(.endpoint, endpoint); autoLookup = d(.autoLookup, autoLookup)
        includeListing = d(.includeListing, includeListing)
        includeSimilar = d(.includeSimilar, includeSimilar); cacheMinutes = d(.cacheMinutes, cacheMinutes)
        playSound = d(.playSound, playSound); historyLimit = d(.historyLimit, historyLimit)
        policeAlerts = d(.policeAlerts, policeAlerts); policeAlertSeconds = d(.policeAlertSeconds, policeAlertSeconds)
        policeSound = d(.policeSound, policeSound)

        // v1 -> v2: adopt the dark "Noir" look.
        let version = (try? c.decodeIfPresent(Int.self, forKey: .prefsVersion)) ?? 1
        if version < 2 { themePreset = ThemePreset.noir.rawValue; appearance = .dark }
        // v3: accent is always the user's colour; reset the old unused default.
        if version < 3 { accentHex = Preferences().accentHex; cornerRadius = Preferences().cornerRadius }
        prefsVersion = 3
    }

    var lookupOptions: LookupOptions {
        // Owner data is never fetched (privacy). Police status comes from PoliceChecker.
        LookupOptions(includeOwner: false, includeListing: includeListing, includeSimilar: includeSimilar)
    }

    var stabilizerConfig: PlateStabilizer.Config {
        .init(requiredHits: requiredHits, window: 2.0, minConfidence: minConfidence, cooldown: cooldownSeconds)
    }
}

@Observable
final class PreferencesStore {
    private static let key = "PlateScout.preferences.v1"

    var prefs: Preferences {
        didSet { if prefs != oldValue { save() } }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(Preferences.self, from: data) {
            prefs = decoded
        } else {
            prefs = Preferences()
        }
        save()  // persists any migration
    }

    func resetAppearance() {
        let d = Preferences()
        prefs.themePreset = d.themePreset; prefs.accentHex = d.accentHex
        prefs.appearance = d.appearance; prefs.cornerRadius = d.cornerRadius; prefs.fontStyle = d.fontStyle
        prefs.compact = d.compact
    }

    func resetAll() { prefs = Preferences() }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
