import Foundation
import KalletLoginCore

/// Sajtlistan ligger som JSON i Application Support. Hemliga nycklar ligger i SecretStore.
final class SiteStore {
    private(set) var sites: [Site] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KalletWPLogin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sites.json")
    }()

    init() { load() }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Site].self, from: data) else { return }
        sites = list
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(sites) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// Jämför adresser utan schema, versaler och avslutande snedstreck.
    static func normalized(_ url: String) -> String {
        var u = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where u.hasPrefix(prefix) { u.removeFirst(prefix.count) }
        while u.hasSuffix("/") { u.removeLast() }
        return u
    }

    func site(withURL url: String) -> Site? {
        let n = SiteStore.normalized(url)
        return sites.first { SiteStore.normalized($0.url) == n }
    }

    func secret(for site: Site) -> String? { SecretStore.get(site.id.uuidString) }

    /// FTP/SFTP-lösenord delas av alla sajter på samma webbhotell (protokoll, server, port och användare).
    static func hostingKey(_ c: UploadConfig) -> String {
        "ftp-host-\(c.proto)|\(c.host.trimmingCharacters(in: .whitespaces).lowercased())|\(c.port.trimmingCharacters(in: .whitespaces))|\(c.user.trimmingCharacters(in: .whitespaces))"
    }
    func ftpPassword(for c: UploadConfig, site: Site?) -> String? {
        SecretStore.stored(SiteStore.hostingKey(c)) ?? site.flatMap { SecretStore.stored("ftp-" + $0.id.uuidString) }
    }
    func setFTPPassword(_ password: String, for c: UploadConfig) { SecretStore.set(password, for: SiteStore.hostingKey(c)) }

    /// Webbhotell som redan används av någon sajt, utan dubbletter.
    var hostings: [UploadConfig] {
        var seen = Set<String>()
        var out: [UploadConfig] = []
        for u in sites.compactMap({ $0.upload }) where !u.host.isEmpty && !u.user.isEmpty {
            if seen.insert(SiteStore.hostingKey(u)).inserted { out.append(u) }
        }
        return out
    }

    func hasSecret(for site: Site) -> Bool { SecretStore.has(site.id.uuidString) }

    /// `secret` = nil lämnar befintlig nyckel orörd.
    func upsert(_ site: Site, secret: String?) {
        if let i = sites.firstIndex(where: { $0.id == site.id }) { sites[i] = site } else { sites.append(site) }
        sites.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let secret, !secret.isEmpty { SecretStore.set(secret, for: site.id.uuidString) }
        save()
    }

    /// Sparar Google-id som pluginet rapporterar (Site Kit). Skriver bara om något har ändrats.
    func updateGoogleInfo(id: UUID, analytics: String?, searchConsole: String?) {
        guard let i = sites.firstIndex(where: { $0.id == id }) else { return }
        var site = sites[i]
        if let a = analytics, !a.isEmpty { site.analyticsPropertyID = a }
        if let c = searchConsole, !c.isEmpty { site.searchConsoleProperty = c }
        guard site != sites[i] else { return }
        sites[i] = site
        save()
    }

    /// Markerar att programlösenordet är inlagt hos Claude (eller inte).
    func setClaudeLinked(_ ids: [UUID], _ value: Bool) {
        var changed = false
        for i in sites.indices where ids.contains(sites[i].id) && (sites[i].claudeLinked ?? false) != value {
            sites[i].claudeLinked = value
            changed = true
        }
        if changed { save() }
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        SecretStore.remove(site.id.uuidString)
        SecretStore.remove("ftp-" + site.id.uuidString)
        save()
    }
}
