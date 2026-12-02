import Foundation

/// Nycklar i en fil som bara ditt användarkonto kan läsa (rättigheter 0600).
/// Ingen nyckelring, så macOS frågar aldrig om lösenord, även om appen byggs om.
/// Nycklar som tidigare sparats i nyckelringen flyttas hit första gången de behövs.
enum SecretStore {
    private static let dirURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KalletWPLogin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir
    }()
    private static var fileURL: URL { dirURL.appendingPathComponent("secrets.json") }

    private static func readAll() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    private static func writeAll(_ dict: [String: String]) {
        guard let data = try? JSONEncoder().encode(dict) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    static func get(_ id: String) -> String? {
        if let s = readAll()[id] { return s }
        // Äldre version: hämta från nyckelringen (kan fråga en gång), flytta hit och ta bort där.
        if let legacy = Keychain.get(id) {
            set(legacy, for: id)
            Keychain.delete(id)
            return legacy
        }
        return nil
    }

    /// Bara filen, aldrig nyckelringen: används där en ruta vore störande (statuskontroll i menyn).
    static func stored(_ id: String) -> String? { readAll()[id] }

    /// Utan att läsa hemligheten från nyckelringen, så att inga rutor dyker upp.
    static func has(_ id: String) -> Bool {
        readAll()[id] != nil || Keychain.exists(id)
    }

    static func set(_ value: String, for id: String) {
        var dict = readAll()
        dict[id] = value
        writeAll(dict)
    }

    static func remove(_ id: String) {
        var dict = readAll()
        dict.removeValue(forKey: id)
        writeAll(dict)
        Keychain.delete(id)
    }
}
