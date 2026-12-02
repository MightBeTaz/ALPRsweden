import XCTest
@testable import PlateScoutCore

final class SwedishPlateTests: XCTestCase {
    func testValidFormats() {
        XCTAssertTrue(SwedishPlate.isValid("ABC123"))
        XCTAssertTrue(SwedishPlate.isValid("ABC12D"))
        XCTAssertFalse(SwedishPlate.isValid("ABC12O"), "O is not used in the last position")
        XCTAssertFalse(SwedishPlate.isValid("AIC123"), "I is never used")
        XCTAssertFalse(SwedishPlate.isValid("AB123C"))
        XCTAssertFalse(SwedishPlate.isValid("ABC1234"))
    }

    func testCorrection() {
        XCTAssertEqual(SwedishPlate.correct("A8C 12D")?.plate, "ABC12D")
        XCTAssertEqual(SwedishPlate.correct("ABCI2D")?.plate, "ABC12D")
        XCTAssertEqual(SwedishPlate.correct("ABC1ZD")?.plate, "ABC12D")
        XCTAssertEqual(SwedishPlate.correct("abc-123")?.corrections, 0)
        XCTAssertEqual(SwedishPlate.correct("KLM2B4")?.plate, "KLM284")
        XCTAssertEqual(SwedishPlate.correct("ABC12O")?.plate, "ABC120")
        XCTAssertNil(SwedishPlate.correct("KL234"))
    }

    func testBestPrefersExactHighConfidence() {
        let cands = [
            PlateCandidate(text: "ABC12D", confidence: 91.8, matchesTemplate: true),
            PlateCandidate(text: "ABCI2D", confidence: 84.6, matchesTemplate: false),
            PlateCandidate(text: "ABC120", confidence: 80.7, matchesTemplate: true),
        ]
        XCTAssertEqual(SwedishPlate.best(from: cands)?.plate, "ABC12D")
    }

    func testPersonalPlatesOnlyWhenAllowed() {
        let cands = [PlateCandidate(text: "TAZ", confidence: 90, matchesTemplate: false)]
        XCTAssertNil(SwedishPlate.best(from: cands))
        XCTAssertEqual(SwedishPlate.best(from: cands, allowPersonal: true)?.plate, "TAZ")
    }

    func testFormatted() {
        XCTAssertEqual(SwedishPlate.formatted("ABC12D"), "ABC 12D")
    }
}

final class OpenALPRResponseTests: XCTestCase {
    func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testParsesRealOpenALPROutput() throws {
        let resp = try OpenALPRResponse.decode(fixture("openalpr-se1.json"))
        XCTAssertEqual(resp.img_width, 1280)
        let readings = resp.readings()
        XCTAssertEqual(readings.count, 1)
        XCTAssertEqual(readings[0].plate, "ABC12D")
        XCTAssertEqual(readings[0].polygon.count, 4)
        XCTAssertEqual(readings[0].polygon[0].x, 419.0 / 1280.0, accuracy: 1e-9)
        XCTAssertGreaterThan(readings[0].candidates.count, 1)
    }

    func testSecondFixture() throws {
        let r = try OpenALPRResponse.decode(fixture("openalpr-se2.json")).readings()
        XCTAssertEqual(r.first?.plate, "KLM234")
    }
}

final class PlateStabilizerTests: XCTestCase {
    func reading(_ plate: String, _ conf: Double = 90) -> PlateReading {
        PlateReading(rawText: plate, plate: plate, confidence: conf, polygon: [], candidates: [], processingTimeMs: 0)
    }

    func testRequiresTwoHitsAndCoolsDown() {
        var s = PlateStabilizer(config: .init(requiredHits: 2, window: 2, minConfidence: 75, cooldown: 30))
        XCTAssertTrue(s.ingest([reading("ABC123")], at: 0).isEmpty)
        XCTAssertEqual(s.ingest([reading("ABC123")], at: 0.5).map(\.plate), ["ABC123"])
        XCTAssertTrue(s.ingest([reading("ABC123")], at: 1).isEmpty)
        XCTAssertTrue(s.ingest([reading("ABC123")], at: 1.5).isEmpty, "muted during cooldown")
        XCTAssertTrue(s.ingest([reading("ABC123")], at: 40).isEmpty)
        XCTAssertEqual(s.ingest([reading("ABC123")], at: 40.5).map(\.plate), ["ABC123"])
    }

    func testWindowExpiresAndLowConfidenceIgnored() {
        var s = PlateStabilizer(config: .init(requiredHits: 2, window: 1, minConfidence: 75, cooldown: 30))
        _ = s.ingest([reading("ABC123")], at: 0)
        XCTAssertTrue(s.ingest([reading("ABC123")], at: 5).isEmpty)
        XCTAssertTrue(s.ingest([reading("XYZ789", 50)], at: 5.1).isEmpty)
        XCTAssertTrue(s.ingest([reading("XYZ789", 50)], at: 5.2).isEmpty)
    }
}

