import AppKit
import KalletLoginCore

enum Opener {
    static let browserKey = "browserBundleID"

    static func open(_ site: Site, store: SiteStore) {
        guard let secret = store.secret(for: site) else {
            alert("Nyckel saknas för \(site.name)", "Öppna Hantera sajter och klistra in nyckeln från pluginet.")
            return
        }
        guard let url = LoginLink.makeURL(siteURL: site.url, user: site.user, secret: secret) else {
            alert("Ogiltiga uppgifter för \(site.name)", "Kontrollera adress och användarnamn.")
            return
        }
        openURL(url)
    }

    /// Öppnar en länk i vald webbläsare (eller standardwebbläsaren).
    static func openURL(_ url: URL) {
        if let id = UserDefaults.standard.string(forKey: browserKey),
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    static let submenuKey = "siteSubmenus"
    /// Undermeny per sajt (på som standard).
    static var useSubmenus: Bool {
        UserDefaults.standard.object(forKey: submenuKey) == nil ? true : UserDefaults.standard.bool(forKey: submenuKey)
    }

    /// Webbläsare som kan öppna https-länkar: (bundle-id, namn).
    static func browsers() -> [(id: String, name: String)] {
        guard let probe = URL(string: "https://example.com") else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { appURL in
            guard let id = Bundle(url: appURL)?.bundleIdentifier else { return nil }
            return (id, FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: ""))
        }
    }

    static func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
