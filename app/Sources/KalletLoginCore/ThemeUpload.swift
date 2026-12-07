import Foundation
import CryptoKit

/// Uppladdning av en tema-zip till en sajt via pluginet. Måste matcha Kallet_WP_Login::sign_theme.
public enum ThemeUpload {
    /// HMAC-SHA256 över "theme\nhash\nnonce", hex.
    public static func signature(secret: String, sha256: String, nonce: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("theme\n\(sha256)\n\(nonce)".utf8), using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    /// SHA-256 i hex för en fil. Läser i bitar så stora filer inte fyller minnet.
    public static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func makeURL(siteURL: String, user: String, secret: String, sha256: String,
                               now: Date = Date(), nonce: String = LoginLink.makeNonce()) -> URL? {
        var base = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard !user.isEmpty, !secret.isEmpty, sha256.count == 64, URL(string: base)?.host != nil else { return nil }
        let ts = String(Int(now.timeIntervalSince1970))
        let s = LoginLink.signature(secret: secret, user: user, ts: ts, nonce: nonce)
        let s2 = signature(secret: secret, sha256: sha256, nonce: nonce)
        return URL(string: "\(base)/?kallet_theme=1&u=\(LoginLink.encode(user))&t=\(ts)&n=\(nonce)&s=\(s)&h=\(sha256)&s2=\(s2)")
    }

    /// Svenskt meddelande för en felkod från pluginet.
    public static func message(for code: String) -> String {
        switch code {
        case "bad_signature": return "Fel nyckel för sajten."
        case "expired": return "Klockorna går olika. Kontrollera datum och tid."
        case "no_user": return "Användaren finns inte på sajten."
        case "forbidden": return "Användaren får inte installera teman."
        case "file_mods_disabled": return "Sajten tillåter inte filändringar (DISALLOW_FILE_MODS)."
        case "no_filesystem": return "WordPress kan inte skriva till filerna på servern."
        case "slug_not_allowed": return "Pluginet tillåter bara temat Enfold."
        case "bad_zip": return "Zip-filen är inte ett giltigt tema."
        case "hash_mismatch": return "Filen skadades under uppladdningen. Försök igen."
        case "backup_failed": return "Kunde inte göra backup av det gamla temat. Inget ändrades."
        case "install_failed": return "Installationen misslyckades. Det gamla temat är återställt."
        case "replay", "malformed": return "Försök igen."
        case "no_ziparchive": return "Servern saknar PHP-tillägget zip."
        case "empty": return "Inget kom fram till sajten. Försök igen."
        case "method": return "Sajten svarade fel. Försök igen."
        default: return "Sajten nekade uppdateringen (\(code))."
        }
    }
}

/// Läser namn och version ur en tema-zip.
public enum ThemeZip {
    /// Mappnamnet om alla filer ligger under samma mapp och inga sökvägar är otillåtna. Annars nil.
    public static func slug(fromNames names: [String]) -> String? {
        var slug: String?
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue }
            let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if name.hasPrefix("/") || name.contains("\\") || parts.contains("..") { return nil }
            if name.hasPrefix("__MACOSX/") { continue }
            if let s = slug, s != parts[0] { return nil }
            slug = parts[0]
        }
        guard let s = slug, !s.isEmpty, s.count <= 64,
              s.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return s
    }

    /// Värdet efter "Version:" i style.css.
    public static func version(inStyleCSS css: String) -> String? {
        for line in css.prefix(8192).split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t/*#@"))
            if t.lowercased().hasPrefix("version:") {
                let v = t.dropFirst("version:".count).trimmingCharacters(in: .whitespaces)
                return v.isEmpty ? nil : v
            }
        }
        return nil
    }
}
