import AppKit
import KalletLoginCore

/// Laddar upp pluginet som följer med i appen till en sajt via SFTP, FTPS eller FTP.
/// Använder macOS egen `curl`. Uppgifterna går via stdin, så lösenordet syns inte för andra program.
enum PluginInstaller {
    enum Outcome {
        case success
        case unknownHostKey
        case failure(String)
    }

    static func bundledPlugin() -> URL? {
        Bundle.main.url(forResource: "kallet-wp-login", withExtension: "php")
    }

    /// Körs i bakgrunden. `completion` anropas på huvudtråden.
    static func install(_ config: UploadConfig, password: String, completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }

        guard let file = bundledPlugin() else {
            done(.failure("Pluginet följer inte med den här kopian av appen. Hämta appen från GitHub-releasen."))
            return
        }
        guard let curlConfig = PluginUpload.curlConfig(config, password: password, localFile: file.path) else {
            done(.failure("Kontrollera server, port och användarnamn."))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            p.arguments = ["--silent", "--show-error", "--connect-timeout", "15", "--max-time", "90", "--config", "-"]
            let stdin = Pipe(), stderr = Pipe()
            p.standardInput = stdin
            p.standardError = stderr
            p.standardOutput = FileHandle.nullDevice
            do { try p.run() } catch { done(.failure("Kunde inte starta uppladdningen.")); return }
            stdin.fileHandleForWriting.write(Data(curlConfig.utf8))
            try? stdin.fileHandleForWriting.close()
            let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            done(outcome(for: p.terminationStatus, stderr: errText, proto: config.proto))
        }
    }

    private static func outcome(for code: Int32, stderr: String, proto: String) -> Outcome {
        if code == 0 { return .success }
        let low = stderr.lowercased()
        if proto == "sftp", code == 60 || code == 51 || low.contains("host key") || low.contains("known host") {
            return .unknownHostKey
        }
        switch code {
        case 6: return .failure("Hittar inte servern. Kontrollera adressen.")
        case 7: return .failure("Kunde inte ansluta. Kontrollera servern och porten.")
        case 28: return .failure("Servern svarade inte i tid.")
        case 67: return .failure("Fel användarnamn eller lösenord.")
        case 9, 78: return .failure("Mappen finns inte eller saknar skrivrättigheter. Kontrollera sökvägen.")
        case 35, 60, 64, 91: return .failure("Kunde inte skapa en krypterad anslutning. Prova SFTP eller ett annat protokoll.")
        default:
            let line = stderr.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? ""
            return .failure("Uppladdningen misslyckades (kod \(code)). \(line)")
        }
    }

    /// Sparar serverns SSH-nyckel i ~/.ssh/known_hosts, som `ssh` gör första gången man ansluter.
    static func trustHost(_ config: UploadConfig) -> Bool {
        var host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.lowercased().hasPrefix("sftp://") { host.removeFirst(7) }
        while host.hasSuffix("/") { host.removeLast() }
        guard !host.isEmpty, !host.contains(" "), !host.hasPrefix("-") else { return false }

        var args = ["-T", "10"]
        let port = config.port.trimmingCharacters(in: .whitespaces)
        if !port.isEmpty, port.allSatisfy(\.isNumber) { args += ["-p", port] }
        args.append(host)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keyscan")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let lines = (String(data: data, encoding: .utf8) ?? "")
            .split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }
        guard !lines.isEmpty else { return false }

        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("known_hosts")
        var existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        if !existing.isEmpty, !existing.hasSuffix("\n") { existing += "\n" }
        do {
            try (existing + lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch { return false }
    }
}
