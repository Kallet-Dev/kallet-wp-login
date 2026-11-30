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
    private var current: Site? // nil = ny sajt

    init(store: SiteStore) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 330),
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

        let divider = NSBox.separator()
        let stack = NSStackView(views: [topRow, grid, saveRow, divider, browserRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false

        for v in [grid, saveRow, divider] {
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
        nameField.stringValue = current?.name ?? ""
        urlField.stringValue = current?.url ?? "https://"
        userField.stringValue = current?.user ?? ""
        secretField.stringValue = ""
        let hasSecret = current.map { store.secret(for: $0) != nil } ?? false
        secretField.placeholderString = hasSecret ? "Sparad i nyckelringen" : "Klistra in nyckeln"
    }

    // MARK: Åtgärder

    @objc private func siteChanged() {
        let id = sitePopup.selectedItem?.representedObject as? UUID
        current = id.flatMap { id in store.sites.first { $0.id == id } }
        fillFields()
    }

    @objc private func saveSite() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let user = userField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !url.isEmpty, !user.isEmpty else {
            Opener.alert("Fyll i namn, adress och användare", "")
            return
        }
        // Ny sajt med en adress som redan finns uppdaterar den i stället för att skapa en dubblett.
        let existing = current ?? store.site(withURL: url)
        let site = Site(id: existing?.id ?? UUID(), name: name, url: url, user: user)
        let secret = secretField.stringValue
        store.upsert(site, secret: secret.isEmpty ? nil : secret)
        current = site
        reload()
    }

    @objc private func deleteSite() {
        guard let cur = current else { return }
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
        var site = store.site(withURL: c.url) ?? Site(name: c.name, url: c.url, user: c.user)
        site.user = c.user
        store.upsert(site, secret: c.secret)
        current = site
        reload()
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
