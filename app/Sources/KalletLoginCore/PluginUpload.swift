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
    public static func remoteURL(_ c: UploadConfig) -> String? {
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
    public static func curlConfig(_ c: UploadConfig, password: String, localFile: String) -> String? {
        guard let url = remoteURL(c), !c.user.isEmpty else { return nil }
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
