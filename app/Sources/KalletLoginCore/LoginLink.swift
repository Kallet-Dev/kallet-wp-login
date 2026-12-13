import Foundation
import CryptoKit

public struct Site: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var url: String
    public var user: String
    /// Valfria FTP/SFTP-uppgifter för att ladda upp pluginet från appen. Lösenordet sparas inte här.
    public var upload: UploadConfig?
    /// GA4-egenskapens id (siffror). Hämtas automatiskt från Site Kit eller skrivs in för hand.
    public var analyticsPropertyID: String?
    /// Search Console-egenskap, till exempel "sc-domain:example.com" eller "https://example.com/".
    public var searchConsoleProperty: String?
    /// Användaren har lagt in sajtens programlösenord hos Claude. Bara en markering i appen.
    public var claudeLinked: Bool?

    public init(id: UUID = UUID(), name: String, url: String, user: String, upload: UploadConfig? = nil,
                analyticsPropertyID: String? = nil, searchConsoleProperty: String? = nil, claudeLinked: Bool? = nil) {
        self.claudeLinked = claudeLinked
        self.analyticsPropertyID = analyticsPropertyID
        self.searchConsoleProperty = searchConsoleProperty
        self.id = id
        self.name = name
        self.url = url
        self.user = user
        self.upload = upload
    }
}

/// Konfiguration som pluginet visar under Verktyg → Kallet WP Login.
public struct PastedConfig: Codable, Equatable {
    public var name: String
    public var url: String
    public var user: String
    public var secret: String

    public init(name: String, url: String, user: String, secret: String) {
        self.name = name
        self.url = url
        self.user = user
        self.secret = secret
    }

    public static func parse(_ text: String) -> PastedConfig? {
        guard let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PastedConfig.self, from: data)
    }
}

public enum LoginLink {
    /// HMAC-SHA256 över "user\nts\nnonce", hex. Måste matcha Kallet_WP_Login::sign i pluginet.
    public static func signature(secret: String, user: String, ts: String, nonce: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(user)\n\(ts)\n\(nonce)".utf8), using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    /// Strikt procentkodning (RFC 3986 unreserved). URLQueryItem lämnar "+" okodat, vilket PHP läser som mellanslag.
    static func encode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    public static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// `.login` loggar in. `.check` bara kontrollerar att pluginet, nyckeln och användaren stämmer.
    public enum Mode {
        case login, check, update
        var flag: String {
            switch self {
            case .login: return "kallet_login"
            case .check: return "kallet_check"
            case .update: return "kallet_update"
            }
        }
    }

    public static func makeURL(siteURL: String, user: String, secret: String, mode: Mode = .login,
                               now: Date = Date(), nonce: String = makeNonce()) -> URL? {
        var base = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard !user.isEmpty, !secret.isEmpty, URL(string: base)?.host != nil else { return nil }

        let ts = String(Int(now.timeIntervalSince1970))
        let sig = signature(secret: secret, user: user, ts: ts, nonce: nonce)
        return URL(string: "\(base)/?\(mode.flag)=1&u=\(encode(user))&t=\(ts)&n=\(nonce)&s=\(sig)")
    }
}
