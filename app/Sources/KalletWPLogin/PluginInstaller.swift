import AppKit
import KalletLoginCore

/// Laddar upp pluginet som följer med i appen till en sajt via SFTP, FTPS eller FTP.
/// Använder macOS egen `curl` för FTP/FTPS och `ssh` för SFTP. Uppgifterna går via stdin, så lösenordet syns inte för andra program.
enum PluginInstaller {
    enum Outcome {
        case success
        case unknownHostKey
        case failure(String)
    }

    static func bundledPlugin() -> URL? {
        Bundle.main.url(forResource: "kallet-wp-login", withExtension: "php")
    }

    private struct SSHResult { let status: Int32; let out: String; let err: String }

    /// Laddar upp pluginet och, om `keySecret` anges, en fil som lägger sajtens nyckel i en konstant.
    /// Körs i bakgrunden. `completion` anropas på huvudtråden.
    static func install(_ config: UploadConfig, password: String, keySecret: String? = nil,
                        completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }

        guard let plugin = bundledPlugin() else {
            done(.failure("Pluginet följer inte med den här kopian av appen. Hämta appen från GitHub-releasen."))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("kallet-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: tmp) }
            var files = [plugin]
            if let secret = keySecret {
                guard let php = PluginUpload.keyFileContents(secret: secret) else { done(.failure("Ogiltig nyckel.")); return }
                do {
                    try fm.createDirectory(at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                    let key = tmp.appendingPathComponent(PluginUpload.keyFileName)
                    try php.write(to: key, atomically: true, encoding: .utf8)
                    files.append(key)
                } catch { done(.failure("Kunde inte förbereda nyckelfilen.")); return }
            }
            for file in files {
                let outcome = config.proto == "sftp"
                    ? uploadViaSSH(config, password: password, file: file)
                    : uploadViaCurl(config, password: password, file: file)
                if case .success = outcome { continue }
                done(outcome)
                return
            }
            done(.success)
        }
    }

    /// Letar efter wp-content-mappar på servern (bara SFTP). Returnerar förslag på mu-plugins-mappar.
    static func findFolders(_ config: UploadConfig, password: String, completion: @escaping (Result<[String], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = runSSH(config, password: password,
                           command: "find . -maxdepth 4 -type d -name wp-content 2>/dev/null; true", stdinFile: nil)
            DispatchQueue.main.async {
                guard let r else { completion(.failure(NSError(domain: "kallet", code: 1))); return }
                if r.status != 0 { completion(.failure(NSError(domain: "kallet", code: Int(r.status),
                                                               userInfo: [NSLocalizedDescriptionKey: sshMessage(r.err)]))); return }
                completion(.success(PluginUpload.muPluginDirs(fromFind: r.out)))
            }
        }
    }

    private static func uploadViaCurl(_ config: UploadConfig, password: String, file: URL) -> Outcome {
        guard let curlConfig = PluginUpload.curlConfig(config, password: password, localFile: file.path,
                                                       remoteName: file.lastPathComponent) else {
            return .failure("Kontrollera server, port och användarnamn.")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["--silent", "--show-error", "--connect-timeout", "15", "--max-time", "90", "--config", "-"]
        let stdin = Pipe(), stderr = Pipe()
        p.standardInput = stdin
        p.standardError = stderr
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure("Kunde inte starta uppladdningen.") }
        stdin.fileHandleForWriting.write(Data(curlConfig.utf8))
        try? stdin.fileHandleForWriting.close()
        let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        return outcome(for: p.terminationStatus, stderr: errText, proto: config.proto)
    }

    /// macOS egen curl saknar SFTP, så SFTP går via `ssh`. Lösenordet ges via SSH_ASKPASS.
    private static func uploadViaSSH(_ config: UploadConfig, password: String, file: URL) -> Outcome {
        guard let t = PluginUpload.sshTarget(config) else {
            return .failure("Kontrollera server, port, användarnamn och mapp.")
        }
        let remote = "'" + t.dir + "'"
        let name = file.lastPathComponent
        guard !name.contains("'") else { return .failure("Ogiltigt filnamn.") }
        guard let r = runSSH(config, password: password,
                             command: "mkdir -p \(remote) && cat > \(remote)/\(name)", stdinFile: file) else {
            return .failure("Kunde inte starta uppladdningen.")
        }
        if r.status == 0 { return .success }
        if r.err.lowercased().contains("host key verification failed") { return .unknownHostKey }
        return .failure(sshMessage(r.err, code: r.status))
    }

    private static func sshMessage(_ err: String, code: Int32 = 255) -> String {
        let low = err.lowercased()
        if low.contains("permission denied") { return "Fel användarnamn eller lösenord." }
        if low.contains("could not resolve") { return "Hittar inte servern. Kontrollera adressen." }
        if low.contains("refused") || low.contains("timed out") { return "Kunde inte ansluta. Kontrollera servern och porten." }
        if low.contains("host key verification failed") { return "Servern är inte verifierad ännu." }
        let line = err.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
        return "Uppladdningen misslyckades (kod \(code)). \(line)"
    }

    /// Kör ett kommando på servern med ssh. Blockerar, så anropa från bakgrunden.
    private static func runSSH(_ config: UploadConfig, password: String, command: String, stdinFile: URL?) -> SSHResult? {
        guard let conn = PluginUpload.sshConnection(config) else { return nil }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("kallet-ssh-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        do {
            try fm.createDirectory(at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let ask = tmp.appendingPathComponent("ask.sh")
            try "#!/bin/sh\nprintf '%s\\n' \"$KALLET_PW\"\n".write(to: ask, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ask.path)

            var args = ["-T", "-o", "StrictHostKeyChecking=yes", "-o", "PubkeyAuthentication=no",
                        "-o", "PreferredAuthentications=password,keyboard-interactive",
                        "-o", "NumberOfPasswordPrompts=1", "-o", "ConnectTimeout=15"]
            if !conn.port.isEmpty { args += ["-p", conn.port] }
            args += ["\(config.user.trimmingCharacters(in: .whitespaces))@\(conn.host)", command]

            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["SSH_ASKPASS"] = ask.path
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env["DISPLAY"] = env["DISPLAY"] ?? "kallet"
            env["KALLET_PW"] = password
            p.environment = env
            if let f = stdinFile {
                guard let input = try? FileHandle(forReadingFrom: f) else { return nil }
                p.standardInput = input
            } else {
                p.standardInput = FileHandle.nullDevice
            }
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            try p.run()
            // Läs båda rören så att ssh aldrig blockeras på fulla buffertar.
            final class Box { var data = Data() }
            let outBox = Box()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                outBox.data = out.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            let errData = err.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            p.waitUntilExit()
            return SSHResult(status: p.terminationStatus,
                             out: String(data: outBox.data, encoding: .utf8) ?? "",
                             err: String(data: errData, encoding: .utf8) ?? "")
        } catch {
            return nil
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
