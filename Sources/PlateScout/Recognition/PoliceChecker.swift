import Foundation
import WebKit

/// Checks biluppgifter.se's own police flag ("Kan tillhöra Polisen") for a plate.
///
/// The MCP API doesn't expose this flag, and owner data is never used. Instead,
/// a hidden WebKit view opens the *public, logged-out* vehicle page and reads
/// one boolean: is the police banner present? Nothing else on the page is read
/// or stored.
///
/// Speed: images, fonts, media and third-party scripts are blocked (except
/// Cloudflare's challenge), one WebKit view is reused so cookies persist, and
/// results are cached for 24 hours. If Cloudflare ever asks for a human check,
/// `needsVerification` is set and the UI shows the page once so the user can
/// pass it themselves.
@MainActor
@Observable
final class PoliceChecker: NSObject {
    enum Outcome: Equatable {
        case police, notPolice, verificationNeeded, failed(String)
    }

    /// True while Cloudflare wants a human check. Cleared on the next successful page.
    private(set) var needsVerification = false
    /// The plate currently being checked, if any.
    private(set) var checking: String?
    /// Set while the verification window is open (allows a long wait).
    var verificationWindowOpen = false

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var cache: [String: (police: Bool, at: Date)] = [:]
    @ObservationIgnored private var busy = false
    private static let cacheTTL: TimeInterval = 24 * 3600

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()                        // keep the Cloudflare cookie
        config.preferences.inactiveSchedulingPolicy = .none          // run JS while hidden
        config.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1100, height: 800), configuration: config)
        super.init()
        installContentRules(config.userContentController)
    }

    static let blockRules = """
    [
      {"trigger": {"url-filter": ".*", "resource-type": ["image", "media", "font"]}, "action": {"type": "block"}},
      {"trigger": {"url-filter": ".*", "load-type": ["third-party"]}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "challenges\\\\.cloudflare\\\\.com"}, "action": {"type": "ignore-previous-rules"}}
    ]
    """

    private func installContentRules(_ controller: WKUserContentController) {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "PlateScout.lightweight", encodedContentRuleList: Self.blockRules
        ) { list, _ in
            if let list { controller.add(list) }
        }
    }

    func cached(_ plate: String) -> Bool? {
        guard let c = cache[plate], Date().timeIntervalSince(c.at) < Self.cacheTTL else { return nil }
        return c.police
    }

    func clearCache() { cache.removeAll() }

    /// Checks one plate. Calls are serialised; each waits for the previous one.
    func check(_ rawPlate: String) async -> Outcome {
        let plate = rawPlate.uppercased()
        if let hit = cached(plate) { return hit ? .police : .notPolice }

        while busy { try? await Task.sleep(for: .milliseconds(100)) }
        if let hit = cached(plate) { return hit ? .police : .notPolice }
        busy = true
        checking = plate
        defer { busy = false; checking = nil }

        guard let url = URL(string: "https://biluppgifter.se/fordon/\(plate.lowercased())/") else {
            return .failed("bad plate")
        }
        webView.load(URLRequest(url: url))

        var sawChallenge = false
        let start = Date()
        while true {
            let limit: TimeInterval = verificationWindowOpen ? 180 : 15
            if Date().timeIntervalSince(start) > limit { break }
            try? await Task.sleep(for: .milliseconds(150))
            guard let state = await probe(plate) else { continue }
            if state.challenge { sawChallenge = true; needsVerification = true; continue }
            if state.onVehicle && state.ready {
                needsVerification = false
                cache[plate] = (state.police, Date())
                return state.police ? .police : .notPolice
            }
        }
        webView.stopLoading()
        return sawChallenge ? .verificationNeeded : .failed("timed out")
    }

    private struct Probe: Decodable { var challenge: Bool; var onVehicle: Bool; var police: Bool; var ready: Bool }

    /// Reads three booleans from the page. Nothing else leaves the web view.
    private func probe(_ plate: String) async -> Probe? {
        let p = plate.lowercased()
        let js = """
        (() => {
          const title = document.title || '';
          const body = document.body ? document.body.innerText : '';
          const challenge = /just a moment|checking your browser|verify you are human|en stund/i.test(title)
            || !!document.querySelector('#challenge-form, #challenge-running, .cf-turnstile');
          const onVehicle = location.hostname.endsWith('biluppgifter.se')
            && location.pathname.toLowerCase().indexOf('/fordon/\(p)') === 0
            && body.toLowerCase().indexOf('\(p)') !== -1;
          const police = /kan tillhöra polisen/i.test(body) || /ägare ser ut att vara polismyndigheten/i.test(body);
          return JSON.stringify({challenge, onVehicle, police, ready: document.readyState === 'complete'});
        })()
        """
        guard let json = try? await webView.evaluateJavaScript(js) as? String,
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Probe.self, from: data)
    }
}
