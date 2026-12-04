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

    /// Sajtens adress som Search Console-egenskap av typen URL-prefix, till exempel "https://example.com/".
    /// Det är så Site Kit och de flesta sajter registreras. Null om adressen är ogiltig.
    static func urlPrefix(_ siteURL: String) -> String? {
        var u = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.contains("://") { u = "https://" + u }
        guard let c = URLComponents(string: u), let h = c.host?.lowercased(), !h.isEmpty else { return nil }
        return "\(c.scheme?.lowercased() ?? "https")://\(h)/"
    }

    /// Utan känd egenskap används sajtens adress som URL-prefix. Ligger sajten som domänegenskap
    /// i Search Console skriver man in den under Hantera sajter.
    public static func searchConsole(property: String?, siteURL: String) -> URL {
        var prop = (property ?? "").trimmingCharacters(in: .whitespaces)
        if prop.isEmpty, let p = urlPrefix(siteURL) { prop = p }
        guard !prop.isEmpty else { return URL(string: "https://search.google.com/search-console")! }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":/&=+?#")
        let enc = prop.addingPercentEncoding(withAllowedCharacters: allowed) ?? prop
        return URL(string: "https://search.google.com/search-console?resource_id=\(enc)")!
    }
}