final class MCPParsingTests: XCTestCase {
    func data(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testSSEParser() {
        let payloads = SSEParser.dataPayloads(in: "event: message\ndata: {\"a\":1}\n\ndata: x\ndata: y\n\n")
        XCTAssertEqual(payloads, ["{\"a\":1}", "x\ny"])
    }

    func testVehicleStructuredContent() throws {
        let result = try MCPClient.extractResult(from: data("mcp-get_vehicle.sse"), contentType: "text/event-stream", id: 3)
        let sc = try JSONSerialization.data(withJSONObject: try XCTUnwrap(result["structuredContent"]))
        let v = try JSONDecoder().decode(VehicleInfo.self, from: sc)
        XCTAssertEqual(v.name, "Dodge B300 Maxivan")
        XCTAssertEqual(v.modelYear, 1977)
        XCTAssertEqual(v.make, "Dodge")
        XCTAssertEqual(v.type, "Lätt lastbil")
    }

    func testOwnerStructuredContent() throws {
        let result = try MCPClient.extractResult(from: data("mcp-get_vehicle_owner.sse"), contentType: "text/event-stream", id: 4)
        let sc = try JSONSerialization.data(withJSONObject: try XCTUnwrap(result["structuredContent"]))
        let o = try JSONDecoder().decode(OwnerInfo.self, from: sc)
        XCTAssertEqual(o.ownerType, "Företag")
        XCTAssertEqual(o.city, "Pajala")
        XCTAssertNotNil(o.ownedSinceDate)
    }

    func testClassifieds() throws {
        let result = try MCPClient.extractResult(from: data("mcp-classifieds-search.sse"), contentType: "text/event-stream", id: 5)
        let sc = try JSONSerialization.data(withJSONObject: try XCTUnwrap(result["structuredContent"]))
        let m = try JSONDecoder().decode(MarketResult.self, from: sc)
        XCTAssertGreaterThan(m.total, 0)
        XCTAssertFalse(m.ads.isEmpty)

        let none = try MCPClient.extractResult(from: data("mcp-classifieds-none.sse"), contentType: "text/event-stream", id: 6)
        let sc2 = try JSONSerialization.data(withJSONObject: try XCTUnwrap(none["structuredContent"]))
        XCTAssertEqual(try JSONDecoder().decode(MarketResult.self, from: sc2).ads.count, 0)
    }

    func testToolErrorFlag() throws {
        let result = try MCPClient.extractResult(from: data("mcp-not-found.sse"), contentType: "text/event-stream", id: 3)
        XCTAssertEqual(result["isError"] as? Bool, true)
    }

    func testWrongIDThrows() throws {
        XCTAssertThrowsError(try MCPClient.extractResult(from: data("mcp-get_vehicle.sse"), contentType: "text/event-stream", id: 99))
    }
}

/// Hits the real biluppgifter.se MCP server. Opt-in: `PLATESCOUT_LIVE_TESTS=1 swift test`.
final class LiveMCPTests: XCTestCase {
    func testLiveLookup() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PLATESCOUT_LIVE_TESTS"] == "1", "live tests disabled")
        let service = BiluppgifterService()
        let report = await service.lookup(plate: "KLM234", options: LookupOptions(includeOwner: true, includeListing: true, includeSimilar: true))
        XCTAssertTrue(report.isFound, report.messages.joined(separator: "; "))
        XCTAssertNotNil(report.owner)
        XCTAssertNotNil(report.listing)
        let missing = await service.lookup(plate: "ABC123")
        XCTAssertFalse(missing.isFound)
        XCTAssertFalse(missing.messages.isEmpty)
    }
}

/// Runs the real OpenALPR library through the C shim.
/// Opt-in: `PLATESCOUT_OPENALPR_PREFIX=~/.platescout/openalpr swift test`.
final class OpenALPRIntegrationTests: XCTestCase {
    func testRecognizesSyntheticSwedishPlate() throws {
        guard let prefix = ProcessInfo.processInfo.environment["PLATESCOUT_OPENALPR_PREFIX"] else {
            throw XCTSkip("set PLATESCOUT_OPENALPR_PREFIX to run")
        }
        let alpr = try OpenALPRRecognizer(customPrefix: prefix)
        let url = try XCTUnwrap(Bundle.module.url(forResource: "plate-ABC12D", withExtension: "ppm", subdirectory: "Fixtures"))
        let (bgr, w, h) = try Self.loadPPMasBGR(url)
        let analysis = try bgr.withUnsafeBufferPointer { try alpr.analyzeBGR($0.baseAddress!, width: w, height: h) }
        XCTAssertEqual(analysis.readings.first?.plate, "ABC12D", analysis.rawJSON ?? "")

        // ROI that excludes the plate -> nothing found.
        let none = try bgr.withUnsafeBufferPointer { try alpr.analyzeBGR($0.baseAddress!, width: w, height: h, roi: (0, 0, w, 40)) }
        XCTAssertTrue(none.readings.isEmpty)
    }

