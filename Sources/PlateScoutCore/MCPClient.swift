import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Minimal JSON value used for MCP tool arguments.
public enum JSONValue: Codable, Hashable, Sendable {
    case string(String), int(Int), double(Double), bool(Bool), null
    case array([JSONValue]), object([String: JSONValue])

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
}

public enum MCPError: Error, LocalizedError, Equatable {
    case http(Int, String)
    case rpc(Int, String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .http(let code, let body): return "HTTP \(code) from MCP server. \(body.prefix(200))"
        case .rpc(let code, let msg): return "MCP error \(code): \(msg)"
        case .invalidResponse(let why): return "Unexpected MCP response: \(why)"
        }
    }
}

/// Result of an MCP `tools/call`.
public struct MCPToolResult: Sendable {
    /// Concatenated `text` content blocks.
    public var text: String
    /// Raw JSON of `structuredContent`, if the tool returned any.
    public var structuredContent: Data?
    public var isError: Bool

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        guard let data = structuredContent else { throw MCPError.invalidResponse("no structuredContent") }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// A small client for MCP servers using the Streamable HTTP transport
/// (JSON-RPC over POST, responses as JSON or Server-Sent Events).
///
/// It performs the `initialize` handshake lazily, keeps the `Mcp-Session-Id`
/// if the server issues one, and transparently re-initializes once if the
/// server forgets the session.
public actor MCPClient {
    public let endpoint: URL
    private let session: URLSession
    private let clientName: String
    private let clientVersion: String
    private var initialized = false
    private var sessionID: String?
    private var protocolVersion = "2025-06-18"
    private var nextID = 1
    public private(set) var serverName: String?

    public init(endpoint: URL, session: URLSession = .shared, clientName: String = "PlateScout", clientVersion: String = "1.0") {
        self.endpoint = endpoint
        self.session = session
        self.clientName = clientName
        self.clientVersion = clientVersion
    }

    // MARK: Public API

    public func callTool(_ name: String, arguments: [String: JSONValue]) async throws -> MCPToolResult {
        try await ensureInitialized()
        do {
            return try await performToolCall(name, arguments)
        } catch MCPError.http(404, _) where sessionID != nil {
            // Session expired on the server: start over once.
            initialized = false; sessionID = nil
            try await ensureInitialized()
            return try await performToolCall(name, arguments)
        }
    }

    public func listTools() async throws -> [String] {
        try await ensureInitialized()
        let result = try await request(method: "tools/list", params: nil)
        let tools = (result["tools"] as? [[String: Any]]) ?? []
        return tools.compactMap { $0["name"] as? String }
    }

    /// Drops the session so the next call performs a fresh handshake.
    public func reset() { initialized = false; sessionID = nil }

    // MARK: Internals

    private func performToolCall(_ name: String, _ arguments: [String: JSONValue]) async throws -> MCPToolResult {
        let params: [String: JSONValue] = ["name": .string(name), "arguments": .object(arguments)]
        let result = try await request(method: "tools/call", params: params)
        let blocks = (result["content"] as? [[String: Any]]) ?? []
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        var structured: Data?
        if let sc = result["structuredContent"], !(sc is NSNull) {
            structured = try JSONSerialization.data(withJSONObject: sc)
        }
        return MCPToolResult(text: text, structuredContent: structured, isError: (result["isError"] as? Bool) ?? false)
    }

    private func ensureInitialized() async throws {
        guard !initialized else { return }
        let params: [String: JSONValue] = [
            "protocolVersion": .string(protocolVersion),
            "capabilities": .object([:]),
            "clientInfo": .object(["name": .string(clientName), "version": .string(clientVersion)]),
        ]
        let result = try await request(method: "initialize", params: params, includeVersionHeader: false)
        if let v = result["protocolVersion"] as? String { protocolVersion = v }
        serverName = (result["serverInfo"] as? [String: Any])?["name"] as? String
        initialized = true
        // Best effort; servers answer 202 Accepted.
        try? await notify(method: "notifications/initialized")
    }

    private func makeRequest(body: Data, includeVersionHeader: Bool = true) -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if includeVersionHeader { req.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version") }
        if let sessionID { req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
        req.httpBody = body
        return req
    }

    private func notify(method: String) async throws {
        let body = try JSONEncoder().encode(RPCNotification(method: method))
        _ = try await session.data(for: makeRequest(body: body))
    }

    private func request(method: String, params: [String: JSONValue]?, includeVersionHeader: Bool = true) async throws -> [String: Any] {
        let id = nextID; nextID += 1
        let body = try JSONEncoder().encode(RPCRequest(id: id, method: method, params: params))
        let (data, response) = try await session.data(for: makeRequest(body: body, includeVersionHeader: includeVersionHeader))
        guard let http = response as? HTTPURLResponse else { throw MCPError.invalidResponse("not HTTP") }
        guard (200..<300).contains(http.statusCode) else {
            throw MCPError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        if let sid = http.value(forHTTPHeaderField: "Mcp-Session-Id") { sessionID = sid }
        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        return try Self.extractResult(from: data, contentType: contentType, id: id)
    }

    /// Finds the JSON-RPC response with `id` in a JSON or SSE body and returns its `result`.
    static func extractResult(from data: Data, contentType: String, id: Int) throws -> [String: Any] {
        let messages: [Data]
        if contentType.contains("text/event-stream") {
            messages = SSEParser.dataPayloads(in: String(decoding: data, as: UTF8.self)).map { Data($0.utf8) }
        } else {
            messages = [data]
        }
        for msg in messages {
            guard let obj = try? JSONSerialization.jsonObject(with: msg) as? [String: Any] else { continue }
            let msgID = (obj["id"] as? Int) ?? (obj["id"] as? NSNumber)?.intValue
            guard msgID == id else { continue }
            if let err = obj["error"] as? [String: Any] {
                throw MCPError.rpc((err["code"] as? Int) ?? -1, (err["message"] as? String) ?? "unknown error")
            }
            return (obj["result"] as? [String: Any]) ?? [:]
        }
        throw MCPError.invalidResponse("no response with id \(id)")
    }
}

private struct RPCRequest: Encodable {
    let jsonrpc = "2.0"
    let id: Int
    let method: String
    let params: [String: JSONValue]?
}

private struct RPCNotification: Encodable {
    let jsonrpc = "2.0"
    let method: String
}

/// Server-Sent Events: joins the `data:` lines of each event.
public enum SSEParser {
    public static func dataPayloads(in text: String) -> [String] {
        var payloads: [String] = []
        var current: [String] = []
        for rawLine in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.isEmpty {
                if !current.isEmpty { payloads.append(current.joined(separator: "\n")); current.removeAll() }
            } else if line.hasPrefix("data:") {
                var value = line.dropFirst(5)
                if value.hasPrefix(" ") { value = value.dropFirst() }
                current.append(String(value))
            }
        }
        if !current.isEmpty { payloads.append(current.joined(separator: "\n")) }
        return payloads
    }
}
