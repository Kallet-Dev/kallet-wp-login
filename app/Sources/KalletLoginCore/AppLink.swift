import Foundation

/// Länkar från Kallet WordPress Support-panelen till Mac-appen:
///   kalletwplogin://add?c=<konfigurationen som base64url>   lägger till eller uppdaterar en sajt
///   kalletwplogin://remove?url=<sajtens adress>              tar bort en sajt ur appen
/// Appen frågar alltid först, så en främmande länk kan aldrig ändra något utan att du klickar OK.
public enum AppLink: Equatable {
    case add(PastedConfig)
    case remove(url: String)

    public static let scheme = "kalletwplogin"

    public static func parse(_ url: URL) -> AppLink? {
        guard url.scheme?.lowercased() == scheme,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = comps.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch (comps.host ?? "").lowercased() {
        case "add":
            guard let c = value("c"), c.count < 4096,
                  let data = decodeBase64URL(c),
                  let text = String(data: data, encoding: .utf8),
                  var cfg = PastedConfig.parse(text),
                  isHTTPS(cfg.url),
                  !cfg.user.trimmingCharacters(in: .whitespaces).isEmpty,
                  cfg.secret.count >= 32 else { return nil }
            cfg.name = String(cfg.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            if cfg.name.isEmpty { cfg.name = URL(string: cfg.url)?.host ?? cfg.url }
            return .add(cfg)
        case "remove":
            guard let u = value("url"), isHTTPS(u) else { return nil }
            return .remove(url: u)
        default:
            return nil
        }
    }

    /// Länken som panelen bygger. Finns här så att testerna kan kontrollera att båda sidor förstår varandra.
    public static func makeAddLink(_ cfg: PastedConfig) -> URL? {
        guard let json = try? JSONEncoder().encode(cfg) else { return nil }
        let b64 = json.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "\(scheme)://add?c=\(b64)")
    }

    static func isHTTPS(_ s: String) -> Bool {
        guard let u = URL(string: s), u.scheme?.lowercased() == "https", let h = u.host, !h.isEmpty else { return false }
        return true
    }

    static func decodeBase64URL(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}
