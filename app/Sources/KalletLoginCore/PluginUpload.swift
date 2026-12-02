import Foundation

/// Hur pluginet laddas upp till en sajt. Lösenordet ingår inte.
public struct UploadConfig: Codable, Equatable {
    /// "sftp", "ftps" (FTP med TLS) eller "ftp" (okrypterat).
    public var proto: String
    public var host: String
    public var port: String
    public var user: String
    /// Mappen för mu-plugins, skriven som i FTP-programmet, till exempel /app_1234/wp-content/mu-plugins.
    public var dir: String

    public init(proto: String = "sftp", host: String = "", port: String = "", user: String = "",
                dir: String = "wp-content/mu-plugins") {
        self.proto = proto
        self.host = host
        self.port = port
        self.user = user
        self.dir = dir
    }
}

public enum PluginUpload {
    public static let fileName = "kallet-wp-login.php"

    /// Adressen filen laddas upp till, eller nil om uppgifterna inte räcker.
    /// SFTP: en sökväg som börjar med / är absolut, annars relativ till hemmappen.
    /// FTP/FTPS: sökvägen räknas från mappen servern loggar in i (de flesta webbhotell låser in kontot där).
    public static func remoteURL(_ c: UploadConfig, fileName: String = PluginUpload.fileName) -> String? {
        var host = c.host.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["sftp://", "ftps://", "ftp://"] where host.lowercased().hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        while host.hasSuffix("/") { host.removeLast() }
        guard !host.isEmpty, !host.contains(" "), !host.contains("/") else { return nil }

        let port = c.port.trimmingCharacters(in: .whitespaces)
        guard port.isEmpty || (port.allSatisfy(\.isNumber) && (1...65535).contains(Int(port) ?? 0)) else { return nil }
        let hostPart = port.isEmpty ? host : "\(host):\(port)"

        let dir = c.dir.trimmingCharacters(in: .whitespacesAndNewlines)
        let absolute = dir.hasPrefix("/")
        let segments = dir.split(separator: "/").map(String.init).filter { $0 != "." && $0 != ".." && !$0.isEmpty }
        let encoded = segments.compactMap { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
        let path = (encoded + [fileName]).joined(separator: "/")

        switch c.proto {
        case "sftp": return "sftp://\(hostPart)/" + (absolute ? "" : "~/") + path
        case "ftps", "ftp": return "ftp://\(hostPart)/" + path
        default: return nil
        }
    }

    /// Värd och port för SFTP via ssh.
    public static func sshConnection(_ c: UploadConfig) -> (host: String, port: String)? {
        var host = c.host.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.lowercased().hasPrefix("sftp://") { host.removeFirst(7) }
        while host.hasSuffix("/") { host.removeLast() }
        let user = c.user.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !host.contains(" "), !host.contains("/"), !host.hasPrefix("-"),
              !user.isEmpty, !user.contains(" "), !user.hasPrefix("-"), !user.contains("@") else { return nil }
        let port = c.port.trimmingCharacters(in: .whitespaces)
        guard port.isEmpty || (port.allSatisfy(\.isNumber) && (1...65535).contains(Int(port) ?? 0)) else { return nil }
        return (host, port)
    }

    /// Värd, port och mapp för SFTP via ssh. Mappen är absolut om den börjar med "/", annars relativ hemmappen.
    public static func sshTarget(_ c: UploadConfig) -> (host: String, port: String, dir: String)? {
        guard let conn = sshConnection(c) else { return nil }
        let dir = c.dir.trimmingCharacters(in: .whitespacesAndNewlines)
        let segs = dir.split(separator: "/").map(String.init).filter { $0 != "." && $0 != ".." && !$0.isEmpty }
        guard !segs.isEmpty, !segs.contains(where: { $0.contains("'") || $0.contains("\n") }) else { return nil }
        return (conn.host, conn.port, (dir.hasPrefix("/") ? "/" : "") + segs.joined(separator: "/"))
    }

    // MARK: Nyckelfil

    public static let keyFileName = "kallet-wp-login-key.php"

    /// En slumpad nyckel på 64 hexadecimala tecken.
    public static func generateSecret() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    /// PHP-filen som lägger nyckeln i en konstant. Laddas före pluginet eftersom "-" sorteras före ".".
    public static func keyFileContents(secret: String) -> String? {
        guard secret.count >= 32, secret.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "<?php\nif ( ! defined( 'ABSPATH' ) ) { exit; }\nif ( ! defined( 'KALLET_LOGIN_SECRET' ) ) { define( 'KALLET_LOGIN_SECRET', '\(secret)' ); }\n"
    }

    // MARK: Hitta mappen

    /// Gör om utdata från `find . -type d -name wp-content` till förslag på mu-plugins-mappar.
    public static func muPluginDirs(fromFind output: String) -> [String] {
        var out: [String] = []
        for raw in output.split(separator: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("./") { line.removeFirst(2) }
            guard line.hasSuffix("wp-content"), !line.hasPrefix("/"), !line.contains("'"), !line.contains(".."),
                  !line.contains(" "), !line.contains("/wp-content/") else { continue }
            let dir = line + "/mu-plugins"
            if !out.contains(dir) { out.append(dir) }
        }
        return Array(out.sorted { $0.count < $1.count }.prefix(10))
    }

    /// Värde inom citattecken för curls konfigurationsformat.
    static func quote(_ s: String) -> String {
        var out = "\""
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        return out + "\""
    }

    /// Text att skicka till `curl --config -`. Uppgifterna går via stdin, så lösenordet syns aldrig i processlistan.
    public static func curlConfig(_ c: UploadConfig, password: String, localFile: String,
                                  remoteName: String = PluginUpload.fileName) -> String? {
        guard let url = remoteURL(c, fileName: remoteName), !c.user.isEmpty else { return nil }
        var lines = [
            "url = \(quote(url))",
            "user = \(quote(c.user + ":" + password))",
            "upload-file = \(quote(localFile))",
            "ftp-create-dirs",
        ]
        if c.proto == "ftps" { lines.append("ssl-reqd") }
        return lines.joined(separator: "\n") + "\n"
    }
}
