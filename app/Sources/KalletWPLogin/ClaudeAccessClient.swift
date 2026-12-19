import Foundation
import KalletLoginCore

/// Skickar en signerad förfrågan om Claude-åtkomst till en sajt.
enum ClaudeAccessClient {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 40
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// `completion` anropas på huvudtråden med pluginets svar eller ett svenskt felmeddelande.
    static func perform(_ action: String, site: Site, secret: String, minutes: Int = 0, role: String = "administrator", slot: String = "",
                        completion: @escaping (Result<[String: Any], ClientError>) -> Void) {
        func done(_ r: Result<[String: Any], ClientError>) { DispatchQueue.main.async { completion(r) } }
        guard let url = ClaudeAccess.makeURL(siteURL: site.url, user: site.user, secret: secret, action: action,
                                             minutes: minutes, role: role, slot: slot) else {
            done(.failure(ClientError("Ogiltig adress eller användare.")))
            return
        }
        session.dataTask(with: url) { data, _, error in
            if error != nil { done(.failure(ClientError("Ingen kontakt med sajten."))); return }
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ok = obj["ok"] as? Bool else {
                done(.failure(ClientError("Pluginet är för gammalt (kräver 0.9.0). Använd \"Uppdatera pluginet på sajterna\" i Uppdatera tema.")))
                return
            }
            if ok { done(.success(obj)) }
            else { done(.failure(ClientError(ClaudeAccess.message(for: obj["error"] as? String ?? "")))) }
        }.resume()
    }

    struct ClientError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}
