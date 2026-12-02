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

    /// Körs i bakgrunden. `completion` anropas på huvudtråden.
    static func install(_ config: UploadConfig, password: String, completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }

        guard let file = bundledPlugin() else {
            done(.failure("Pluginet följer inte med den här kopian av appen. Hämta appen från GitHub-releasen."))
            return
        }
        if config.proto == "sftp" {
            installViaSSH(config, password: password, file: file, completion: completion)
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

    /// macOS egen curl saknar SFTP, så SFTP går via `ssh`. Lösenordet ges via SSH_ASKPASS.
    private static func installViaSSH(_ config: UploadConfig, password: String, file: URL,
                                      completion: @escaping (Outcome) -> Void) {
        func done(_ o: Outcome) { DispatchQueue.main.async { completion(o) } }
        guard let t = PluginUpload.sshTarget(config) else {
            done(.failure("Kontrollera server, port, användarnamn och mapp."))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("kallet-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: tmp) }
            do {
                try fm.createDirectory(at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                let ask = tmp.appendingPathComponent("ask.sh")
                try "#!/bin/sh\nprintf '%s\\n' \"$KALLET_PW\"\n".write(to: ask, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ask.path)
                guard let input = try? FileHandle(forReadingFrom: file) else { done(.failure("Kunde inte läsa pluginet.")); return }

                let remote = "'" + t.dir + "'"
                var args = ["-T", "-o", "StrictHostKeyChecking=yes", "-o", "PubkeyAuthentication=no",
                            "-o", "PreferredAuthentications=password,keyboard-interactive",
                            "-o", "NumberOfPasswordPrompts=1", "-o", "ConnectTimeout=15"]
                if !t.port.isEmpty { args += ["-p", t.port] }
                args += ["\(config.user.trimmingCharacters(in: .whitespaces))@\(t.host)",
                         "mkdir -p \(remote) && cat > \(remote)/\(PluginUpload.fileName)"]

                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
                p.arguments = args
                var env = ProcessInfo.processInfo.environment
                env["SSH_ASKPASS"] = ask.path
                env["SSH_ASKPASS_REQUIRE"] = "force"
                env["DISPLAY"] = env["DISPLAY"] ?? "kallet"
                env["KALLET_PW"] = password
                p.environment = env
                p.standardInput = input
                let err = Pipe()
                p.standardError = err
                p.standardOutput = FileHandle.nullDevice
                try p.run()
                let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                p.waitUntilExit()
                if p.terminationStatus == 0 { done(.success); return }
                let low = errText.lowercased()
                if low.contains("host key verification failed") {
                    done(.unknownHostKey)
                } else if low.contains("permission denied") {
                    done(.failure("Fel användarnamn eller lösenord."))
                } else if low.contains("could not resolve") {
                    done(.failure("Hittar inte servern. Kontrollera adressen."))
                } else if low.contains("refused") || low.contains("timed out") {
                    done(.failure("Kunde inte ansluta. Kontrollera servern och porten."))
                } else {
                    let line = errText.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
                    done(.failure("Uppladdningen misslyckades (kod \(p.terminationStatus)). \(line)"))
                }
            } catch {
                done(.failure("Kunde inte starta uppladdningen."))
            }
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
