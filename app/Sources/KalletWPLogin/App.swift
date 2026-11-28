import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // Ingen ikon i Dock.
    }
}

@main
struct KalletWPLoginApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = SiteStore()

    var body: some Scene {
        MenuBarExtra("Kallet WP Login", systemImage: "key.fill") {
            if store.sites.isEmpty {
                Text("Inga sajter ännu").foregroundColor(.secondary)
            } else {
                ForEach(store.sites) { site in
                    Button(site.name) { Opener.open(site, store: store) }
                }
            }
            Divider()
            Button("Hantera sajter…") { SettingsWindow.show(store: store) }
                .keyboardShortcut(",")
            Button("Avsluta") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Eget fönster i stället för en Window-scen, som annars öppnas vid start.
enum SettingsWindow {
    private static var window: NSWindow?

    static func show(store: SiteStore) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                             styleMask: [.titled, .closable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Kallet WP Login – sajter"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SitesView(store: store))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
