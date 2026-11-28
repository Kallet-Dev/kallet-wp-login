import AppKit
import KalletLoginCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SiteStore()
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindowController?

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
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let manage = NSMenuItem(title: "Hantera sajter…", action: #selector(showSettings), keyEquivalent: ",")
        manage.target = self
        menu.addItem(manage)
        menu.addItem(NSMenuItem(title: "Avsluta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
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
