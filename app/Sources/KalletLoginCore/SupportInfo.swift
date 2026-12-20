import Foundation

/// Läget i Kallet WordPress Support-panelen, som panelsajten rapporterar i sitt statussvar.
public struct SupportInfo: Equatable {
    public enum Level: String { case ok, bad }
    public let level: Level
    public let count: Int
    public let text: String
    public let url: URL

    public init(level: Level, count: Int, text: String, url: URL) {
        self.level = level; self.count = count; self.text = text; self.url = url
    }

    /// Tolkar `support`-objektet i svaret. Allt som inte stämmer ger nil, så menyn bara saknar raden.
    public static func parse(_ obj: [String: Any]?) -> SupportInfo? {
        guard let obj,
              let l = obj["level"] as? String, let level = Level(rawValue: l),
              let u = obj["url"] as? String, let url = URL(string: u),
              url.scheme?.lowercased() == "https", (url.host ?? "").isEmpty == false else { return nil }
        let count = max(0, min(obj["count"] as? Int ?? 0, 9999))
        let text = String(((obj["text"] as? String) ?? "").prefix(300))
        return SupportInfo(level: level, count: count, text: text, url: url)
    }
}
