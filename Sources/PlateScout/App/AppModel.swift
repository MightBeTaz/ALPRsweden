import AppKit
import CoreGraphics
import Foundation
import Observation
import PlateScoutCore

/// One entry in the scan history.
struct ScanRecord: Identifiable, Codable, Hashable {
    enum Source: String, Codable { case camera, manual }
    var id = UUID()
    var plate: String
    var date: Date
    var source: Source
    var confidence: Double?
    var report: VehicleReport?
    /// PNG of the plate as the camera saw it (camera scans only).
    var cropPNG: Data?
    /// biluppgifter.se's "Kan tillhöra Polisen" flag, once checked.
    var police: Bool?
    /// Public facts from the vehicle page (road status, stolen report, specs).
    var facts: VehiclePageFacts?
}

/// Active police-vehicle alert (drives the red border).
struct PoliceAlert: Equatable {
    var plate: String
    var at: Date
}

enum EngineStatus: Equatable {
    case loading
    case ready(name: String)
    case unavailable(String)

    var label: String {
        switch self {
        case .loading: return "Loading engine…"
        case .ready(let name): return name
        case .unavailable: return "No engine"
        }
    }
}

/// Live numbers for the viewfinder / diagnostics window.
struct DiagnosticsState {
    var image: CGImage?
    var analysis: FrameAnalysis?
    var processedSize: CGSize = .zero
    var lastMs: Double = 0
    var processedFPS: Double = 0
    var engineName = ""
    var engineDetails: [String: String] = [:]
    var log: [String] = []
    var frozen = false
}

@MainActor
@Observable
final class AppModel {
    let preferences: PreferencesStore
    let camera = CameraManager()
    let pipeline = RecognitionPipeline()
    let police = PoliceChecker()
    @ObservationIgnored private var service: BiluppgifterService
    @ObservationIgnored private var serviceEndpoint: String

    // Main UI state
    var current: VehicleReport?
    var currentCrop: CGImage?
    var isLookingUp = false
    var lookingUpPlate: String?
    var history: [ScanRecord] = []
    var liveReadings: [PlateReading] = []
    var engineStatus: EngineStatus = .loading
    var lastError: String?

    // Police alert
    var policeAlert: PoliceAlert?
    /// Police flag per plate (true/false once checked).
    var policeStatus: [String: Bool] = [:]
    /// Public vehicle-page facts per plate (road status, stolen report, specs).
    var pageFacts: [String: VehiclePageFacts] = [:]

    // Diagnostics
    var diagnostics = DiagnosticsState()
    var diagnosticsOpen = false { didSet { syncPipelineSettings() } }

    @ObservationIgnored private var processedTimes: [CFTimeInterval] = []
    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    @ObservationIgnored private var reloadDebounce: Task<Void, Never>?
    @ObservationIgnored private var alertClearTask: Task<Void, Never>?

    var prefs: Preferences { preferences.prefs }
    var theme: Theme { Theme.make(from: preferences.prefs) }

    init() {
        let store = PreferencesStore()
        let p = store.prefs
        preferences = store
        serviceEndpoint = p.endpoint
        service = BiluppgifterService(endpoint: URL(string: p.endpoint) ?? BiluppgifterService.defaultEndpoint,
                                      cacheTTL: p.cacheMinutes * 60)
        history = HistoryStore.load()
        for rec in history {
            if let p = rec.police { policeStatus[rec.plate] = p }
            if let f = rec.facts, pageFacts[rec.plate] == nil { pageFacts[rec.plate] = f }
        }

        camera.resolution = p.resolution
        camera.autoSwitchToContinuity = p.autoSwitchToContinuity
        camera.onFrame = { @Sendable [pipeline] buffer, time in pipeline.handle(buffer, time: time) }
        camera.onActiveDeviceChange = { [weak self] device in
            guard let self, let device else { return }
            if self.preferences.prefs.cameraID != device.id { self.preferences.prefs.cameraID = device.id }
            self.applyCameraMetering()
            self.log("Camera: \(device.name) (\(device.kind.rawValue))")
        }
        pipeline.onOutput = { [weak self] output in self?.handle(output) }
        syncPipelineSettings()
        reloadEngine()
    }

