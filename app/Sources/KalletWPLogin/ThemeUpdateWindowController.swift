import AppKit
import UniformTypeIdentifiers
import KalletLoginCore

/// Fönstret "Uppdatera tema": välj en tema-zip och skicka den till valda sajter, en i taget.
final class ThemeUpdateWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private struct Row {
        var site: Site
        var selected = false
        var eligible = false
        var installed: String?
        var note = "Kontrollerar…"
    }

    private struct Choice {
        let url: URL
        let slug: String
        let version: String
        let sha256: String
    }

    private let store: SiteStore
    private let checker: SiteChecker
    private let window: NSWindow
    private let table = NSTableView()
    private let fileLabel = NSTextField(labelWithString: "Ingen fil vald")
    private let statusLabel = NSTextField(labelWithString: "")
    private let runButton = NSButton(title: "Uppdatera markerade", target: nil, action: nil)
    private let chooseButton = NSButton(title: "Välj zip-fil…", target: nil, action: nil)
    private let pluginButton = NSButton(title: "Uppdatera pluginet på sajterna", target: nil, action: nil)
    private var rows: [Row] = []
    private var choice: Choice?
    private var running = false

    init(store: SiteStore, checker: SiteChecker) {
        self.store = store
        self.checker = checker
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Uppdatera tema"
        window.isReleasedWhenClosed = false
        buildUI()
    }

    func show() {
        guard !running else { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); return }
        rows = store.sites.map { Row(site: $0) }
        table.reloadData()
        refreshAll()
        updateButtons()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Gränssnitt

    private func buildUI() {
        chooseButton.target = self
        chooseButton.action = #selector(chooseFile)
        pluginButton.target = self
        pluginButton.action = #selector(updatePlugins)
        pluginButton.toolTip = "Ber varje sajt hämta senaste versionen av Kallet WP Login nu, i stället för att vänta på schemat"
        runButton.target = self
        runButton.action = #selector(run)
        runButton.keyEquivalent = "\r"
        fileLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let hint = NSTextField(wrappingLabelWithString: "Välj zip-filen med temat (\"Installable WordPress files only\" från ThemeForest). Appen skickar den till de sajter du markerar och sparar en backup av det gamla temat tills det nya fungerar. Den stannar vid första felet.")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let top = NSStackView(views: [chooseButton, fileLabel])
        top.orientation = .horizontal
        top.spacing = 10

        for (id, title, width) in [("use", "", 30.0), ("site", "Sajt", 250.0), ("ver", "Installerad", 90.0), ("status", "Status", 300.0)] {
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

        let bottom = NSStackView(views: [pluginButton, statusLabel, NSView(), runButton])
        bottom.orientation = .horizontal
        bottom.spacing = 10

        guard let content = window.contentView else { return }
        let stack = NSStackView(views: [hint, top, scroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        for v in [hint, top, scroll, bottom] as [NSView] {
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

    // MARK: Zip-filen

    @objc private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.message = "Välj temats zip-fil"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        statusLabel.stringValue = "Läser zip-filen…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.inspect(url)
            DispatchQueue.main.async {
                switch result {
                case .success(let c):
                    self.choice = c
                    self.fileLabel.stringValue = "\(c.slug) \(c.version)  (\(url.lastPathComponent))"
                    self.statusLabel.stringValue = ""
                    self.applyChoice()
                case .failure(let message):
                    self.choice = nil
                    self.fileLabel.stringValue = "Ingen fil vald"
                    self.statusLabel.stringValue = ""
                    self.applyChoice()
                    Opener.alert("Kunde inte använda filen", message)
                }
            }
        }
    }

    private enum Inspected { case success(Choice), failure(String) }

    private static func inspect(_ url: URL) -> Inspected {
        guard let list = tool("/usr/bin/unzip", ["-Z1", url.path]),
              let names = String(data: list, encoding: .utf8)?.split(separator: "\n").map(String.init),
              let slug = ThemeZip.slug(fromNames: names) else {
            return .failure("Det här är inte en tema-zip. Välj filen med \"Installable WordPress files only\".")
        }
        guard let cssData = tool("/usr/bin/unzip", ["-p", url.path, "\(slug)/style.css"]),
              let css = String(data: cssData, encoding: .utf8),
              let version = ThemeZip.version(inStyleCSS: css) else {
            return .failure("Hittar ingen style.css med versionsnummer i zip-filen.")
        }
        guard let sha = try? ThemeUpload.sha256Hex(of: url) else { return .failure("Kunde inte läsa filen.") }
        return .success(Choice(url: url, slug: slug, version: version, sha256: sha))
    }

    private static func tool(_ path: String, _ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    // MARK: Sajterna

    /// Frågar varje sajt vilka teman den har. Tabellen fylls i allt eftersom svaren kommer.
    private func refreshAll() {
        for i in rows.indices {
            let site = rows[i].site
            checker.check(site) { [weak self] status in
                guard let self, i < self.rows.count, self.rows[i].site.id == site.id else { return }
                if case .failed(let why) = status { self.rows[i].note = why }
                self.applyRow(i, status: status)
                self.table.reloadData()
                self.updateButtons()
            }
        }
    }

    private func applyChoice() {
        for i in rows.indices { applyRow(i, status: checker.cached(rows[i].site)?.status) }
        table.reloadData()
        updateButtons()
    }

    private func applyRow(_ i: Int, status: SiteStatus?) {
        guard i < rows.count else { return }
        var row = rows[i]
        defer { rows[i] = row }
        row.eligible = false
        row.selected = false
        row.installed = nil
        guard let status else { row.note = "Kontrollerar…"; return }
        switch status {
        case .unknown: row.note = "Kontrollerar…"
        case .failed(let why): row.note = why
        case .legacy: row.note = "Pluginet behöver uppdateras först."
        case .ok:
            guard let themes = checker.themes[row.site.id] else {
                row.note = "Pluginet är för gammalt och uppdaterar sig själv inom ett dygn."
                return
            }
            guard let c = choice else { row.note = "Välj en zip-fil."; return }
            guard let v = themes[c.slug] else { row.note = "Har inte \(c.slug)."; return }
            row.installed = v
            row.eligible = true
            if v == c.version { row.note = "Redan senaste versionen." }
            else { row.note = "Uppdateras till \(c.version)."; row.selected = true }
        }
    }

    // MARK: Uppdatera pluginet

    /// Ber alla sajter hämta senaste pluginet. Sajterna svarar samtidigt, och sedan kontrolleras de igen.
    @objc private func updatePlugins() {
        guard !running, !rows.isEmpty else { return }
        running = true
        updateButtons()
        statusLabel.stringValue = "Ber sajterna uppdatera pluginet…"
        var pending = rows.count
        for i in rows.indices {
            let site = rows[i].site
            guard let secret = SecretStore.stored(site.id.uuidString) else {
                rows[i].note = "Nyckel saknas."
                pending -= 1
                continue
            }
            rows[i].note = "Uppdaterar pluginet…"
            PluginSelfUpdate.run(site: site, secret: secret) { [weak self] outcome in
                guard let self, i < self.rows.count else { return }
                switch outcome {
                case .updated(let text): self.rows[i].note = "✓ " + text
                case .current: self.rows[i].note = "✓ Pluginet är redan senaste versionen."
                case .failure(let why): self.rows[i].note = "✗ " + why
                }
                self.table.reloadData()
                pending -= 1
                if pending == 0 { self.finishPluginUpdate() }
            }
        }
        table.reloadData()
        if pending == 0 { finishPluginUpdate() }
    }

    private func finishPluginUpdate() {
        running = false
        statusLabel.stringValue = "Klart. Kontrollerar sajterna igen…"
        updateButtons()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, !self.running else { return }
            self.statusLabel.stringValue = ""
            self.refreshAll()
        }
    }

    // MARK: Uppdatera

    private func updateButtons() {
        let n = rows.filter { $0.selected && $0.eligible }.count
        runButton.title = n == 0 ? "Uppdatera markerade" : "Uppdatera \(n) sajt\(n == 1 ? "" : "er")"
        runButton.isEnabled = !running && n > 0 && choice != nil
        chooseButton.isEnabled = !running
        pluginButton.isEnabled = !running
    }

    @objc private func toggle(_ sender: NSButton) {
        let i = sender.tag
        guard i >= 0, i < rows.count, rows[i].eligible, !running else { return }
        rows[i].selected = sender.state == .on
        updateButtons()
    }

    @objc private func run() {
        guard let c = choice, !running else { return }
        let queue = rows.indices.filter { rows[$0].selected && rows[$0].eligible }
        guard !queue.isEmpty else { return }
        let a = NSAlert()
        a.messageText = "Uppdatera \(queue.count) sajt\(queue.count == 1 ? "" : "er") till \(c.slug) \(c.version)?"
        a.informativeText = "Ändringar som är gjorda direkt i temats mapp försvinner. Barnteman påverkas inte. Appen stannar vid första felet. Prova gärna med en sajt först."
        a.addButton(withTitle: "Uppdatera")
        a.addButton(withTitle: "Avbryt")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        running = true
        updateButtons()
        next(queue, 0, c)
    }

    private func next(_ queue: [Int], _ n: Int, _ c: Choice) {
        guard n < queue.count else {
            running = false
            statusLabel.stringValue = "Klart: \(queue.count) sajt\(queue.count == 1 ? "" : "er") uppdaterade."
            updateButtons()
            return
        }
        let i = queue[n]
        let site = rows[i].site
        guard let secret = SecretStore.stored(site.id.uuidString) else {
            fail(i, "Nyckel saknas. Klistra in den igen under Hantera sajter.", site)
            return
        }
        rows[i].note = "Laddar upp…"
        statusLabel.stringValue = "Uppdaterar \(site.name) (\(n + 1) av \(queue.count))…"
        table.reloadData()
        ThemeInstaller.upload(site: site, secret: secret, zip: c.url, sha256: c.sha256) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .success(let version):
                self.rows[i].installed = version
                self.rows[i].selected = false
                self.rows[i].note = "✓ Uppdaterad till \(version)"
                self.table.reloadData()
                self.next(queue, n + 1, c)
            case .failure(let why):
                self.fail(i, why, site)
            }
        }
    }

    private func fail(_ i: Int, _ why: String, _ site: Site) {
        rows[i].note = "✗ " + why
        table.reloadData()
        running = false
        statusLabel.stringValue = "Stoppade vid \(site.name)."
        updateButtons()
        Opener.alert("Stoppade vid \(site.name)", why + "\n\nDe sajter som redan är uppdaterade är kvar. Åtgärda felet och försök igen för resten.")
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
            box.isEnabled = r.eligible && !running
            return box
        case "site": return label(r.site.name)
        case "ver": return label(r.installed ?? "–")
        default:
            let t = label(r.note)
            t.textColor = r.note.hasPrefix("✗") ? .systemRed : (r.note.hasPrefix("✓") ? .systemGreen : .secondaryLabelColor)
            return t
        }
    }

    private func label(_ text: String) -> NSTextField {
        let t = NSTextField(labelWithString: text)
        t.lineBreakMode = .byTruncatingTail
        return t
    }
}
