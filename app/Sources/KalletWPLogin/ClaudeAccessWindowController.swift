import AppKit
import KalletLoginCore

/// Fönstret "Claude-åtkomst": slå på och av Claudes åtkomst per sajt.
final class ClaudeAccessWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private struct Row {
        var site: Site
        var selected = false
        var state: ClaudeAccess.State?
        var linked = false
        var note = "Kontrollerar…"
    }

    private let store: SiteStore
    private let checker: SiteChecker
    private let window: NSWindow
    private let table = NSTableView()
    private let durationPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let rolePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let onButton = NSButton(title: "Slå på", target: nil, action: nil)
    private let offButton = NSButton(title: "Slå av", target: nil, action: nil)
    private let setupButton = NSButton(title: "Ställ in åtkomst…", target: nil, action: nil)
    private let logButton = NSButton(title: "Visa vad Claude gjort", target: nil, action: nil)
    private let removeButton = NSButton(title: "Ta bort åtkomst", target: nil, action: nil)
    private let linkButton = NSButton(title: "Markera som inlagd hos Claude", target: nil, action: nil)
    private let unlinkButton = NSButton(title: "Ta bort markering", target: nil, action: nil)
    private let allButton = NSButton(title: "Markera alla", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var rows: [Row] = []
    private var busy = false
    private var credentials: CredentialsWindowController?

    private static let durations: [(title: String, minutes: Int)] = [
        ("1 timme", 60), ("4 timmar", 240), ("8 timmar", 480), ("Tills vidare", 0),
    ]

    init(store: SiteStore, checker: SiteChecker) {
        self.store = store
        self.checker = checker
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Claude-åtkomst"
        window.isReleasedWhenClosed = false
        buildUI()
    }

    func show() {
        guard !busy else { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); return }
        rows = store.sites.map { Row(site: $0, linked: $0.claudeLinked ?? false) }
        table.reloadData()
        refresh()
        updateButtons()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Gränssnitt

    private func buildUI() {
        let hint = NSTextField(wrappingLabelWithString: "Här styr du vilka sajter Claude får arbeta med. Åtkomsten är en egen användare (claude-assistant) med ett programlösenord. Den är avstängd tills du slår på den, och slutar fungera av sig själv när tiden går ut. Slå av tar bort åtkomsten direkt, utan att något lösenord behöver bytas. Första gången sätter du upp åtkomsten med \"Ställ in åtkomst…\".")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        for (id, title, width) in [("use", "", 30.0), ("site", "Sajt", 230.0), ("link", "Hos Claude", 130.0), ("state", "Claude-åtkomst", 290.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = CGFloat(width)
            table.addTableColumn(col)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 24
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        for d in Self.durations { durationPopup.addItem(withTitle: d.title) }
        durationPopup.selectItem(at: 1)
        rolePopup.addItems(withTitles: ["Administratör (kan göra allt via WordPress)", "Redaktör (innehåll)"])

        allButton.target = self
        allButton.action = #selector(toggleAll)
        onButton.target = self
        onButton.action = #selector(turnOn)
        offButton.target = self
        offButton.action = #selector(turnOff)
        setupButton.target = self
        setupButton.action = #selector(setUp)
        logButton.target = self
        logButton.action = #selector(showLog)
        removeButton.target = self
        removeButton.action = #selector(removeAccess)
        linkButton.target = self
        linkButton.action = #selector(markLinked)
        linkButton.toolTip = "Markeras annars av sig själv när lösenordet har använts. Använd bara om du vill sätta den för hand."
        unlinkButton.target = self
        unlinkButton.action = #selector(markUnlinked)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let row1 = NSStackView(views: [allButton, NSView(), NSTextField(labelWithString: "Slå på i"), durationPopup, onButton, offButton])
        row1.orientation = .horizontal
        row1.spacing = 8
        let row2 = NSStackView(views: [setupButton, rolePopup, NSView(), logButton, removeButton])
        row2.orientation = .horizontal
        row2.spacing = 8
        let row3 = NSStackView(views: [linkButton, unlinkButton, NSView()])
        row3.orientation = .horizontal
        row3.spacing = 8

        guard let content = window.contentView else { return }
        let stack = NSStackView(views: [hint, scroll, row1, row2, row3, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        for v in [hint, scroll, row1, row2, row3, statusLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.leadingAnchor.constraint(equalTo: stack.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
    }

    // MARK: Tillstånd

    /// Frågar varje sajt om tillståndet. Tabellen fylls i allt eftersom svaren kommer.
    private func refresh() {
        for i in rows.indices {
            let site = rows[i].site
            checker.check(site) { [weak self] status in
                guard let self, i < self.rows.count, self.rows[i].site.id == site.id else { return }
                switch status {
                case .ok:
                    self.rows[i].state = self.checker.claude[site.id]
                    self.rows[i].note = ""
                    self.rows[i].linked = self.store.sites.first(where: { $0.id == site.id })?.claudeLinked ?? false
                case .failed(let why): self.rows[i].state = nil; self.rows[i].note = why
                case .legacy: self.rows[i].state = nil; self.rows[i].note = "Pluginet behöver uppdateras först."
                case .unknown: break
                }
                self.table.reloadData()
                self.updateButtons()
            }
        }
    }

    private func selectedIndices() -> [Int] { rows.indices.filter { rows[$0].selected } }

    private func updateButtons() {
        let sel = selectedIndices()
        let any = !sel.isEmpty && !busy
        onButton.isEnabled = any
        offButton.isEnabled = any
        setupButton.isEnabled = any
        removeButton.isEnabled = any
        linkButton.isEnabled = any
        unlinkButton.isEnabled = any
        logButton.isEnabled = !sel.isEmpty && !busy
        allButton.isEnabled = !busy
        allButton.title = rows.allSatisfy({ $0.selected }) && !rows.isEmpty ? "Avmarkera alla" : "Markera alla"
    }

    @objc private func toggleAll() {
        let all = !(rows.allSatisfy { $0.selected })
        for i in rows.indices { rows[i].selected = all }
        table.reloadData()
        updateButtons()
    }

    @objc private func toggle(_ sender: NSButton) {
        let i = sender.tag
        guard i >= 0, i < rows.count, !busy else { return }
        rows[i].selected = sender.state == .on
        updateButtons()
    }

    // MARK: Åtgärder

    private var chosenMinutes: Int { Self.durations[max(0, durationPopup.indexOfSelectedItem)].minutes }
    private var chosenRole: String { rolePopup.indexOfSelectedItem == 1 ? "editor" : "administrator" }

    @objc private func markLinked() { setLinked(true) }
    @objc private func markUnlinked() { setLinked(false) }

    private func setLinked(_ value: Bool) {
        let idx = selectedIndices()
        guard !idx.isEmpty else { return }
        store.setClaudeLinked(idx.map { rows[$0].site.id }, value)
        for i in idx { rows[i].linked = value }
        table.reloadData()
    }

    @objc private func turnOn() { run("on", minutes: chosenMinutes) }
    @objc private func turnOff() { run("off") }

    @objc private func setUp() {
        let n = selectedIndices().count
        let a = NSAlert()
        a.messageText = "Ställ in Claude-åtkomst på \(n) sajt\(n == 1 ? "" : "er")?"
        a.informativeText = "Appen skapar användaren claude-assistant med rollen \(chosenRole == "editor" ? "Redaktör" : "Administratör") och ett programlösenord på varje sajt. Åtkomsten är avstängd tills du slår på den. Kör du det igen på en sajt som redan är inställd byts lösenordet ut. Lösenorden visas bara en gång, i nästa ruta."
        a.addButton(withTitle: "Ställ in")
        a.addButton(withTitle: "Avbryt")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        run("setup", role: chosenRole)
    }

    @objc private func removeAccess() {
        let n = selectedIndices().count
        let a = NSAlert()
        a.messageText = "Ta bort Claude-åtkomsten på \(n) sajt\(n == 1 ? "" : "er")?"
        a.informativeText = "Användaren claude-assistant och dess programlösenord raderas. Innehåll den har skapat flyttas till din användare. Du kan ställa in åtkomsten igen senare, men då behöver lösenordet läggas in hos Claude på nytt."
        a.addButton(withTitle: "Ta bort")
        a.addButton(withTitle: "Avbryt")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        run("remove")
    }

    private func run(_ action: String, minutes: Int = 0, role: String = "administrator") {
        let idx = selectedIndices()
        guard !idx.isEmpty, !busy else { return }
        busy = true
        updateButtons()
        statusLabel.stringValue = "Arbetar…"
        var pending = idx.count
        var failures = 0
        var created: [CredentialsWindowController.Item] = []

        func finish() {
            busy = false
            updateButtons()
            table.reloadData()
            statusLabel.stringValue = failures == 0 ? "Klart." : "Klart, men \(failures) sajt\(failures == 1 ? "" : "er") misslyckades."
            if action == "setup", !created.isEmpty {
                let c = CredentialsWindowController(items: created)
                credentials = c
                c.show()
            }
        }

        for i in idx {
            let site = rows[i].site
            guard let secret = SecretStore.stored(site.id.uuidString) else {
                rows[i].note = "✗ Nyckel saknas."
                failures += 1
                pending -= 1
                continue
            }
            rows[i].note = "Arbetar…"
            ClaudeAccessClient.perform(action, site: site, secret: secret, minutes: minutes, role: role) { [weak self] result in
                guard let self, i < self.rows.count else { return }
                switch result {
                case .success(let obj):
                    self.rows[i].note = ""
                    let until = (obj["until"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                    switch action {
                    case "setup":
                        // Ett nytt lösenord gör det gamla hos Claude ogiltigt.
                        MacAccess.optIn(site.id)
                        self.store.setClaudeLinked([site.id], false)
                        self.rows[i].linked = false
                        let r = obj["role"] as? String ?? role
                        self.rows[i].state = ClaudeAccess.State(exists: true, enabled: false, until: nil, role: r)
                        if let pw = obj["appPassword"] as? String {
                            created.append(.init(siteName: site.name,
                                                 host: URLComponents(string: site.url.contains("://") ? site.url : "https://" + site.url)?.host ?? site.url,
                                                 username: obj["username"] as? String ?? "claude-assistant", password: pw))
                        }
                    case "on":
                        self.rows[i].state = ClaudeAccess.State(exists: true, enabled: true, until: until, role: self.rows[i].state?.role ?? "")
                        self.checker.setClaude(site.id, self.rows[i].state)
                    case "off":
                        self.rows[i].state = ClaudeAccess.State(exists: true, enabled: false, until: nil, role: self.rows[i].state?.role ?? "")
                        self.checker.setClaude(site.id, self.rows[i].state)
                    case "remove":
                        MacAccess.optOut(site.id)
                        self.store.setClaudeLinked([site.id], false)
                        self.rows[i].linked = false
                        self.rows[i].state = ClaudeAccess.State(exists: false, enabled: false)
                    default: break
                    }
                case .failure(let e):
                    self.rows[i].note = "✗ " + e.message
                    failures += 1
                }
                self.table.reloadData()
                pending -= 1
                if pending == 0 { finish() }
            }
        }
        table.reloadData()
        if pending == 0 { finish() }
    }

    @objc private func showLog() {
        guard let i = selectedIndices().first, !busy else { return }
        let site = rows[i].site
        guard let secret = SecretStore.stored(site.id.uuidString) else {
            Opener.alert("Nyckel saknas", "Klistra in nyckeln för \(site.name) under Hantera sajter.")
            return
        }
        statusLabel.stringValue = "Hämtar loggen för \(site.name)…"
        ClaudeAccessClient.perform("log", site: site, secret: secret) { [weak self] result in
            self?.statusLabel.stringValue = ""
            switch result {
            case .failure(let e): Opener.alert("Kunde inte hämta loggen", e.message)
            case .success(let obj):
                let entries = (obj["log"] as? [[String: Any]]) ?? []
                if entries.isEmpty { Opener.alert("Inget i loggen för \(site.name)", "Claude har inte gjort något via WordPress ännu."); return }
                let f = DateFormatter()
                f.dateFormat = "d MMM HH:mm:ss"
                let lines = entries.suffix(20).map { e -> String in
                    let t = (e["t"] as? NSNumber).map { f.string(from: Date(timeIntervalSince1970: $0.doubleValue)) } ?? "?"
                    return "\(t)  \(e["m"] as? String ?? "?")  \(e["r"] as? String ?? "")"
                }
                Opener.alert("Senaste anropen på \(site.name)", lines.joined(separator: "\n"))
            }
        }
    }

    // MARK: Tabellen

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let r = rows[row]
        switch id {
        case "use":
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            box.tag = row
            box.state = r.selected ? .on : .off
            box.isEnabled = !busy
            return box
        case "site":
            let t = label(r.site.name)
            if r.linked { t.textColor = .systemBlue }
            return t
        case "link":
            let t = label(r.linked ? "✓ Inlagd" : "–")
            t.textColor = r.linked ? .systemBlue : .secondaryLabelColor
            return t
        default:
            let text = r.note.isEmpty ? ClaudeAccess.describe(r.state) : r.note
            let t = label(text)
            if r.note.hasPrefix("✗") { t.textColor = .systemRed }
            else if r.note.isEmpty, let s = r.state, s.exists, s.enabled, (s.until ?? .distantPast) > Date() { t.textColor = .systemGreen }
            else { t.textColor = .secondaryLabelColor }
            return t
        }
    }

    private func label(_ text: String) -> NSTextField {
        let t = NSTextField(labelWithString: text)
        t.lineBreakMode = .byTruncatingTail
        return t
    }
}

/// Visar nyskapade programlösenord en gång, med knappar för att kopiera dem. De sparas inte.
final class CredentialsWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    struct Item {
        let siteName: String
        let host: String
        let username: String
        let password: String
    }

    private var items: [Item]
    private let window: NSWindow
    private let table = NSTableView()
    private let nextButton = NSButton(title: "Kopiera nästa", target: nil, action: nil)
    private let nextLabel = NSTextField(labelWithString: "")
    private var step = 0  // 0,2,4 … = användare, 1,3,5 … = lösenord

    init(items: [Item]) {
        self.items = items
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Claude-åtkomst: lösenord"
        window.isReleasedWhenClosed = false
        window.delegate = self

        let hint = NSTextField(wrappingLabelWithString: "Säg till Claude: \"Lägg in åtkomst för \(items.first?.host ?? "sajten")\". Claude öppnar då en säker ruta där du klistrar in användare och lösenord, en sajt i taget. Klicka på Kopiera nästa för att kopiera användare och lösenord, ett i taget. Lösenorden visas bara nu och försvinner när du stänger fönstret. Åtkomsten är avstängd tills du slår på den.")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        for (id, title, width) in [("host", "Sajt", 230.0), ("user", "Användare", 140.0), ("copy", "Kopiera", 220.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = CGFloat(width)
            table.addTableColumn(col)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 28
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        nextButton.target = self
        nextButton.action = #selector(copyNext)
        nextButton.bezelStyle = .rounded
        nextButton.keyEquivalent = "\r"
        nextLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        nextLabel.textColor = .secondaryLabelColor
        nextLabel.stringValue = "Klicka för att kopiera användare, sedan lösenord, sajt för sajt."
        let nextRow = NSStackView(views: [nextButton, nextLabel])
        nextRow.orientation = .horizontal
        nextRow.spacing = 12

        guard let content = window.contentView else { return }
        let stack = NSStackView(views: [hint, scroll, nextRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        for v in [hint, scroll] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.leadingAnchor.constraint(equalTo: stack.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
    }

    /// Kopierar användare, sedan lösenord, för en sajt i taget. Ett enda klick per inklistring.
    @objc private func copyNext() {
        let site = step / 2
        guard site < items.count else {
            nextLabel.stringValue = "Alla sajter är kopierade. Stäng fönstret när du är klar."
            nextButton.isEnabled = false
            return
        }
        let isUser = step % 2 == 0
        copy(site, user: isUser)
        let it = items[site]
        nextLabel.stringValue = isUser
            ? "\(it.host): användare kopierad. Klistra in den, klicka sedan igen för lösenordet."
            : "\(it.host): lösenord kopierat. Klistra in det. Klicka för nästa sajt."
        step += 1
        if step / 2 >= items.count && step % 2 == 0 { nextButton.title = "Klart" }
        table.selectRowIndexes(IndexSet(integer: site), byExtendingSelection: false)
    }

    func show() {
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        items.removeAll()
        table.reloadData()
    }

    @objc private func copyUser(_ sender: NSButton) { copy(sender.tag, user: true) }
    @objc private func copyPassword(_ sender: NSButton) { copy(sender.tag, user: false) }

    private func copy(_ i: Int, user: Bool) {
        guard i >= 0, i < items.count else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(user ? items[i].username : items[i].password, forType: .string)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let it = items[row]
        switch id {
        case "host": return NSTextField(labelWithString: "\(it.siteName)  (\(it.host))")
        case "user": return NSTextField(labelWithString: it.username)
        default:
            let u = NSButton(title: "Användare", target: self, action: #selector(copyUser(_:)))
            let p = NSButton(title: "Lösenord", target: self, action: #selector(copyPassword(_:)))
            u.tag = row
            p.tag = row
            let stack = NSStackView(views: [u, p])
            stack.orientation = .horizontal
            stack.spacing = 8
            return stack
        }
    }
}
