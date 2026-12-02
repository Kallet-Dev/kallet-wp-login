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

    /// FTP/SFTP-lösenord för uppladdning av pluginet. Ligger i samma skyddade fil som nycklarna.
    func ftpPassword(for site: Site) -> String? { SecretStore.stored("ftp-" + site.id.uuidString) }
    func setFTPPassword(_ password: String, for site: Site) { SecretStore.set(password, for: "ftp-" + site.id.uuidString) }

    func hasSecret(for site: Site) -> Bool { SecretStore.has(site.id.uuidString) }

    /// `secret` = nil lämnar befintlig nyckel orörd.
    func upsert(_ site: Site, secret: String?) {
        if let i = sites.firstIndex(where: { $0.id == site.id }) { sites[i] = site } else { sites.append(site) }
        sites.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let secret, !secret.isEmpty { SecretStore.set(secret, for: site.id.uuidString) }
        save()
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        SecretStore.remove(site.id.uuidString)
        SecretStore.remove("ftp-" + site.id.uuidString)
        save()
    }
}
