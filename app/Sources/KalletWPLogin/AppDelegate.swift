import AppKit
import KalletLoginCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SiteStore()
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindowController?
    private var search: SearchWindowController?
    private var themeUpdate: ThemeUpdateWindowController?
    private var claudeAccess: ClaudeAccessWindowController?
    private let checker = SiteChecker()
    private let updater = AppUpdater()
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: "Kallet WP Login")
            button.toolTip = "Kallet WP Login"
        }
        checker.onGoogleInfo = { [weak self] id, ga, sc in
            self?.store.updateGoogleInfo(id: id, analytics: ga, searchConsole: sc)
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        // Sök efter ny version en stund efter start och sedan var sjätte timme.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.updater.check(userInitiated: false) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.updater.check(userInitiated: false)
        }
    }

    /// Menyn byggs om varje gång den öppnas, så nya sajter syns direkt.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if store.sites.isEmpty {
            let empty = NSMenuItem(title: "Inga sajter ännu", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for site in store.sites {
                let submenus = Opener.useSubmenus
                let item = NSMenuItem(title: site.name, action: submenus ? nil : #selector(openSite(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = site.id
                if submenus { item.submenu = siteSubmenu(for: site) }
                // Visa senast kända status direkt och förnya den om den är äldre än en halv minut.
                if let known = checker.cached(site) { apply(known.status, to: item, linked: site.claudeLinked ?? false) } else { apply(.unknown, to: item, linked: site.claudeLinked ?? false) }
                if (checker.cached(site)?.age ?? .infinity) > 30 {
                    checker.check(site) { [weak self, weak item] status in
                        guard let self, let item else { return }
                        self.apply(status, to: item, linked: site.claudeLinked ?? false)
                    }
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        if store.sites.count > 8 {
            let find = NSMenuItem(title: "Sök sajt…", action: #selector(showSearch), keyEquivalent: "f")
            find.target = self
            menu.addItem(find)
        }
        let manage = NSMenuItem(title: "Hantera sajter…", action: #selector(showSettings), keyEquivalent: ",")
        manage.target = self
        menu.addItem(manage)
        let themes = NSMenuItem(title: "Uppdatera tema…", action: #selector(showThemeUpdate), keyEquivalent: "")
        themes.target = self
        menu.addItem(themes)
        let claude = NSMenuItem(title: "Claude-åtkomst…", action: #selector(showClaudeAccess), keyEquivalent: "")
        claude.target = self
        menu.addItem(claude)
        menu.addItem(.separator())
        if let v = updater.installedVersion {
            let restart = NSMenuItem(title: "Starta om för version \(v)", action: #selector(restartForUpdate), keyEquivalent: "")
            restart.target = self
            menu.addItem(restart)
        }
        let versionItem = NSMenuItem(title: "Version \(AppUpdater.currentVersion)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        let checkItem = NSMenuItem(title: "Sök efter uppdatering…", action: #selector(checkForUpdate), keyEquivalent: "")
        checkItem.target = self
        menu.addItem(checkItem)
        menu.addItem(NSMenuItem(title: "Avsluta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// Statusprick för inloggning. Sajter som är inlagda hos Claude får också en blå prick till höger.
    private func apply(_ status: SiteStatus, to item: NSMenuItem, linked: Bool) {
        item.image = AppDelegate.dots(status.color, linked: linked)
        item.toolTip = status.text + (linked ? "\nBlå prick: inlagd hos Claude." : "")
    }

    private static func dots(_ color: NSColor, linked: Bool) -> NSImage {
        let width: CGFloat = linked ? 22 : 10
        let img = NSImage(size: NSSize(width: width, height: 10), flipped: false) { _ in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: 8, height: 8)).fill()
            if linked {
                NSColor.systemBlue.setFill()
                NSBezierPath(ovalIn: NSRect(x: 13, y: 1, width: 8, height: 8)).fill()
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Inloggning, Search Console och Analytics för en sajt. Länkarna byggs när de behövs, så de följer sajtens senaste uppgifter.
    private func siteSubmenu(for site: Site) -> NSMenu {
        let sub = NSMenu()
        let login = NSMenuItem(title: "Logga in i WordPress", action: #selector(openSite(_:)), keyEquivalent: "")
        login.target = self
        login.representedObject = site.id
        sub.addItem(login)
        sub.addItem(.separator())
        let sc = NSMenuItem(title: "Search Console", action: #selector(openGoogle(_:)), keyEquivalent: "")
        sc.target = self
        sc.representedObject = GoogleLinks.searchConsole(property: site.searchConsoleProperty, siteURL: site.url)
        sub.addItem(sc)
        let ga = NSMenuItem(title: "Analytics", action: #selector(openGoogle(_:)), keyEquivalent: "")
        ga.target = self
        ga.representedObject = GoogleLinks.analytics(propertyID: site.analyticsPropertyID)
        if (site.analyticsPropertyID ?? "").isEmpty {
            ga.toolTip = "Id saknas. Öppnar Analytics i stället för just den här sajten. Skriv in id:t under Hantera sajter."
        }
        sub.addItem(ga)
        return sub
    }

    @objc private func openGoogle(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { Opener.openURL(url) }
    }

    @objc private func showClaudeAccess() {
        if claudeAccess == nil { claudeAccess = ClaudeAccessWindowController(store: store, checker: checker) }
        claudeAccess?.show()
    }

    @objc private func showThemeUpdate() {
        if themeUpdate == nil { themeUpdate = ThemeUpdateWindowController(store: store, checker: checker) }
        themeUpdate?.show()
    }

    @objc private func showSearch() {
        if search == nil { search = SearchWindowController(store: store) }
        search?.show()
    }

    @objc private func openSite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let site = store.sites.first(where: { $0.id == id }) else { return }
        Opener.open(site, store: store)
    }

    @objc private func checkForUpdate() { updater.check(userInitiated: true) }

    @objc private func restartForUpdate() { updater.relaunch() }

    @objc private func showSettings() {
        if settings == nil { settings = SettingsWindowController(store: store) }
        settings?.show()
    }
}
