import Foundation
import KalletLoginCore

/// Ber pluginet på en sajt hämta senaste versionen från GitHub nu. Kräver plugin 0.8.0 eller nyare på sajten.
enum PluginSelfUpdate {
    enum Outcome {
        case updated(String)   // text om vad som hände
        case current
        case failure(String)
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 40
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// `completion` anropas på huvudtråden.
    static func run(site: Site, secret: String, completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }
        guard let url = LoginLink.makeURL(siteURL: site.url, user: site.user, secret: secret, mode: .update) else {
            done(.failure("Ogiltig adress eller användare."))
            return
        }
        session.dataTask(with: url) { data, _, error in
            if error != nil { done(.failure("Ingen kontakt med sajten.")); return }
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ok = obj["ok"] as? Bool else {
                done(.failure("Pluginet är för gammalt för det här. Det uppdaterar sig själv inom ett dygn, eller ersätt filen för hand."))
                return
            }
            guard ok else {
                done(.failure(ThemeUpload.message(for: obj["error"] as? String ?? "")))
                return
            }
            let detail = obj["detail"] as? String ?? ""
            switch obj["result"] as? String ?? "" {
            case "updated": done(.updated(detail.isEmpty ? "Pluginet är uppdaterat." : detail))
            case "current": done(.current)
            case "disabled": done(.failure(detail))
            default: done(.failure(detail.isEmpty ? "Uppdateringen misslyckades." : detail))
            }
        }.resume()
    }
}
