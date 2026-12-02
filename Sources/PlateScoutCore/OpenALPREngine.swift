import Foundation
import COpenALPR

/// Where an OpenALPR installation lives.
public struct OpenALPRInstallation: Sendable, Equatable {
    public var prefix: String
    public var library: String
    public var config: String
    public var runtimeData: String

    #if os(macOS)
    static let libNames = ["libopenalpr.dylib", "libopenalpr.2.dylib"]
    #else
    static let libNames = ["libopenalpr.so", "libopenalpr.so.2"]
    #endif

    /// Default places to look, in priority order.
    public static func searchPrefixes(custom: String?) -> [String] {
        var prefixes: [String] = []
        if let custom, !custom.isEmpty { prefixes.append((custom as NSString).expandingTildeInPath) }
        if let env = ProcessInfo.processInfo.environment["PLATESCOUT_OPENALPR_PREFIX"] { prefixes.append(env) }
        prefixes.append(("~/.platescout/openalpr" as NSString).expandingTildeInPath)
        if let res = Bundle.main.resourcePath { prefixes.append(res + "/openalpr") }
        prefixes += ["/opt/homebrew", "/usr/local", "/usr"]
        return prefixes
    }

    /// Finds the first prefix that contains a library, a config file and runtime data.
    public static func locate(custom: String? = nil) -> OpenALPRInstallation? {
        let fm = FileManager.default
        for prefix in searchPrefixes(custom: custom) {
            guard let lib = libNames.map({ "\(prefix)/lib/\($0)" }).first(where: fm.fileExists(atPath:)) else { continue }
            let configs = ["\(prefix)/etc/openalpr/openalpr.conf", "\(prefix)/share/openalpr/config/openalpr.defaults.conf", "/etc/openalpr/openalpr.conf"]
            guard let conf = configs.first(where: fm.fileExists(atPath:)) else { continue }
            let runtime = "\(prefix)/share/openalpr/runtime_data"
            guard fm.fileExists(atPath: runtime) else { continue }
            return OpenALPRInstallation(prefix: prefix, library: lib, config: conf, runtimeData: runtime)
        }
        return nil
    }
}

public enum OpenALPRError: Error, LocalizedError {
    case notInstalled([String])
    case libraryLoadFailed(String)
    case initFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled(let searched):
            return "OpenALPR was not found. Run scripts/install-openalpr.sh. Searched: \(searched.joined(separator: ", "))"
        case .libraryLoadFailed(let why): return "Could not load libopenalpr: \(why)"
        case .initFailed(let why): return "OpenALPR failed to initialise: \(why)"
        }
    }
}

/// Swift wrapper around an OpenALPR instance (loaded at runtime via `COpenALPR`).
///
/// Not thread safe by itself: an internal lock serialises calls, so use one
/// instance per processing queue.
public final class OpenALPRRecognizer: @unchecked Sendable {
    public let installation: OpenALPRInstallation
    public let country: String
    public let region: String
    private var instance: UnsafeMutableRawPointer?
    private let lock = NSLock()

    public init(installation: OpenALPRInstallation, country: String = "eu", region: String = "se", topN: Int = 10) throws {
        self.installation = installation
        self.country = country
        self.region = region

        var err = [CChar](repeating: 0, count: 512)
        guard psalpr_load_library(installation.library, &err, Int32(err.count)) == 1 else {
            throw OpenALPRError.libraryLoadFailed(String(cString: err))
        }
        guard let inst = psalpr_create(country, installation.config, installation.runtimeData),
              psalpr_is_loaded(inst) == 1 else {
            throw OpenALPRError.initFailed("country=\(country) config=\(installation.config) runtime=\(installation.runtimeData)")
        }
        psalpr_set_default_region(inst, region)
        psalpr_set_detect_region(inst, 0)
        psalpr_set_topn(inst, Int32(topN))
        instance = inst
    }

    public convenience init(customPrefix: String? = nil, country: String = "eu", region: String = "se") throws {
        guard let inst = OpenALPRInstallation.locate(custom: customPrefix) else {
            throw OpenALPRError.notInstalled(OpenALPRInstallation.searchPrefixes(custom: customPrefix))
        }
        try self.init(installation: inst, country: country, region: region)
    }

    deinit {
        if let instance { psalpr_destroy(instance) }
    }

    /// Recognizes plates in a tightly packed BGR image.
    /// - Parameter roi: region of interest in pixels; `nil` means the whole image.
    public func recognizeBGR(_ bgr: UnsafePointer<UInt8>, width: Int, height: Int,
                             roi: (x: Int, y: Int, width: Int, height: Int)? = nil) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let instance else { return nil }
        let r = roi ?? (0, 0, width, height)
        guard let cstr = psalpr_recognize_bgr(instance, bgr, Int32(width), Int32(height),
                                              Int32(r.x), Int32(r.y), Int32(r.width), Int32(r.height)) else { return nil }
        defer { psalpr_free_string(cstr) }
        return String(cString: cstr)
    }

    /// Convenience: recognize and parse.
    public func analyzeBGR(_ bgr: UnsafePointer<UInt8>, width: Int, height: Int,
                           roi: (x: Int, y: Int, width: Int, height: Int)? = nil,
                           allowPersonal: Bool = false) throws -> FrameAnalysis {
        guard let json = recognizeBGR(bgr, width: width, height: height, roi: roi) else {
            return FrameAnalysis(readings: [], imageWidth: width, imageHeight: height, processingTimeMs: 0)
        }
        return try OpenALPRResponse.decode(json).analysis(allowPersonal: allowPersonal, rawJSON: json)
    }
}
