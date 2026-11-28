import Foundation
import KalletLoginCore

/// Sajtlistan ligger som JSON i Application Support. Hemliga nycklar ligger bara i nyckelringen.
final class SiteStore: ObservableObject {
    @Published private(set) var sites: [Site] = []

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

    func secret(for site: Site) -> String? { Keychain.get(site.id.uuidString) }

    /// `secret` = nil lämnar befintlig nyckel orörd.
    func upsert(_ site: Site, secret: String?) {
        if let i = sites.firstIndex(where: { $0.id == site.id }) { sites[i] = site } else { sites.append(site) }
        sites.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let secret, !secret.isEmpty { Keychain.set(secret, for: site.id.uuidString) }
        save()
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        Keychain.delete(site.id.uuidString)
        save()
    }
}