    // MARK: Lifecycle

    func startScanning() {
        Task {
            guard await camera.requestAccess() else {
                lastError = "Camera access is off. Enable it in System Settings › Privacy & Security › Camera."
                return
            }
            camera.start(deviceID: prefs.cameraID)
        }
    }

    func stopScanning() { camera.stop() }

    func toggleScanning() { camera.isRunning ? stopScanning() : startScanning() }

    func selectCamera(_ id: String) {
        preferences.prefs.cameraID = id
        if camera.isRunning { camera.select(deviceID: id) } else { startScanning() }
    }

    /// Call after settings change.
    func preferencesChanged(old: Preferences, new: Preferences) {
        syncPipelineSettings()
        camera.autoSwitchToContinuity = new.autoSwitchToContinuity
        if old.resolution != new.resolution {
            camera.resolution = new.resolution
            if camera.isRunning, let id = camera.activeDevice?.id { camera.select(deviceID: id) }
        }
        if old.zoom != new.zoom || old.useROI != new.useROI || old.roi != new.roi
            || old.meterOnScanArea != new.meterOnScanArea {
            applyCameraMetering()
        }
        if old.engine != new.engine || old.openALPRPrefix != new.openALPRPrefix
            || old.country != new.country || old.region != new.region || old.sensitivity != new.sensitivity {
            scheduleEngineReload()
        }
        if old.endpoint != new.endpoint || old.cacheMinutes != new.cacheMinutes {
            rebuildService()
        }
    }

    private func rebuildService() {
        let p = prefs
        if p.endpoint != serviceEndpoint {
            serviceEndpoint = p.endpoint
            service = BiluppgifterService(endpoint: URL(string: p.endpoint) ?? BiluppgifterService.defaultEndpoint,
                                          cacheTTL: p.cacheMinutes * 60)
        } else {
            let s = service
            let ttl = p.cacheMinutes * 60
            Task { await s.setCacheTTL(ttl) }
        }
    }

    /// Digital zoom: centred on the scan area (ROI) if one is set, else the frame centre.
    var zoomTransform: ZoomTransform {
        let p = prefs
        let center = p.useROI ? CGPoint(x: p.roi.x + p.roi.width / 2, y: p.roi.y + p.roi.height / 2)
                              : CGPoint(x: 0.5, y: 0.5)
        return ZoomTransform(zoom: max(1, p.zoom), center: center)
    }

    /// Asks the camera to expose and focus on the scan area (where the camera supports it).
    func applyCameraMetering() {
        let p = prefs
        let point: CGPoint? = p.meterOnScanArea && (p.useROI || p.zoom > 1.01) ? zoomTransform.center : nil
        camera.setPointOfInterest(point)
    }

    func syncPipelineSettings() {
        let p = prefs
        var s = RecognitionPipeline.Settings()
        s.maxFPS = p.maxFPS
        s.maxWidth = p.maxProcessingWidth
        s.roi = p.useROI ? p.roi : nil
        s.allowPersonal = p.allowPersonalPlates
        s.stabilizer = p.stabilizerConfig
        s.zoom = zoomTransform
        s.enhancement = p.enhancement
        s.debugEnabled = diagnosticsOpen
        pipeline.settings = s
    }

