import AppKit
import KalletLoginCore

enum SiteStatus {
    case unknown
    case ok(String)      // pluginets version
    case failed(String)  // orsak på svenska

    var color: NSColor {
        switch self {
        case .unknown: return .systemGray
        case .ok: return .systemGreen
        case .failed: return .systemRed
        }
    }

    var text: String {
        switch self {
        case .unknown: return "Kontrollerar…"
        case .ok(let v): return "Fungerar (plugin \(v))"
        case .failed(let why): return why
        }
    }
}

/// Frågar pluginet på varje sajt om länken skulle fungera, utan att logga in.
final class SiteChecker {
    private var cache: [UUID: (status: SiteStatus, at: Date)] = [:]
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
                } else {
                    switch obj["error"] as? String ?? "" {
                    case "bad_signature": status = .failed("Fel nyckel. Klistra in nyckeln från sajten igen.")
                    case "expired": status = .failed("Klockorna går olika. Kontrollera datum och tid.")
                    case "no_user": status = .failed("Användaren finns inte på sajten.")
                    default: status = .failed("Pluginet nekade kontrollen.")
                    }
                }
            } else {
                status = .failed("Pluginet saknas eller behöver uppdateras (0.2.0).")
            }
            DispatchQueue.main.async { self?.finish(site, status, completion) }
        }.resume()
    }

    private func finish(_ site: Site, _ status: SiteStatus, _ completion: @escaping (SiteStatus) -> Void) {
        cache[site.id] = (status, Date())
        completion(status)
    }
}
