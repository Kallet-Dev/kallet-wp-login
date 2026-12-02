import AppKit
import KalletLoginCore

/// Fönstret "Hantera sajter", byggt med AppKit så att det inte kräver SwiftUI-makron.
final class SettingsWindowController: NSObject {
    private let store: SiteStore
    private let window: NSWindow
    private let sitePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let nameField = NSTextField()
    private let urlField = NSTextField()
    private let userField = NSTextField()
    private let secretField = NSSecureTextField()
    private let browserPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let protoPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let ftpUserField = NSTextField()
    private let ftpPassField = NSSecureTextField()
    private let dirField = NSTextField()
    private var installButton: NSButton?
    private var deleteBtn: NSButton?
    private var current: Site? // nil = ny sajt

    init(store: SiteStore) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 640),
                          styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Kallet WP Login – sajter"
        window.isReleasedWhenClosed = false
        buildUI()
        reload()
        window.center()
    }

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
        let grid = NSGridView(views: [
            [label("Namn"), nameField],
            [label("Adress"), urlField],
            [label("Användare"), userField],
            [label("Nyckel"), secretField],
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

        // Uppladdning av pluginet via FTP/SFTP (valfritt).
        for (title, id) in [("SFTP (säkrast)", "sftp"), ("FTPS (FTP med kryptering)", "ftps"), ("FTP (okrypterat)", "ftp")] {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = id
            protoPopup.menu?.addItem(item)
        }
        portField.placeholderString = "22"
        protoPopup.target = self
        protoPopup.action = #selector(protoChanged)
        dirField.placeholderString = "/app_1234/wp-content/mu-plugins"
        let ftpHeading = NSTextField(labelWithString: "Ladda upp pluginet från appen (valfritt)")
        ftpHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let ftpHint = NSTextField(wrappingLabelWithString: "Fyll i uppgifterna från webbhotellet. Mappen skriver du som i ditt FTP-program, till exempel /app_1234/wp-content/mu-plugins. Uppgifterna sparas bara på den här Macen.")
        ftpHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        ftpHint.textColor = .secondaryLabelColor
        let ftpGrid = NSGridView(views: [
            [label("Protokoll"), protoPopup],
            [label("Server"), hostField],
            [label("Port"), portField],
            [label("Användare"), ftpUserField],
            [label("Lösenord"), ftpPassField],
            [label("Mapp"), dirField],
        ])
        ftpGrid.column(at: 0).xPlacement = .trailing
        ftpGrid.column(at: 1).xPlacement = .fill
        ftpGrid.rowSpacing = 8
        ftpGrid.columnSpacing = 10
        let install = NSButton(title: "Spara och installera pluginet", target: self, action: #selector(installPlugin))
        installButton = install
        let installRow = NSStackView(views: [NSView(), install])
        installRow.orientation = .horizontal

        let divider = NSBox.separator()
        let divider2 = NSBox.separator()
        let stack = NSStackView(views: [topRow, grid, saveRow, divider, ftpHeading, ftpHint, ftpGrid, installRow, divider2, browserRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false

        for v in [grid, saveRow, divider, ftpHint, ftpGrid, installRow, divider2] {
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
    }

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
        let hasFTP = current.flatMap { store.ftpPassword(for: $0) } != nil
        ftpPassField.placeholderString = hasFTP ? "Sparat" : "Lösenord till FTP/SFTP"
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
    private func doSave() -> Bool {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let user = userField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !url.isEmpty, !user.isEmpty else {
            Opener.alert("Fyll först i sajtens uppgifter", "Skriv Namn, Adress och Användare högst upp. Nyckeln kan du klistra in senare. Klicka sedan på knappen igen.")
            return false
        }
        // Ny sajt med en adress som redan finns uppdaterar den i stället för att skapa en dubblett.
        let existing = current ?? store.site(withURL: url)
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        let upload: UploadConfig? = host.isEmpty ? nil : UploadConfig(
            proto: (protoPopup.selectedItem?.representedObject as? String) ?? "sftp",
            host: host,
            port: portField.stringValue.trimmingCharacters(in: .whitespaces),
            user: ftpUserField.stringValue.trimmingCharacters(in: .whitespaces),
            dir: dirField.stringValue.trimmingCharacters(in: .whitespaces))
        let site = Site(id: existing?.id ?? UUID(), name: name, url: url, user: user, upload: upload)
        let secret = secretField.stringValue
        store.upsert(site, secret: secret.isEmpty ? nil : secret)
        if !ftpPassField.stringValue.isEmpty { store.setFTPPassword(ftpPassField.stringValue, for: site) }
        current = site
        reload()
        return true
    }

    // MARK: Installera pluginet

    @objc private func installPlugin() {
        let typed = ftpPassField.stringValue
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        let ftpUser = ftpUserField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !ftpUser.isEmpty else {
            Opener.alert("Fyll i server och användare", "Lösenordet fyller du i bredvid.")
            return
        }
        let cfg = UploadConfig(
            proto: (protoPopup.selectedItem?.representedObject as? String) ?? "sftp",
            host: host,
            port: portField.stringValue.trimmingCharacters(in: .whitespaces),
            user: ftpUser,
            dir: dirField.stringValue.trimmingCharacters(in: .whitespaces))
        // Sajten sparas bara om namn, adress och användare är ifyllda. Uppladdningen går bra utan.
        let hasSite = ![nameField, urlField, userField].contains { $0.stringValue.trimmingCharacters(in: .whitespaces).isEmpty }
        var saved: Site? = nil
        if hasSite, doSave() { saved = current }
        let stored = saved.flatMap { store.ftpPassword(for: $0) }
        guard let password = typed.isEmpty ? stored : typed, !password.isEmpty else {
            Opener.alert("Fyll i lösenordet", "Det är lösenordet till FTP- eller SFTP-kontot hos webbhotellet.")
            return
        }
        runInstall(saved?.name ?? host, cfg, password, mayTrustHost: true)
    }

    private func runInstall(_ siteName: String, _ cfg: UploadConfig, _ password: String, mayTrustHost: Bool) {
        installButton?.isEnabled = false
        installButton?.title = "Laddar upp…"
        PluginInstaller.install(cfg, password: password) { [weak self] outcome in
            guard let self else { return }
            self.installButton?.isEnabled = true
            self.installButton?.title = "Spara och installera pluginet"
            switch outcome {
            case .success:
                Opener.alert("Pluginet är uppladdat till \(siteName)",
                             "Gå till sajtens WordPress-admin, öppna Verktyg → Kallet WP Login, kopiera konfigurationen och klistra in den här med knappen Klistra in från urklipp. Vänta en halv minut och titta på pricken i menyn. Den ska bli grön. Är den orange finns en äldre kopia av pluginet kvar på sajten.")
            case .unknownHostKey:
                guard mayTrustHost else {
                    Opener.alert("Servern kunde inte verifieras", "Serverns nyckel stämmer inte med den som sparats tidigare. Kontrollera adressen.")
                    return
                }
                let a = NSAlert()
                a.messageText = "Du har inte anslutit till den här servern förut"
                a.informativeText = "Vill du lita på \(cfg.host) och spara serverns nyckel? Gör det bara om du skrev in rätt serveradress."
                a.addButton(withTitle: "Lita på servern och försök igen")
                a.addButton(withTitle: "Avbryt")
                NSApp.activate(ignoringOtherApps: true)
                if a.runModal() == .alertFirstButtonReturn {
                    if PluginInstaller.trustHost(cfg) { self.runInstall(siteName, cfg, password, mayTrustHost: false) }
                    else { Opener.alert("Kunde inte hämta serverns nyckel", "Kontrollera adress och port.") }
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
