import AppKit
import KalletLoginCore

enum SiteStatus {
    case unknown
    case ok(String)      // pluginets version
    case legacy          // gammalt plugin: inloggning fungerar, men ingen statuskontroll och ingen autouppdatering
    case failed(String)  // orsak på svenska

    var color: NSColor {
        switch self {
        case .unknown: return .systemGray
        case .ok: return .systemGreen
        case .legacy: return .systemOrange
        case .failed: return .systemRed
        }
    }

    var text: String {
        switch self {
        case .unknown: return "Kontrollerar…"
        case .ok(let v): return "Fungerar (plugin \(v))"
        case .legacy: return "Gammalt plugin. Inloggning fungerar troligen, men ersätt pluginet med den senaste versionen för kontroll och automatiska uppdateringar."
        case .failed(let why): return why
        }
    }
}

/// Frågar pluginet på varje sajt om länken skulle fungera, utan att logga in.
final class SiteChecker {
    private var cache: [UUID: (status: SiteStatus, at: Date)] = [:]
    /// Anropas på huvudtråden när pluginet rapporterar Google-id från Site Kit.
    /// Installerade teman per sajt (slug → version), om pluginet är nytt nog att rapportera dem.
    private(set) var themes: [UUID: [String: String]] = [:]
    /// Claude-åtkomst per sajt, om pluginet är nytt nog att rapportera den.
    private(set) var claude: [UUID: ClaudeAccess.State] = [:]
    /// Läget i Support-panelen, om någon av sajterna är panelsajten och har svarat.
    private(set) var support: SupportInfo?
    /// Anropas på huvudtråden när läget i Support-panelen ändrats (eller dök upp första gången).
    var onSupport: ((SupportInfo) -> Void)?

    /// Uppdaterar det kända Claude-tillståndet direkt efter att det ändrats i appen.
    func setClaude(_ id: UUID, _ state: ClaudeAccess.State?) { claude[id] = state }

    /// Anropas på huvudtråden när sajtens Claude-lösenord har använts, vilket betyder att det är inlagt hos Claude.
    var onClaudeUsed: ((UUID, Bool) -> Void)?
    var onGoogleInfo: ((UUID, String?, String?) -> Void)?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Senast kända status och hur gammal den är.
    func cached(_ site: Site) -> (status: SiteStatus, age: TimeInterval)? {
        guard let c = cache[site.id] else { return nil }
        return (c.status, Date().timeIntervalSince(c.at))
    }

    func check(_ site: Site, completion: @escaping (SiteStatus) -> Void) {
        // Läser bara nyckelfilen. En nyckel som fortfarande ligger i nyckelringen räknas som saknad här,
        // så att menyn aldrig utlöser en lösenordsruta.
        guard let secret = SecretStore.stored(site.id.uuidString) else {
            finish(site, .failed("Nyckel saknas. Klistra in den igen under Hantera sajter."), completion)
            return
        }
        guard let url = LoginLink.makeURL(siteURL: site.url, user: site.user, secret: secret, mode: .check) else {
            finish(site, .failed("Ogiltig adress eller användare."), completion)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, error in
            let status: SiteStatus
            if error != nil {
                status = .failed("Ingen kontakt med sajten.")
            } else if let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let ok = obj["ok"] as? Bool {
                if ok {
                    status = .ok(obj["version"] as? String ?? "?")
                    let themeMap = (obj["themes"] as? [String: Any])?.compactMapValues { $0 as? String }
                    DispatchQueue.main.async { self?.themes[site.id] = themeMap }
                    let claudeState = (obj["claude"] as? [String: Any]).flatMap { ClaudeAccess.state(from: $0) }
                    DispatchQueue.main.async {
                        self?.claude[site.id] = claudeState
                        if let st = claudeState { self?.onClaudeUsed?(site.id, st.exists && st.lastUsed != nil) }
                    }
                    if let info = SupportInfo.parse(obj["support"] as? [String: Any]) {
                        DispatchQueue.main.async { self?.support = info; self?.onSupport?(info) }
                    }
                    let ga = obj["analytics"] as? String, sc = obj["searchConsole"] as? String
                    if ga != nil || sc != nil {
                        DispatchQueue.main.async { self?.onGoogleInfo?(site.id, ga, sc) }
                    }
                } else {
                    switch obj["error"] as? String ?? "" {
                    case "bad_signature": status = .failed("Fel nyckel. Klistra in nyckeln från sajten igen.")
                    case "expired": status = .failed("Klockorna går olika. Kontrollera datum och tid.")
                    case "no_user": status = .failed("Användaren finns inte på sajten.")
                    default: status = .failed("Pluginet nekade kontrollen.")
                    }
                }
            } else {
                // Inget JSON-svar: antingen gammalt plugin eller inget alls. Ett gammalt plugin nekar en
                // ogiltig länk med ett tydligt meddelande, medan en sajt utan plugin bara visar startsidan.
                self?.probeLegacy(site) { legacy in
                    let s: SiteStatus = legacy ? .legacy : .failed("Pluginet saknas på sajten.")
                    DispatchQueue.main.async { self?.finish(site, s, completion) }
                }
                return
            }
            DispatchQueue.main.async { self?.finish(site, status, completion) }
        }.resume()
    }

    private func probeLegacy(_ site: Site, _ done: @escaping (Bool) -> Void) {
        var base = site.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: "\(base)/?kallet_login=1&u=probe&t=1&n=probeprobe0000&s=0") else { done(false); return }
        session.dataTask(with: url) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            done((code == 403 || code == 429) && body.contains("Länken är ogiltig"))
        }.resume()
    }

    private func finish(_ site: Site, _ status: SiteStatus, _ completion: @escaping (SiteStatus) -> Void) {
        cache[site.id] = (status, Date())
        completion(status)
    }
}
