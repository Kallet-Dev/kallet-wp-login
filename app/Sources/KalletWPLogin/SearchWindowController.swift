import AppKit
import KalletLoginCore

/// Litet sökfönster för många sajter: skriv, tryck Retur och sajten öppnas.
final class SearchWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let store: SiteStore
    private let panel: NSPanel
    private let field = NSSearchField()
    private let table = NSTableView()
    private var shown: [Site] = []

    init(store: SiteStore) {
        self.store = store
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        panel.title = "Sök sajt"
        panel.isReleasedWhenClosed = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("site"))
        column.width = 400
        table.addTableColumn(column)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        field.placeholderString = "Skriv för att söka"
        field.delegate = self

        guard let content = panel.contentView else { return }
        for v in [field, scroll] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
    }

    func show() {
        field.stringValue = ""
        filter()
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    private func filter() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        shown = store.sites.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.url.lowercased().contains(q) }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
    }

    @objc private func openSelected() {
        let row = table.selectedRow >= 0 ? table.selectedRow : 0
        guard row < shown.count else { return }
        let site = shown[row]
        panel.close()
        Opener.open(site, store: store)
    }

    private func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        let next = min(max(table.selectedRow + delta, 0), shown.count - 1)
        table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    // MARK: Sökfältet

    func controlTextDidChange(_ obj: Notification) { filter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): openSelected(); return true
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
        default: return false
        }
    }

    // MARK: Tabellen

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let s = shown[row]
        let text = NSTextField(labelWithString: "\(s.name)  –  \(SiteStore.normalized(s.url))")
        text.lineBreakMode = .byTruncatingTail
        return text
    }
}
