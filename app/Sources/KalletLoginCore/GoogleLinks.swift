import Foundation

/// Genvägar till Google Analytics och Search Console för en sajt.
public enum GoogleLinks {
    public static func analytics(propertyID: String?) -> URL {
        let id = (propertyID ?? "").trimmingCharacters(in: .whitespaces)
        if !id.isEmpty, id.allSatisfy(\.isNumber) {
            return URL(string: "https://analytics.google.com/analytics/web/#/p\(id)/reports/intelligenthome")!
        }
        return URL(string: "https://analytics.google.com/analytics/web/")!
    }

    /// Värdnamnet utan "www." eller null om adressen är ogiltig.
    static func host(_ siteURL: String) -> String? {
        var u = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.contains("://") { u = "https://" + u }
        guard let h = URLComponents(string: u)?.host?.lowercased(), !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// Utan känd egenskap gissas domänegenskapen (sc-domain:), som Google själv rekommenderar.
    public static func searchConsole(property: String?, siteURL: String) -> URL {
        var prop = (property ?? "").trimmingCharacters(in: .whitespaces)
        if prop.isEmpty, let h = host(siteURL) { prop = "sc-domain:" + h }
        guard !prop.isEmpty else { return URL(string: "https://search.google.com/search-console")! }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":/&=+?#")
        let enc = prop.addingPercentEncoding(withAllowedCharacters: allowed) ?? prop
        return URL(string: "https://search.google.com/search-console?resource_id=\(enc)")!
    }
}