    /// Debounced reload, so typing a path in Settings does not reload on every keystroke.
    func scheduleEngineReload() {
        reloadDebounce?.cancel()
        reloadDebounce = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            reloadEngine()
        }
    }

    func reloadEngine() {
        engineStatus = .loading
        let p = prefs
        Task.detached(priority: .userInitiated) {
            var engine: PlateEngine?
            var problem: String?
            if p.engine != .vision {
                do {
                    // Keep the full frame for detection (stock OpenALPR shrinks to 1280×720) and
                    // apply the chosen sensitivity.
                    let tuning = OpenALPRTuning(maxDetectionWidth: 3840, maxDetectionHeight: 2160,
                                                strictness: p.sensitivity.strictness)
                    engine = try OpenALPRPlateEngine(customPrefix: p.openALPRPrefix, country: p.country, region: p.region,
                                                     tuning: tuning, configDirectory: HistoryStore.directory)
                } catch {
                    problem = error.localizedDescription
                }
            }
            if engine == nil, p.engine != .openALPR {
                engine = VisionPlateEngine()
            }
            let chosen = engine
            let reason = problem
            await MainActor.run {
                self.pipeline.engine = chosen
                if let chosen {
                    self.engineStatus = .ready(name: chosen.displayName)
                    self.diagnostics.engineName = chosen.displayName
                    self.diagnostics.engineDetails = chosen.details
                    if let reason { self.log("OpenALPR unavailable, using \(chosen.displayName): \(reason)") }
                    else { self.log("Engine ready: \(chosen.displayName)") }
                } else {
                    self.engineStatus = .unavailable(reason ?? "No engine available")
                    self.log("Engine failed: \(reason ?? "unknown")")
                }
            }
        }
    }

    // MARK: Frames

    private func handle(_ output: PipelineOutput) {
        if let err = output.error { log("Frame error: \(err)") }
        liveReadings = output.analysis.readings

        processedTimes.append(output.timestamp)
        processedTimes.removeAll { output.timestamp - $0 > 2 }
        let fps = processedTimes.count > 1
            ? Double(processedTimes.count - 1) / max(0.001, (processedTimes.last! - processedTimes.first!)) : 0

        if !diagnostics.frozen {
            if let img = output.debugImage { diagnostics.image = img }
            diagnostics.analysis = output.analysis
            diagnostics.processedSize = output.processedSize
            diagnostics.lastMs = output.totalMs
            diagnostics.processedFPS = fps
        }

        for c in output.confirmations {
            log("Confirmed \(c.plate) (\(c.hits) hits, \(Int(c.averageConfidence))%)")
            if prefs.autoLookup {
                lookup(c.plate, source: .camera, confidence: c.averageConfidence, crop: output.plateCrops[c.plate])
            }
        }
    }

    // MARK: Lookup

    func manualLookup(_ text: String) {
        let cleaned = SwedishPlate.clean(text)
        guard !cleaned.isEmpty else { return }
        let plate = SwedishPlate.correct(cleaned)?.plate ?? cleaned
        lookup(plate, source: .manual, confidence: nil, crop: nil)
    }

    func lookup(_ plate: String, source: ScanRecord.Source, confidence: Double?, crop: CGImage?) {
        if source == .camera, prefs.playSound { NSSound(named: "Tink")?.play() }
        lookupTask?.cancel()
        isLookingUp = true
        lookingUpPlate = plate
        currentCrop = crop
        let service = self.service
        let options = prefs.lookupOptions
        lookupTask = Task {
            let report = await service.lookup(plate: plate, options: options)
            // Only real vehicles get a police check (misreads would just time out).
            if report.isFound { self.checkPolice(plate) }
            guard !Task.isCancelled else { return }
            self.current = report
            self.isLookingUp = false
            self.lookingUpPlate = nil
            if !report.isFound { self.log("Lookup \(plate): no vehicle found on biluppgifter.se") }
            else if !report.messages.isEmpty { self.log("Lookup \(plate): \(report.messages.joined(separator: " | "))") }
            var rec = ScanRecord(plate: plate, date: Date(), source: source, confidence: confidence,
                                 report: report, cropPNG: crop.flatMap(Self.png))
            rec.report?.owner = nil
            rec.police = self.policeStatus[plate]
            rec.facts = self.pageFacts[plate]
            self.record(rec)
        }
    }

    func rescan(_ plate: String) {
        pipeline.forget(plate)
        let s = service
        Task {
            await s.clearCache()
            lookup(plate, source: .manual, confidence: nil, crop: currentCrop)
        }
    }

    func show(_ record: ScanRecord) {
        if let r = record.report { current = r } else { lookup(record.plate, source: .manual, confidence: nil, crop: nil) }
        currentCrop = record.cropPNG.flatMap(Self.image)
    }

    private func record(_ rec: ScanRecord) {
        // Collapse repeated scans of the same plate within 5 minutes.
        if let first = history.first, first.plate == rec.plate, rec.date.timeIntervalSince(first.date) < 300 {
            history[0] = ScanRecord(id: first.id, plate: rec.plate, date: rec.date, source: rec.source,
                                    confidence: rec.confidence ?? first.confidence, report: rec.report,
                                    cropPNG: rec.cropPNG ?? first.cropPNG, police: rec.police ?? first.police)
        } else {
            history.insert(rec, at: 0)
        }
        if history.count > prefs.historyLimit { history.removeLast(history.count - prefs.historyLimit) }
        HistoryStore.save(history)
    }

    func deleteHistory(_ ids: Set<UUID>) {
        history.removeAll { ids.contains($0.id) }
        HistoryStore.save(history)
    }

    func clearHistory() {
        history.removeAll()
        HistoryStore.save(history)
    }

    // MARK: Police alert

    /// Reads biluppgifter.se's police flag for `plate` (runs alongside the lookup).
    func checkPolice(_ plate: String) {
        Task {
            let outcome = await police.check(plate)
            switch outcome {
            case .facts(let facts):
                pageFacts[plate] = facts
                policeStatus[plate] = facts.police
                if facts.police {
                    log("Police vehicle: \(plate) (biluppgifter.se: may belong to the police)")
                    if prefs.policeAlerts { raisePoliceAlert(plate) }
                }
                if facts.reportedStolen { log("Vehicle \(plate) is reported stolen on biluppgifter.se") }
                for i in history.indices where history[i].plate == plate {
                    history[i].police = facts.police
                    history[i].facts = facts
                }
                HistoryStore.save(history)
            case .verificationNeeded:
                log("Vehicle page check for \(plate) needs a one-time verification on biluppgifter.se")
            case .failed(let why):
                log("Vehicle page check for \(plate) failed: \(why)")
            }
        }
    }

    private func raisePoliceAlert(_ plate: String) {
        let isNew = policeAlert == nil
        policeAlert = PoliceAlert(plate: plate, at: Date())
        if isNew, prefs.policeSound { NSSound(named: "Sosumi")?.play() }
        alertClearTask?.cancel()
        let hold = prefs.policeAlertSeconds
        alertClearTask = Task {
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled else { return }
            policeAlert = nil
        }
    }

    func dismissPoliceAlert() {
        alertClearTask?.cancel()
        policeAlert = nil
    }

    func clearLookupCache() {
        police.clearCache()
        let s = service
        Task { await s.clearCache() }
        log("Lookup cache cleared")
    }

    // MARK: Helpers

    func log(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        diagnostics.log.append("\(f.string(from: Date()))  \(line)")
        if diagnostics.log.count > 300 { diagnostics.log.removeFirst(diagnostics.log.count - 300) }
    }

    static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    static func image(_ data: Data) -> CGImage? {
        NSBitmapImageRep(data: data)?.cgImage
    }
}

/// Persists history as JSON in ~/Library/Application Support/PlateScout/.
enum HistoryStore {
    static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PlateScout", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var url: URL { directory.appendingPathComponent("history.json") }

    static func load() -> [ScanRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var records = (try? decoder.decode([ScanRecord].self, from: data)) ?? []
        // Owner data is no longer used; drop anything saved by older versions.
        for i in records.indices { records[i].report?.owner = nil }
        return records
    }

    static func save(_ records: [ScanRecord]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
