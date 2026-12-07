import Foundation
import KalletLoginCore

/// Skickar en tema-zip till en sajt. Pluginet på sajten installerar den med WordPress egen funktion.
enum ThemeInstaller {
    enum Outcome {
        case success(version: String)
        case failure(String)
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 600
        c.timeoutIntervalForResource = 900
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// `completion` anropas på huvudtråden.
    static func upload(site: Site, secret: String, zip: URL, sha256: String, completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }
        guard let url = ThemeUpload.makeURL(siteURL: site.url, user: site.user, secret: secret, sha256: sha256) else {
            done(.failure("Ogiltig adress eller användare."))
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/zip", forHTTPHeaderField: "Content-Type")
        session.uploadTask(with: req, fromFile: zip) { data, response, error in
            if error != nil { done(.failure("Ingen kontakt med sajten, eller så tog det för lång tid.")); return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 413 { done(.failure("Servern tillåter inte så stora uppladdningar.")); return }
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ok = obj["ok"] as? Bool else {
                done(.failure("Pluginet på sajten är för gammalt för temauppdatering. Det uppdaterar sig själv inom ett dygn."))
                return
            }
            if ok {
                done(.success(version: obj["version"] as? String ?? "?"))
            } else {
                done(.failure(ThemeUpload.message(for: obj["error"] as? String ?? "")))
            }
        }.resume()
    }
}