    static func loadPPMasBGR(_ url: URL) throws -> ([UInt8], Int, Int) {
        let data = try Data(contentsOf: url)
        // Header: "P6\n<w> <h>\n<max>\n"
        var fields: [String] = [], idx = data.startIndex, token = ""
        while fields.count < 4 {
            let ch = Character(UnicodeScalar(data[idx])); idx += 1
            if ch.isWhitespace { if !token.isEmpty { fields.append(token); token = "" } } else { token.append(ch) }
        }
        let w = Int(fields[1])!, h = Int(fields[2])!
        var px = [UInt8](data[idx..<(idx + w * h * 3)])
        for i in stride(from: 0, to: px.count, by: 3) { px.swapAt(i, i + 2) }  // RGB -> BGR
        return (px, w, h)
    }
}

final class SwedishTermsTests: XCTestCase {
    func testTranslations() {
        XCTAssertEqual(SwedishTerms.vehicleType("Personbil"), "Passenger car")
        XCTAssertEqual(SwedishTerms.vehicleType("Lätt lastbil"), "Light truck")
        XCTAssertEqual(SwedishTerms.colour("flerfärgad"), "Multicoloured")
        XCTAssertEqual(SwedishTerms.colour("svart"), "Black")
        XCTAssertEqual(SwedishTerms.fuel("Bensin"), "Petrol")
        XCTAssertEqual(SwedishTerms.fuel("Laddhybrid"), "Plug-in hybrid")
        XCTAssertEqual(SwedishTerms.status("I trafik"), "Registered for road use")
        XCTAssertEqual(SwedishTerms.status("Avställd"), "Off the road (temporarily deregistered)")
        XCTAssertEqual(SwedishTerms.vehicleType("Okänd"), "Okänd", "unknown values pass through")
    }

    func testRoadUse() {
        XCTAssertEqual(VehiclePageFacts(status: "I trafik").registeredForRoadUse, true)
        XCTAssertEqual(VehiclePageFacts(status: "Avställd").registeredForRoadUse, false)
        XCTAssertNil(VehiclePageFacts().registeredForRoadUse)
    }
}


final class OpenALPRTuningTests: XCTestCase {
    func testWritesOverrides() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ps-tune-\(UUID().uuidString)")
        let base = dir.appendingPathComponent("base.conf")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "; comment\nruntime_dir = /x\nmax_detection_input_width = 1280\ndetection_strictness = 3\n"
            .write(to: base, atomically: true, encoding: .utf8)
        let inst = OpenALPRInstallation(prefix: "/x", library: "/x/lib", config: base.path, runtimeData: "/x/rt")
        let path = try inst.writeTunedConfig(overrides: OpenALPRTuning(strictness: 2).overrides, to: dir)
        let text = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(text.contains("max_detection_input_width = 3840"))
        XCTAssertFalse(text.contains("max_detection_input_width = 1280"))
        XCTAssertTrue(text.contains("detection_strictness = 2"))
        XCTAssertTrue(text.contains("max_detection_input_height = 2160"), "missing keys are appended")
        XCTAssertTrue(text.contains("runtime_dir = /x"))
    }

    /// Real OpenALPR: a plate that is too small for the stock 1280×720 detection
    /// limit is found once the tuned config keeps the full resolution.
    func testTunedConfigFindsSmallPlate() throws {
        guard let prefix = ProcessInfo.processInfo.environment["PLATESCOUT_OPENALPR_PREFIX"] else {
            throw XCTSkip("set PLATESCOUT_OPENALPR_PREFIX to run")
        }
        let url = try XCTUnwrap(Bundle.module.url(forResource: "small-plate-wide", withExtension: "ppm", subdirectory: "Fixtures"))
        let (bgr, w, h) = try OpenALPRIntegrationTests.loadPPMasBGR(url)
        let stock = try OpenALPRRecognizer(customPrefix: prefix)
        let missed = try bgr.withUnsafeBufferPointer { try stock.analyzeBGR($0.baseAddress!, width: w, height: h) }
        XCTAssertTrue(missed.readings.isEmpty, "stock config shrinks the frame and misses the plate")

        let tuned = try OpenALPRRecognizer(customPrefix: prefix, tuning: OpenALPRTuning(strictness: 2))
        let found = try bgr.withUnsafeBufferPointer { try tuned.analyzeBGR($0.baseAddress!, width: w, height: h) }
        XCTAssertEqual(found.readings.first?.plate, "KLM234", found.rawJSON ?? "")
    }
}
