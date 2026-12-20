import AppKit
import KalletLoginCore

/// Fönstret "Hantera sajter", byggt med AppKit så att det inte kräver SwiftUI-makron.
final class SettingsWindowController: NSObject, NSTextFieldDelegate {
    private let store: SiteStore
    private let window: NSWindow
    private let sitePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let nameField = NSTextField()
    private let urlField = NSTextField()
    private let userField = NSTextField()
    private let secretField = NSSecureTextField()
    private let gaField = NSTextField()
    private let scField = NSTextField()
    private let submenuCheck = NSButton(checkboxWithTitle: "Visa Search Console och Analytics under varje sajt (då blir inloggning två klick)", target: nil, action: nil)
    private let browserPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let protoPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let ftpUserField = NSTextField()
    private let ftpPassField = NSSecureTextField()
    private let dirField = NSComboBox()
    private let hostingPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let ftpBox = NSStackView()
    private var ftpToggle: NSButton?
    private var findButton: NSButton?
    private var mainStack: NSStackView?
    private var installButton: NSButton?
    private var deleteBtn: NSButton?
    private var current: Site? // nil = ny sajt

    init(store: SiteStore) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 360),
                          styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Kallet WP Login – sajter"
        window.isReleasedWhenClosed = false
        buildUI()
        reload()
        window.center()
    }

    /// Läser om listan, till exempel efter att en sajt lagts till eller tagits bort utifrån.
    func refresh() { reload() }

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Gränssnitt

    private func buildUI() {
        sitePopup.target = self
        sitePopup.action = #selector(siteChanged)

        let pasteButton = NSButton(title: "Klistra in från urklipp", target: self, action: #selector(pasteConfig))
        let deleteButton = NSButton(title: "Ta bort", target: self, action: #selector(deleteSite))
        deleteBtn = deleteButton
        let exportButton = NSButton(title: "Kopiera alla", target: self, action: #selector(exportAll))
        exportButton.toolTip = "Kopierar alla sajter och nycklar till urklipp, så att du kan klistra in dem på iPhone"
        let topRow = NSStackView(views: [sitePopup, pasteButton, exportButton, deleteButton])
        topRow.orientation = .horizontal
        topRow.spacing = 8

        secretField.placeholderString = "Klistra in nyckeln"
        gaField.placeholderString = "Hämtas automatiskt om Site Kit finns. Annars siffrorna från GA4."
        scField.placeholderString = "Valfritt. Standard: sajtens adress. Domänegenskap: sc-domain:exempel.se"
        let grid = NSGridView(views: [
            [label("Namn"), nameField],
            [label("Adress"), urlField],
            [label("Användare"), userField],
            [label("Nyckel"), secretField],
            [label("Analytics-id"), gaField],
            [label("Search Console"), scField],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.rowSpacing = 8
        grid.columnSpacing = 10

        let saveButton = NSButton(title: "Spara", target: self, action: #selector(saveSite))
        saveButton.keyEquivalent = "\r"
        let saveRow = NSStackView(views: [NSView(), saveButton])
        saveRow.orientation = .horizontal

        browserPopup.target = self
        browserPopup.action = #selector(browserChanged)
        let browserRow = NSStackView(views: [label("Webbläsare"), browserPopup])
        browserRow.orientation = .horizontal
        browserRow.spacing = 10

        // Uppladdning av pluginet via FTP/SFTP. Dold tills man behöver den.
        for (title, id) in [("SFTP (säkrast)", "sftp"), ("FTPS (FTP med kryptering)", "ftps"), ("FTP (okrypterat)", "ftp")] {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = id
            protoPopup.menu?.addItem(item)
        }
        protoPopup.target = self
        protoPopup.action = #selector(protoChanged)
        hostingPopup.target = self
        hostingPopup.action = #selector(hostingChanged)
        portField.placeholderString = "22"
        dirField.placeholderString = "wp-content/mu-plugins"
        dirField.completes = true
        ftpUserField.delegate = self

        let toggle = NSButton(title: "▸  Installera pluginet från appen", target: self, action: #selector(toggleFTP))
        toggle.isBordered = false
        toggle.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        ftpToggle = toggle

        let ftpHint = NSTextField(wrappingLabelWithString: "Fyll i uppgifterna från webbhotellet. Fyller du också i namn, adress och användare högst upp skapar appen en nyckel och sparar sajten, så du behöver inte kopiera något från WordPress. Uppgifterna sparas bara på den här Macen.")
        ftpHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        ftpHint.textColor = .secondaryLabelColor
        let find = NSButton(title: "Hitta mappen", target: self, action: #selector(findFolders))
        find.toolTip = "Letar efter wp-content på servern (bara SFTP)"
        findButton = find
        let dirRow = NSStackView(views: [dirField, find])
        dirRow.orientation = .horizontal
        dirRow.spacing = 8
        let ftpGrid = NSGridView(views: [
            [label("Webbhotell"), hostingPopup],
            [label("Protokoll"), protoPopup],
            [label("Server"), hostField],
            [label("Port"), portField],
            [label("Användare"), ftpUserField],
            [label("Lösenord"), ftpPassField],
            [label("Mapp"), dirRow],
        ])
        ftpGrid.column(at: 0).xPlacement = .trailing
        ftpGrid.column(at: 1).xPlacement = .fill
        ftpGrid.rowSpacing = 8
        ftpGrid.columnSpacing = 10
        let install = NSButton(title: "Spara sajten och installera pluginet", target: self, action: #selector(installPlugin))
        installButton = install
        let installRow = NSStackView(views: [NSView(), install])
        installRow.orientation = .horizontal

        ftpBox.orientation = .vertical
        ftpBox.alignment = .leading
        ftpBox.spacing = 12
        for v in [ftpHint, ftpGrid, installRow] { ftpBox.addArrangedSubview(v) }
        for v in [ftpHint, ftpGrid, installRow] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.leadingAnchor.constraint(equalTo: ftpBox.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: ftpBox.trailingAnchor).isActive = true
        }
        ftpBox.isHidden = true

        let divider = NSBox.separator()
        let divider2 = NSBox.separator()
        submenuCheck.target = self
        submenuCheck.action = #selector(submenuChanged)
        submenuCheck.state = Opener.useSubmenus ? .on : .off
        let stack = NSStackView(views: [topRow, grid, saveRow, divider, toggle, ftpBox, divider2, browserRow, submenuCheck])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        mainStack = stack

        for v in [grid, saveRow, divider, ftpBox, divider2] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.leadingAnchor.constraint(equalTo: stack.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor).isActive = true
        }

        guard let content = window.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])

        // Webbläsarlistan.
        browserPopup.addItem(withTitle: "Standardwebbläsare")
        browserPopup.lastItem?.representedObject = ""
        for b in Opener.browsers() {
            browserPopup.addItem(withTitle: b.name)
            browserPopup.lastItem?.representedObject = b.id
        }
        let saved = UserDefaults.standard.string(forKey: Opener.browserKey) ?? ""
        if let i = browserPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == saved }) {
            browserPopup.selectItem(at: i)
        }
        fitWindow(animate: false)
    }

    /// Fönstrets höjd följer innehållet, så det blir kort när FTP-delen är dold.
    private func fitWindow(animate: Bool) {
        guard let content = window.contentView, let stack = mainStack else { return }
        content.layoutSubtreeIfNeeded()
        let h = stack.fittingSize.height + 40
        let target = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 700, height: h))
        var f = window.frame
        f.origin.y += f.height - target.height
        f.size.height = target.height
        window.setFrame(f, display: true, animate: animate)
    }

    private func setFTPExpanded(_ open: Bool, animate: Bool) {
        ftpBox.isHidden = !open
        ftpToggle?.title = (open ? "▾" : "▸") + "  Installera pluginet från appen"
        fitWindow(animate: animate)
    }

    @objc private func toggleFTP() { setFTPExpanded(ftpBox.isHidden, animate: true) }

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    // MARK: Data → gränssnitt

    private func reload() {
        sitePopup.removeAllItems()
        // Egna menyobjekt: addItem(withTitle:) slår ihop poster med samma titel.
        for s in store.sites {
            let item = NSMenuItem(title: "\(s.name) – \(s.url)", action: nil, keyEquivalent: "")
            item.representedObject = s.id
            sitePopup.menu?.addItem(item)
        }
        if !store.sites.isEmpty { sitePopup.menu?.addItem(.separator()) }
        sitePopup.menu?.addItem(NSMenuItem(title: "Ny sajt…", action: nil, keyEquivalent: ""))

        if let cur = current, let i = store.sites.firstIndex(where: { $0.id == cur.id }) {
            sitePopup.selectItem(at: i)
        } else {
            current = nil
            sitePopup.selectItem(at: sitePopup.numberOfItems - 1)
        }
        fillFields()
    }

    private func fillFields() {
        deleteBtn?.isEnabled = current != nil
        nameField.stringValue = current?.name ?? ""
        urlField.stringValue = current?.url ?? "https://"
        userField.stringValue = current?.user ?? ""
        gaField.stringValue = current?.analyticsPropertyID ?? ""
        scField.stringValue = current?.searchConsoleProperty ?? ""
        secretField.stringValue = ""
        let hasSecret = current.map { store.hasSecret(for: $0) } ?? false
        secretField.placeholderString = hasSecret ? "Sparad" : "Klistra in nyckeln"

        let up = current?.upload ?? UploadConfig()
        if let i = protoPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == up.proto }) { protoPopup.selectItem(at: i) }
        hostField.stringValue = up.host
        portField.stringValue = up.port
        ftpUserField.stringValue = up.user
        dirField.stringValue = up.dir
        ftpPassField.stringValue = ""
        updatePasswordPlaceholder()
        reloadHostings()
        refreshDirSuggestions()
        protoChanged()
        if !up.host.isEmpty, ftpBox.isHidden { setFTPExpanded(true, animate: false) }
    }

    /// Den uppladdningskonfiguration som just nu står i fälten, eller nil om server saknas.
    private func formUpload() -> UploadConfig? {
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return nil }
        return UploadConfig(
            proto: (protoPopup.selectedItem?.representedObject as? String) ?? "sftp",
            host: host,
            port: portField.stringValue.trimmingCharacters(in: .whitespaces),
            user: ftpUserField.stringValue.trimmingCharacters(in: .whitespaces),
            dir: dirField.stringValue.trimmingCharacters(in: .whitespaces))
    }

    private func updatePasswordPlaceholder() {
        let has = formUpload().flatMap { store.ftpPassword(for: $0, site: current) } != nil
        ftpPassField.placeholderString = has ? "Sparat" : "Lösenord till FTP/SFTP"
    }

    private func reloadHostings() {
        hostingPopup.removeAllItems()
        hostingPopup.menu?.addItem(NSMenuItem(title: "Nytt webbhotell…", action: nil, keyEquivalent: ""))
        let list = store.hostings
        for (i, h) in list.enumerated() {
            let port = h.port.isEmpty ? "" : ":" + h.port
            let item = NSMenuItem(title: "\(h.user)@\(h.host)\(port)", action: nil, keyEquivalent: "")
            item.tag = i + 1
            hostingPopup.menu?.addItem(item)
        }
        let cur = formUpload()
        let idx = cur.flatMap { c in list.firstIndex { SiteStore.hostingKey($0) == SiteStore.hostingKey(c) } }
        hostingPopup.selectItem(at: idx.map { $0 + 1 } ?? 0)
    }

    @objc private func hostingChanged() {
        let tag = hostingPopup.selectedItem?.tag ?? 0
        let list = store.hostings
        guard tag >= 1, tag <= list.count else { return }
        let h = list[tag - 1]
        if let i = protoPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == h.proto }) { protoPopup.selectItem(at: i) }
        hostField.stringValue = h.host
        portField.stringValue = h.port
        ftpUserField.stringValue = h.user
        ftpPassField.stringValue = ""
        protoChanged()
        refreshDirSuggestions()
        updatePasswordPlaceholder()
    }

    /// Förslag på mapp i listan. Templ-konton (user_1234) har sajten i app_1234.
    private func refreshDirSuggestions(extra: [String] = []) {
        var items = extra
        let user = ftpUserField.stringValue.trimmingCharacters(in: .whitespaces)
        if user.hasPrefix("user_"), user.dropFirst(5).allSatisfy(\.isNumber), user.count > 5 {
            items.append("app_\(user.dropFirst(5))/wp-content/mu-plugins")
        }
        items.append("wp-content/mu-plugins")
        var seen = Set<String>()
        items = items.filter { seen.insert($0).inserted }
        dirField.removeAllItems()
        dirField.addItems(withObjectValues: items)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        refreshDirSuggestions()
        updatePasswordPlaceholder()
    }

    @objc private func findFolders() {
        guard let cfg = formUpload(), !cfg.user.isEmpty else {
            Opener.alert("Fyll i server och användare", "Lösenordet fyller du i bredvid.")
            return
        }
        guard cfg.proto == "sftp" else {
            Opener.alert("Bara för SFTP", "Att hitta mappen automatiskt fungerar med SFTP. Välj SFTP, eller skriv mappen själv.")
            return
        }
        let typed = ftpPassField.stringValue
        guard let password = typed.isEmpty ? store.ftpPassword(for: cfg, site: current) : typed, !password.isEmpty else {
            Opener.alert("Fyll i lösenordet", "Det är lösenordet till SFTP-kontot hos webbhotellet.")
            return
        }
        findButton?.isEnabled = false
        findButton?.title = "Letar…"
        PluginInstaller.findFolders(cfg, password: password) { [weak self] result in
            guard let self else { return }
            self.findButton?.isEnabled = true
            self.findButton?.title = "Hitta mappen"
            switch result {
            case .success(let dirs):
                if let first = dirs.first {
                    self.refreshDirSuggestions(extra: dirs)
                    self.dirField.stringValue = first
                    Opener.alert("Hittade mappen", dirs.count == 1 ? first : "Valde \(first). Fler förslag finns i listan vid Mapp.")
                } else {
                    Opener.alert("Hittade ingen wp-content-mapp", "Skriv mappen själv, som i ditt FTP-program.")
                }
            case .failure(let error):
                let msg = error.localizedDescription
                if msg.contains("inte verifierad") {
                    self.askTrust(cfg) { self.findFolders() }
                } else {
                    Opener.alert("Kunde inte leta", msg)
                }
            }
        }
    }

    /// Frågar om användaren litar på en okänd server och sparar i så fall dess nyckel.
    private func askTrust(_ cfg: UploadConfig, then retry: @escaping () -> Void) {
        let a = NSAlert()
        a.messageText = "Du har inte anslutit till den här servern förut"
        a.informativeText = "Vill du lita på \(cfg.host) och spara serverns nyckel? Gör det bara om du skrev in rätt serveradress."
        a.addButton(withTitle: "Lita på servern och försök igen")
        a.addButton(withTitle: "Avbryt")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            if PluginInstaller.trustHost(cfg) { retry() }
            else { Opener.alert("Kunde inte hämta serverns nyckel", "Kontrollera adress och port.") }
        }
    }

    // MARK: Åtgärder

    @objc private func protoChanged() {
        let id = protoPopup.selectedItem?.representedObject as? String
        portField.placeholderString = id == "sftp" ? "22" : "21"
    }

    @objc private func siteChanged() {
        let id = sitePopup.selectedItem?.representedObject as? UUID
        current = id.flatMap { id in store.sites.first { $0.id == id } }
        fillFields()
    }

    @objc private func saveSite() {
        let isNew = current == nil && store.site(withURL: urlField.stringValue.trimmingCharacters(in: .whitespaces)) == nil
        guard doSave(), let site = current else { return }
        Opener.alert(isNew ? "\(site.name) är tillagd" : "\(site.name) är sparad",
                     "Sajten finns i menyn. Pricken blir grön om pluginet är installerat och nyckeln stämmer.")
    }

    /// Sparar sajten och, om en server är ifylld, uppladdningsuppgifterna. Returnerar false om något saknas.
    private func doSave(secretOverride: String? = nil) -> Bool {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let user = userField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !url.isEmpty, !user.isEmpty else {
            Opener.alert("Fyll först i sajtens uppgifter", "Skriv Namn, Adress och Användare högst upp. Nyckeln kan du klistra in senare. Klicka sedan på knappen igen.")
            return false
        }
        // Ny sajt med en adress som redan finns uppdaterar den i stället för att skapa en dubblett.
        let existing = current ?? store.site(withURL: url)
        let upload = formUpload()
        let ga = gaField.stringValue.trimmingCharacters(in: .whitespaces)
        let sc = scField.stringValue.trimmingCharacters(in: .whitespaces)
        let site = Site(id: existing?.id ?? UUID(), name: name, url: url, user: user, upload: upload,
                        analyticsPropertyID: ga.isEmpty ? nil : ga, searchConsoleProperty: sc.isEmpty ? nil : sc,
                        claudeLinked: existing?.claudeLinked)
        let secret = secretOverride ?? secretField.stringValue
        store.upsert(site, secret: secret.isEmpty ? nil : secret)
        if let upload, !ftpPassField.stringValue.isEmpty { store.setFTPPassword(ftpPassField.stringValue, for: upload) }
        current = site
        reload()
        return true
    }

    // MARK: Installera pluginet

    @objc private func installPlugin() {
        let typed = ftpPassField.stringValue
        guard let cfg = formUpload(), !cfg.user.isEmpty else {
            Opener.alert("Fyll i server och användare", "Lösenordet fyller du i bredvid.")
            return
        }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let user = userField.stringValue.trimmingCharacters(in: .whitespaces)
        // Sajten sparas bara om namn, adress och användare är ifyllda. Uppladdningen går bra utan.
        let hasSite = !name.isEmpty && !url.isEmpty && url != "https://" && !user.isEmpty
        let existing = hasSite ? (current ?? store.site(withURL: url)) : nil
        let pasted = secretField.stringValue.trimmingCharacters(in: .whitespaces)
        let hasKey = !pasted.isEmpty || (existing.map { store.hasSecret(for: $0) } ?? false)
        // Ny sajt utan nyckel: appen skapar en och lägger den på sajten som en konstant.
        let newKey: String? = (hasSite && !hasKey) ? PluginUpload.generateSecret() : nil
        guard let password = typed.isEmpty ? store.ftpPassword(for: cfg, site: existing) : typed, !password.isEmpty else {
            Opener.alert("Fyll i lösenordet", "Det är lösenordet till FTP- eller SFTP-kontot hos webbhotellet.")
            return
        }
        let label = hasSite ? name : cfg.host
        runInstall(label, cfg, password, keySecret: newKey, mayTrustHost: true) { [weak self] in
            guard let self else { return }
            guard hasSite, self.doSave(secretOverride: newKey) else {
                Opener.alert("Pluginet är uppladdat till \(label)",
                             "Gå till sajtens WordPress-admin, öppna Verktyg → Kallet WP Login, kopiera konfigurationen och klistra in den här med knappen Klistra in från urklipp.")
                return
            }
            let how = newKey != nil ? "Pluginet och en ny nyckel är uppladdade." : "Pluginet är uppladdat."
            Opener.alert("\(label) är tillagd", "\(how) Pricken i menyn blir grön inom en halv minut. Är den orange finns en äldre kopia av pluginet kvar på sajten.")
        }
    }

    private func runInstall(_ siteName: String, _ cfg: UploadConfig, _ password: String, keySecret: String?,
                            mayTrustHost: Bool, onSuccess: @escaping () -> Void) {
        installButton?.isEnabled = false
        installButton?.title = "Laddar upp…"
        PluginInstaller.install(cfg, password: password, keySecret: keySecret) { [weak self] outcome in
            guard let self else { return }
            self.installButton?.isEnabled = true
            self.installButton?.title = "Spara sajten och installera pluginet"
            switch outcome {
            case .success:
                onSuccess()
            case .unknownHostKey:
                guard mayTrustHost else {
                    Opener.alert("Servern kunde inte verifieras", "Serverns nyckel stämmer inte med den som sparats tidigare. Kontrollera adressen.")
                    return
                }
                self.askTrust(cfg) {
                    self.runInstall(siteName, cfg, password, keySecret: keySecret, mayTrustHost: false, onSuccess: onSuccess)
                }
            case .failure(let why):
                Opener.alert("Uppladdningen misslyckades", why)
            }
        }
    }

    @objc private func deleteSite() {
        guard let cur = current else { return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Ta bort \(cur.name)?"
        a.informativeText = "Sajten och dess sparade nyckel tas bort från den här Macen. Själva sajten och pluginet på den påverkas inte."
        a.addButton(withTitle: "Ta bort")
        a.addButton(withTitle: "Avbryt")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        store.remove(cur)
        current = nil
        reload()
    }

    @objc private func pasteConfig() {
        guard let text = NSPasteboard.general.string(forType: .string),
              let c = PastedConfig.parse(text) else {
            Opener.alert("Ingen giltig konfiguration i urklipp",
                         "Kopiera rutan under Verktyg → Kallet WP Login på sajten.")
            return
        }
        // Samma adress finns redan: uppdatera i stället för att skapa dubblett.
        let existed = store.site(withURL: c.url) != nil
        var site = store.site(withURL: c.url) ?? Site(name: c.name, url: c.url, user: c.user)
        site.user = c.user
        store.upsert(site, secret: c.secret)
        current = site
        reload()
        Opener.alert(existed ? "\(site.name) är uppdaterad" : "\(site.name) är tillagd",
                     "Sajten finns nu i menyn. Pricken blir grön om pluginet är installerat och nyckeln stämmer.")
    }

    /// Alla sajter med nycklar som JSON i urklipp. Via Handoff kan du klistra in dem direkt på iPhone.
    @objc private func exportAll() {
        var configs: [PastedConfig] = []
        var missing: [String] = []
        for site in store.sites {
            if let secret = store.secret(for: site) {
                configs.append(PastedConfig(name: site.name, url: site.url, user: site.user, secret: secret))
            } else {
                missing.append(site.name)
            }
        }
        guard !configs.isEmpty, let data = try? JSONEncoder().encode(configs),
              let json = String(data: data, encoding: .utf8) else {
            Opener.alert("Inget att kopiera", "Inga sajter med sparad nyckel hittades.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
        let note = missing.isEmpty ? "" : "\n\nUtan nyckel och därför utelämnade: \(missing.joined(separator: ", "))."
        Opener.alert("\(configs.count) sajter kopierade",
                     "Klistra in dem i Kallet Login på iPhone. Urklippet innehåller nycklarna, så klistra inte in dem någon annanstans." + note)
    }

    @objc private func submenuChanged() {
        UserDefaults.standard.set(submenuCheck.state == .on, forKey: Opener.submenuKey)
    }

    @objc private func browserChanged() {
        let id = browserPopup.selectedItem?.representedObject as? String ?? ""
        UserDefaults.standard.set(id, forKey: Opener.browserKey)
    }
}

private extension NSBox {
    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }
}
