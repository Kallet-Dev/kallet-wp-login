import Foundation
import KalletLoginCore

/// Ger varje Claude-tråd på den här Macen åtkomst till sajterna, utan att användaren gör något.
///
/// För varje sajt ber appen pluginet skapa ett extra programlösenord ("Claude Mac") åt användaren `claude-assistant`.
/// Lösenordet sparas i `~/.kallet-wp-login/sites/<sajt>` (bara läsbart för användaren). Kommandot `~/.local/bin/kallet-site`
/// använder det, och en kort instruktion i `~/.claude/CLAUDE.md` berättar för trådarna hur. Det är fortfarande pluginet
/// på sajten som släpper in eller nekar: när åtkomsten är avstängd i menyn nekas lösenordet.
final class MacAccess {
    private let store: SiteStore
    private let checker: SiteChecker
    private var running = false
    private var retryAfter: [UUID: Date] = [:]
    private var lastRun = Date.distantPast

    init(store: SiteStore, checker: SiteChecker) {
        self.store = store
        self.checker = checker
    }

    // MARK: Sajter som användaren har tagit bort åtkomsten för hoppas över

    private static let optOutKey = "macAccessOptOut"
    private static func optedOut() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: optOutKey) ?? []) }
    static func optOut(_ id: UUID) {
        var s = optedOut(); s.insert(id.uuidString)
        UserDefaults.standard.set(Array(s), forKey: optOutKey)
    }
    static func optIn(_ id: UUID) {
        var s = optedOut(); s.remove(id.uuidString)
        UserDefaults.standard.set(Array(s), forKey: optOutKey)
    }

    // MARK: Sökvägar

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private static var root: URL { home.appendingPathComponent(".kallet-wp-login", isDirectory: true) }
    private static var sitesDir: URL { root.appendingPathComponent("sites", isDirectory: true) }
    private static var helperURL: URL { home.appendingPathComponent(".local/bin/kallet-site") }
    private static var claudeMD: URL { home.appendingPathComponent(".claude/CLAUDE.md") }

    private static func baseURL(_ site: Site) -> String {
        var b = site.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.contains("://") { b = "https://" + b }
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    /// Sajtens värdnamn utan "www.", som filnamn.
    private static func fileName(_ site: Site) -> String {
        let host = URLComponents(string: baseURL(site))?.host?.lowercased() ?? SiteStore.normalized(site.url)
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Synkning

    /// Körs vid start, var sjätte timme och när menyn öppnas (högst var tionde minut).
    func syncIfDue() {
        guard Date().timeIntervalSince(lastRun) > 600 else { return }
        sync()
    }

    func sync() {
        guard !running else { return }
        running = true
        lastRun = Date()
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.sitesDir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.root.path)

        let optedOut = Self.optedOut()
        let active = store.sites.filter { !optedOut.contains($0.id.uuidString) }
        let wanted = Set(active.map { Self.fileName($0) })
        for name in (try? fm.contentsOfDirectory(atPath: Self.sitesDir.path)) ?? [] where !wanted.contains(name) {
            try? fm.removeItem(at: Self.sitesDir.appendingPathComponent(name))
        }
        let todo = active.filter { site in
            !fm.fileExists(atPath: Self.sitesDir.appendingPathComponent(Self.fileName(site)).path)
                && (retryAfter[site.id] ?? .distantPast) <= Date()
                && SecretStore.stored(site.id.uuidString) != nil
        }
        next(todo)
    }

    private func next(_ queue: [Site]) {
        guard let site = queue.first else { finish(); return }
        let rest = Array(queue.dropFirst())
        let proceed = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.next(rest) }
        }
        guard let secret = SecretStore.stored(site.id.uuidString) else { proceed(); return }
        // Bara plugin 0.10.0 eller senare kan skapa ett extra lösenord. Ett äldre plugin skulle byta ut det som finns.
        checker.check(site) { [weak self] status in
            guard let self else { return }
            guard case .ok(let version) = status else {
                self.retryAfter[site.id] = Date().addingTimeInterval(1800)
                proceed()
                return
            }
            if AppUpdater.isNewer("0.10.0", than: version) {
                self.retryAfter[site.id] = Date().addingTimeInterval(1200)
                PluginSelfUpdate.run(site: site, secret: secret) { _ in }
                proceed()
                return
            }
            ClaudeAccessClient.perform("setup", site: site, secret: secret, role: "administrator", slot: "mac") { result in
                switch result {
                case .success(let obj):
                    if let pw = obj["appPassword"] as? String, !pw.isEmpty {
                        self.write(site, user: obj["username"] as? String ?? "claude-assistant", password: pw)
                    }
                case .failure:
                    self.retryAfter[site.id] = Date().addingTimeInterval(3600)
                }
                proceed()
            }
        }
    }

    private func write(_ site: Site, user: String, password: String) {
        let url = Self.sitesDir.appendingPathComponent(Self.fileName(site))
        let text = "url=\(Self.baseURL(site))\nuser=\(user)\npassword=\(password)\nname=\(site.name)\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func finish() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.helperURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? String(contentsOf: Self.helperURL, encoding: .utf8)) != Self.helperScript {
            try? Self.helperScript.write(to: Self.helperURL, atomically: true, encoding: .utf8)
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Self.helperURL.path)

        let hosts = ((try? fm.contentsOfDirectory(atPath: Self.sitesDir.path)) ?? []).sorted()
        try? fm.createDirectory(at: Self.claudeMD.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = (try? String(contentsOf: Self.claudeMD, encoding: .utf8)) ?? ""
        let updated = Self.replacingBlock(in: existing, with: Self.instructions(hosts: hosts))
        if updated != existing { try? updated.write(to: Self.claudeMD, atomically: true, encoding: .utf8) }
        running = false
    }

    // MARK: Text som skrivs till Macen

    private static let beginMarker = "<!-- KALLET-SITES -->"
    private static let endMarker = "<!-- /KALLET-SITES -->"

    static func replacingBlock(in text: String, with block: String) -> String {
        var out = text
        if let b = out.range(of: beginMarker), let e = out.range(of: endMarker, range: b.upperBound..<out.endIndex) {
            out.removeSubrange(b.lowerBound..<e.upperBound)
            while out.hasSuffix("\n\n") { out.removeLast() }
        }
        if !out.isEmpty && !out.hasSuffix("\n") { out += "\n" }
        return out + (out.isEmpty ? "" : "\n") + block + "\n"
    }

    static func instructions(hosts: [String]) -> String {
        let list = hosts.isEmpty ? "(inga än)" : hosts.joined(separator: ", ")
        return """
        \(beginMarker)
        # Så arbetar du med användaren (gäller i alla trådar, även utanför WordPress)
        - Gör så mycket som möjligt själv. Tänk två–tre gånger innan du ber användaren göra något: kan appen, pluginet eller ett kommando göra det åt hen?
        - Be aldrig om lösenord, nycklar eller kodor i chatten. Be inte om inställningar i molnmiljön när det går att lösa på Macen.
        - Måste användaren göra något: skriv ALLTID hela instruktionen från början till slut, numrerade steg, exakt var hen klickar och vad som visas. Aldrig ett steg i taget.
        - Kolla att en inställning eller ett menyval finns innan du hänvisar till det. Gissa aldrig.
        - Svara kort, på svenska, utan jargong.

        # Användarens WordPress-sajter (Kallet WP Login, på den här Macen)
        Gäller när användaren ber dig läsa eller ändra något på en av sina WordPress-sajter, i vilken tråd som helst.
        - Använd ~/.local/bin/kallet-site. Exempel: kallet-site kallet.se GET /wp/v2/pages?per_page=5
        - Sajter som finns just nu: \(list). Kommandot kallet-site list visar listan.
        - Kallet-appen sköter lösenorden. Be aldrig användaren om lösenord eller nycklar, och skriv aldrig ut dem.
        - Använd inte webbläsaren eller andra kopplingar för dessa sajter. Använd kallet-site.
        - Svarar kommandot att åtkomsten är avstängd: be användaren slå på den (menyraden, sajten, Slå på Claude i 4 timmar), och prova igen.
        - Läs först. Ändra bara det användaren ber om. Bekräfta före det som är svårt att ångra (radera, publicera, pris, betalning).
        - Elementor: kallet-site SAJT GET /kallet/v1/elementor/SIDID läser sidan (data och hash). POST med {"data":[…],"base_hash":"…"} sparar och tar en säkerhetskopia. POST /kallet/v1/elementor/SIDID/restore ångrar. Börja med text och bilder, inte layout.
        - Kontrollera resultatet efteråt och be användaren slå av åtkomsten när ni är klara.
        \(endMarker)
        """
    }

    static let helperScript = #"""
    #!/bin/sh
    # kallet-site: anropa REST-API:t på en av användarens WordPress-sajter som Claude.
    # Användning: kallet-site list
    #             kallet-site SAJT [METOD] [SÖKVÄG] [JSON-KROPP]
    # Exempel:    kallet-site kallet.se GET /wp/v2/pages?per_page=5
    dir="$HOME/.kallet-wp-login/sites"
    if [ -z "$1" ] || [ "$1" = "list" ]; then ls "$dir" 2>/dev/null; exit 0; fi
    host=$(printf '%s' "$1" | sed 's/^www\.//')
    method=${2:-GET}
    path=${3:-/wp/v2/users/me?context=edit}
    body=$4
    cfg="$dir/$host"
    if [ ! -f "$cfg" ]; then echo "Sajten $1 finns inte bland Claude-åtkomsterna. Kör: kallet-site list" >&2; exit 2; fi
    url=$(sed -n 's/^url=//p' "$cfg")
    user=$(sed -n 's/^user=//p' "$cfg")
    pass=$(sed -n 's/^password=//p' "$cfg")
    tmp=$(mktemp) || exit 1
    trap 'rm -f "$tmp" "$tmp.body" "$tmp.out"' EXIT
    chmod 600 "$tmp"
    printf 'user = "%s:%s"\n' "$user" "$pass" > "$tmp"
    if [ -n "$body" ]; then printf '%s' "$body" > "$tmp.body"; fi
    call() {
      if [ -n "$body" ]; then
        curl -s -m 60 -K "$tmp" -X "$method" -H 'Content-Type: application/json' --data-binary "@$tmp.body" -o "$tmp.out" -w '%{http_code}' "$1"
      else
        curl -s -m 60 -K "$tmp" -X "$method" -o "$tmp.out" -w '%{http_code}' "$1"
      fi
    }
    code=$(call "$url/wp-json$path")
    if [ "$code" = "404" ]; then
      route=${path%%\?*}
      case "$path" in *\?*) q="&${path#*\?}" ;; *) q="" ;; esac
      code=$(call "$url/?rest_route=$route$q")
    fi
    cat "$tmp.out" 2>/dev/null; echo
    case "$code" in
      2*) exit 0 ;;
      401)
        if grep -E -q 'kallet_claude_off|rest_not_logged_in' "$tmp.out" 2>/dev/null; then
          echo "Claude-åtkomsten är avstängd för $host. Be användaren slå på den: menyraden, sajten, Slå på Claude i 4 timmar. Prova sedan igen." >&2
          exit 3
        fi ;;
    esac
    exit 1
    """#
}
