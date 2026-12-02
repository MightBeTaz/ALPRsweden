import Foundation

/// Abstraction so the UI can be previewed / tested without the network.
public protocol VehicleLookupService: Sendable {
    func lookup(plate: String, options: LookupOptions) async -> VehicleReport
}

public struct LookupOptions: Sendable, Equatable {
    public var includeOwner: Bool
    public var includeListing: Bool
    public var includeSimilar: Bool
    public init(includeOwner: Bool = true, includeListing: Bool = true, includeSimilar: Bool = false) {
        self.includeOwner = includeOwner; self.includeListing = includeListing; self.includeSimilar = includeSimilar
    }
}

/// Looks vehicles up through the biluppgifter.se MCP server
/// (`https://biluppgifter.se/mcp/`), combining several tools into one report
/// and caching results for `cacheTTL` seconds.
public actor BiluppgifterService: VehicleLookupService {
    public static let defaultEndpoint = URL(string: "https://biluppgifter.se/mcp/")!

    private let client: MCPClient
    public var cacheTTL: TimeInterval
    private var cache: [String: (report: VehicleReport, options: LookupOptions)] = [:]
    private var inFlight: [String: Task<VehicleReport, Never>] = [:]

    public init(endpoint: URL = BiluppgifterService.defaultEndpoint, cacheTTL: TimeInterval = 15 * 60) {
        self.client = MCPClient(endpoint: endpoint)
        self.cacheTTL = cacheTTL
    }

    public init(client: MCPClient, cacheTTL: TimeInterval = 15 * 60) {
        self.client = client
        self.cacheTTL = cacheTTL
    }

    public func setCacheTTL(_ ttl: TimeInterval) { cacheTTL = ttl }
    public func clearCache() { cache.removeAll() }

    public func lookup(plate rawPlate: String, options: LookupOptions = LookupOptions()) async -> VehicleReport {
        let plate = SwedishPlate.clean(rawPlate)
        if let hit = cache[plate], hit.options == options, Date().timeIntervalSince(hit.report.fetchedAt) < cacheTTL {
            return hit.report
        }
        if let running = inFlight[plate] { return await running.value }

        let client = self.client
        let task = Task { await Self.fetch(plate: plate, options: options, client: client) }
        inFlight[plate] = task
        let report = await task.value
        inFlight[plate] = nil
        // Only cache answers, not transport failures.
        if report.isFound || report.messages.isEmpty { cache[plate] = (report, options) }
        return report
    }

    static func fetch(plate: String, options: LookupOptions, client: MCPClient) async -> VehicleReport {
        let arg: [String: JSONValue] = ["regnrOrVin": .string(plate)]
        async let vehicleCall = Self.call(client, "get_vehicle", arg, as: VehicleInfo.self)
        async let ownerCall = options.includeOwner
            ? Self.call(client, "get_vehicle_owner", arg, as: OwnerInfo.self) : .skipped
        async let listingCall = options.includeListing
            ? Self.call(client, "search_vehicle_classifieds", ["regnr": .string(plate)], as: MarketResult.self) : .skipped

        var report = VehicleReport(plate: plate)
        var messages: [String] = []

        switch await vehicleCall {
        case .value(let v): report.vehicle = v
        case .toolError(let msg): messages.append(msg)
        case .failure(let msg): messages.append(msg)
        case .skipped: break
        }
        switch await ownerCall {
        case .value(let o): report.owner = o
        case .failure(let msg) where report.vehicle != nil: messages.append(msg)
        default: break
        }
        switch await listingCall {
        case .value(let l): report.listing = l
        default: break
        }

        if options.includeSimilar, let make = report.vehicle?.make {
            var args: [String: JSONValue] = ["make": .string(make)]
            if let year = report.vehicle?.modelYear {
                args["yearMin"] = .int(year - 1); args["yearMax"] = .int(year + 1)
            }
            if case .value(let s) = await Self.call(client, "search_vehicle_classifieds", args, as: MarketResult.self) {
                report.similar = s
            }
        }

        report.messages = messages
        report.fetchedAt = Date()
        return report
    }

    enum CallOutcome<T: Sendable>: Sendable {
        case value(T), toolError(String), failure(String), skipped
    }

    static func call<T: Decodable & Sendable>(_ client: MCPClient, _ tool: String, _ args: [String: JSONValue], as: T.Type) async -> CallOutcome<T> {
        do {
            let result = try await client.callTool(tool, arguments: args)
            if result.isError { return .toolError(result.text) }
            return .value(try result.decode(T.self))
        } catch {
            return .failure("\(tool): \(error.localizedDescription)")
        }
    }
}
