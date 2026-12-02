import AppKit
import KalletLoginCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SiteStore()
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindowController?
    private let checker = SiteChecker()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: "Kallet WP Login")
            button.toolTip = "Kallet WP Login"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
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
                let item = NSMenuItem(title: site.name, action: #selector(openSite(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = site.id
                // Visa senast kända status direkt och förnya den om den är äldre än en halv minut.
                if let known = checker.cached(site) { apply(known.status, to: item) } else { apply(.unknown, to: item) }
                if (checker.cached(site)?.age ?? .infinity) > 30 {
                    checker.check(site) { [weak self, weak item] status in
                        guard let self, let item else { return }
                        self.apply(status, to: item)
                    }
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let manage = NSMenuItem(title: "Hantera sajter…", action: #selector(showSettings), keyEquivalent: ",")
        manage.target = self
        menu.addItem(manage)
        menu.addItem(NSMenuItem(title: "Avsluta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func apply(_ status: SiteStatus, to item: NSMenuItem) {
        item.image = AppDelegate.dot(status.color)
        item.toolTip = status.text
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

    @objc private func openSite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let site = store.sites.first(where: { $0.id == id }) else { return }
        Opener.open(site, store: store)
    }

    @objc private func showSettings() {
        if settings == nil { settings = SettingsWindowController(store: store) }
        settings?.show()
    }
}
