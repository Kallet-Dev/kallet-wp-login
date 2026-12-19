import Foundation

/// Åtkomst för Claude: en egen WordPress-användare med programlösenord som slås på och av via pluginet.
public enum ClaudeAccess {
    public static let actions = ["setup", "on", "off", "remove", "log"]

    public struct State: Equatable {
        public var exists: Bool
        public var enabled: Bool
        public var until: Date?
        public var role: String
        /// När programlösenordet senast användes. Nil om det aldrig har använts.
        public var lastUsed: Date?

        public init(exists: Bool, enabled: Bool, until: Date? = nil, role: String = "", lastUsed: Date? = nil) {
            self.lastUsed = lastUsed
            self.exists = exists
            self.enabled = enabled
            self.until = until
            self.role = role
        }
    }

    /// Läser tillståndet ur pluginets svar (fältet "claude" i kontrollen).
    public static func state(from obj: [String: Any]) -> State? {
        guard let exists = obj["exists"] as? Bool else { return nil }
        let until = (obj["until"] as? NSNumber).map { $0.doubleValue }
        return State(exists: exists,
                     enabled: obj["enabled"] as? Bool ?? false,
                     until: (until ?? 0) > 0 ? Date(timeIntervalSince1970: until ?? 0) : nil,
                     role: obj["role"] as? String ?? "",
                     lastUsed: (obj["lastUsed"] as? NSNumber).flatMap { $0.doubleValue > 0 ? Date(timeIntervalSince1970: $0.doubleValue) : nil })
    }

    /// Kort text om tillståndet. `now` styr om "på" fortfarande gäller.
    public static func describe(_ s: State?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let s else { return "Pluginet behöver uppdateras" }
        guard s.exists else { return "Ej inställd" }
        guard s.enabled, let until = s.until, until > now else { return "Av" }
        if until.timeIntervalSince1970 > 4_000_000_000 { return "På tills vidare" }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(until, inSameDayAs: now) ? "HH:mm" : "d MMM HH:mm"
        return "På till " + f.string(from: until)
    }

    public static func makeURL(siteURL: String, user: String, secret: String, action: String,
                               minutes: Int = 0, role: String = "administrator", slot: String = "",
                               now: Date = Date(), nonce: String = LoginLink.makeNonce()) -> URL? {
        guard actions.contains(action) else { return nil }
        var base = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard !user.isEmpty, !secret.isEmpty, URL(string: base)?.host != nil else { return nil }
        let ts = String(Int(now.timeIntervalSince1970))
        let sig = LoginLink.signature(secret: secret, user: user, ts: ts, nonce: nonce)
        var extra = ""
        if action == "on" { extra += "&m=\(max(0, minutes))" }
        if action == "setup" { extra += "&role=\(role == "editor" ? "editor" : "administrator")" }
        if action == "setup", slot == "mac" { extra += "&slot=mac" }
        return URL(string: "\(base)/?kallet_claude=\(action)&u=\(LoginLink.encode(user))&t=\(ts)&n=\(nonce)&s=\(sig)\(extra)")
    }

    public static func message(for code: String) -> String {
        switch code {
        case "app_passwords_unavailable": return "Programlösenord är avstängda på sajten (kräver WordPress 5.6 och https, och kan stängas av av säkerhetstillägg)."
        case "user_exists": return "Det finns redan en användare som heter claude-assistant som inte skapats av appen. Byt namn på den först."
        case "user_failed": return "Kunde inte skapa användaren."
        case "not_set_up": return "Åtkomsten är inte inställd för sajten än."
        case "forbidden": return "Användaren får inte skapa användare eller ändra inställningar."
        case "bad_signature": return "Fel nyckel för sajten."
        case "expired": return "Klockorna går olika. Kontrollera datum och tid."
        case "no_user": return "Användaren finns inte på sajten."
        case "replay", "malformed": return "Försök igen."
        default: return "Sajten nekade (\(code))."
        }
    }
}
