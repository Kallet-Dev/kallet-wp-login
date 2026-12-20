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
    private lazy var macAccess = MacAccess(store: store, checker: checker)
    private var macTimer: Timer?
    private let updater = AppUpdater()
    private var updateTimer: Timer?
    private var supportTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: "Kallet WP Login")
            button.toolTip = "Kallet WP Login"
        }
        checker.onGoogleInfo = { [weak self] id, ga, sc in
            self?.store.updateGoogleInfo(id: id, analytics: ga, searchConsole: sc)
        }
        // Blå prick bara när Claudes lösenord har använts, alltså när Claude faktiskt har loggat in.
        checker.onClaudeUsed = { [weak self] id, used in self?.store.setClaudeLinked([id], used) }
        // Menyikonen får en grön eller röd prick när Support-panelen har rapporterat sitt läge.
        checker.onSupport = { [weak self] info in self?.updateIcon(info.level) }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        // Ser till att Claude-trådar på den här Macen når sajterna: en stund efter start och sedan var sjätte timme.
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.macAccess.sync() }
        macTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.macAccess.sync() }

        // Hämtar läget i Support-panelen en stund efter start och sedan varje timme, så pricken är rätt redan när menyn öppnas.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.refreshSupport() }
        supportTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.refreshSupport() }
        // Sök efter ny version en stund efter start och sedan var sjätte timme.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.updater.check(userInitiated: false) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.updater.check(userInitiated: false)
        }
    }

    private func updateIcon(_ level: SupportInfo.Level) {
        guard let button = statusItem?.button,
              let key = NSImage(systemSymbolName: "key.fill", accessibilityDescription: "Kallet WP Login") else { return }
        let dotColor: NSColor = level == .ok ? .systemGreen : .systemRed
        let size = NSSize(width: 21, height: 18)
        // Ritas om varje gång den visas, så att nyckeln följer ljust och mörkt läge.
        let img = NSImage(size: size, flipped: false) { rect in
            let cfg = NSImage.SymbolConfiguration(paletteColors: [NSColor.labelColor])
            let sym = key.withSymbolConfiguration(cfg) ?? key
            let s = sym.size
            sym.draw(in: NSRect(x: 1, y: (rect.height - s.height) / 2 + 1, width: s.width, height: s.height))
            dotColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.width - 9, y: 0, width: 8, height: 8)).fill()
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = level == .ok ? "Kallet WP Login, allt lugnt" : "Kallet WP Login, något behöver fixas"
        button.image = img
    }

    private func refreshSupport() {
        for site in store.sites { checker.check(site) { _ in } }
    }

    /// Menyn byggs om varje gång den öppnas, så nya sajter syns direkt.
    func menuNeedsUpdate(_ menu: NSMenu) {
        macAccess.syncIfDue()
        menu.removeAllItems()
        // Längst upp: länk till Support-panelen med grön prick (lugnt) eller röd (något behöver fixas).
        if let info = checker.support {
            let title = info.level == .bad && info.count > 0 ? "Support-panelen · \(info.count) att göra" : "Support-panelen"
            let item = NSMenuItem(title: title, action: #selector(openSupport(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = info.url
            item.image = AppDelegate.dot(info.level == .ok ? .systemGreen : .systemRed)
            item.toolTip = info.text
            menu.addItem(item)
            menu.addItem(.separator())
        }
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
                if let known = checker.cached(site) { apply(known.status, to: item, site: site) } else { apply(.unknown, to: item, site: site) }
                if (checker.cached(site)?.age ?? .infinity) > 30 {
                    checker.check(site) { [weak self, weak item] status in
                        guard let self, let item else { return }
                        self.apply(status, to: item, site: site)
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

    /// En prick per sajt. Lila = Claude är påslagen just nu. Blå = fungerar och är inlagd hos Claude.
    /// Annars grön, orange eller röd efter inloggningsstatus, så ett fel syns även på en sajt som är inlagd hos Claude.
    private func apply(_ status: SiteStatus, to item: NSMenuItem, site: Site) {
        let linked = site.claudeLinked ?? false
        var color = status.color
        var note = ""
        if case .ok = status {
            if let st = checker.claude[site.id], st.exists, st.enabled, let until = st.until, until > Date() {
                color = .systemPurple
                if until.timeIntervalSince1970 > 4_000_000_000 {
                    note = "\nClaude är påslagen tills vidare."
                } else {
                    let f = DateFormatter()
                    f.dateFormat = "HH:mm"
                    note = "\nClaude är påslagen till \(f.string(from: until))."
                }
            } else if linked {
                color = .systemBlue
                note = "\nInlagd hos Claude."
            }
        }
        item.image = AppDelegate.dot(color)
        item.toolTip = status.text + note
    }

    private static func dot(_ color: NSColor) -> NSImage {
        let img = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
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
        // Claude-åtkomst: visas när sajten har ställts in. Tillståndet är det som senast kontrollerades.
        if let st = checker.claude[site.id], st.exists {
            sub.addItem(.separator())
            let live = st.enabled && (st.until ?? .distantPast) > Date()
            let claude = NSMenuItem(title: live ? "Slå av Claude (\(ClaudeAccess.describe(st).lowercased()))" : "Slå på Claude i 4 timmar",
                                    action: live ? #selector(claudeOff(_:)) : #selector(claudeOn(_:)), keyEquivalent: "")
            claude.target = self
            claude.representedObject = site.id
            sub.addItem(claude)
        }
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

    @objc private func claudeOn(_ sender: NSMenuItem) { setClaude(sender, on: true) }
    @objc private func claudeOff(_ sender: NSMenuItem) { setClaude(sender, on: false) }

    private func setClaude(_ sender: NSMenuItem, on: Bool) {
        guard let id = sender.representedObject as? UUID, let site = store.sites.first(where: { $0.id == id }) else { return }
        guard let secret = SecretStore.stored(site.id.uuidString) else {
            Opener.alert("Nyckel saknas för \(site.name)", "Klistra in nyckeln under Hantera sajter.")
            return
        }
        ClaudeAccessClient.perform(on ? "on" : "off", site: site, secret: secret, minutes: on ? 240 : 0) { [weak self] result in
            switch result {
            case .failure(let e):
                Opener.alert("Kunde inte ändra Claude-åtkomsten på \(site.name)", e.message)
            case .success(let obj):
                let until = (obj["until"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                let state = ClaudeAccess.State(exists: true, enabled: on, until: on ? until : nil,
                                               role: self?.checker.claude[site.id]?.role ?? "")
                self?.checker.setClaude(site.id, state)
                Opener.alert(on ? "Claude har åtkomst till \(site.name)" : "Claude-åtkomsten på \(site.name) är avstängd",
                             on ? "Åtkomsten gäller i 4 timmar eller tills du slår av den." : "Claude kan inte längre arbeta på sajten.")
            }
        }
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

    /// Länkar från Kallet WordPress Support-panelen (kalletwplogin://add och kalletwplogin://remove).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handlePanelLink(url) }
    }

    private func handlePanelLink(_ url: URL) {
        guard let link = AppLink.parse(url) else {
            Opener.alert("Länken kunde inte läsas", "Länken från panelen är ogiltig eller för gammal. Prova igen från panelen.")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        switch link {
        case .add(let c):
            let existing = store.site(withURL: c.url)
            let a = NSAlert()
            a.messageText = existing == nil ? "Lägga till \(c.name)?" : "Uppdatera \(existing?.name ?? c.name)?"
            a.informativeText = "Adress: \(c.url)\nAnvändare: \(c.user)\n\nLänken kommer från panelen. Klicka Avbryt om du inte själv tryckte på knappen."
            a.addButton(withTitle: existing == nil ? "Lägg till" : "Uppdatera")
            a.addButton(withTitle: "Avbryt")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            var site = existing ?? Site(name: c.name, url: c.url, user: c.user)
            site.user = c.user
            store.upsert(site, secret: c.secret)
            settings?.refresh()
            Opener.alert(existing == nil ? "\(site.name) är tillagd" : "\(site.name) är uppdaterad",
                         "Sajten finns nu i menyn. Pricken blir grön om pluginet är installerat och nyckeln stämmer.")
        case .remove(let u):
            guard let site = store.site(withURL: u) else {
                Opener.alert("Sajten finns inte i appen", "\(u) finns inte bland sajterna i appen, så inget togs bort.")
                return
            }
            let a = NSAlert()
            a.messageText = "Ta bort \(site.name)?"
            a.informativeText = "Sajten och dess sparade nyckel tas bort från den här Macen. Själva sajten och pluginet på den påverkas inte.\n\nLänken kommer från panelen. Klicka Avbryt om du inte själv tryckte på knappen."
            a.addButton(withTitle: "Ta bort")
            a.addButton(withTitle: "Avbryt")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            store.remove(site)
            settings?.refresh()
        }
    }

    @objc private func openSupport(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func showSettings() {
        if settings == nil { settings = SettingsWindowController(store: store) }
        settings?.show()
    }
}
