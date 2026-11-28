import SwiftUI
import KalletLoginCore

struct SitesView: View {
    @ObservedObject var store: SiteStore
    @State private var selection: UUID?
    @State private var draft: Site?
    @AppStorage(Opener.browserKey) private var browserID: String = ""
    private let browsers = Opener.browsers()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(store.sites, selection: $selection) { site in
                        Text(site.name).tag(site.id)
                    }
                    Divider()
                    HStack {
                        Button { newSite() } label: { Image(systemName: "plus") }
                        Button { pasteConfig() } label: { Image(systemName: "doc.on.clipboard") }
                            .help("Klistra in konfiguration från urklipp")
                        Button { removeSelected() } label: { Image(systemName: "minus") }
                            .disabled(selection == nil)
                        Spacer()
                    }
                    .padding(6)
                }
                .frame(width: 200)
                Divider()
                if let d = draft {
                    SiteEditor(site: d, store: store) { saved in
                        draft = saved
                        selection = saved.id
                    }
                    .id(d.id)
                } else {
                    Text("Välj eller lägg till en sajt").foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack {
                Picker("Webbläsare", selection: $browserID) {
                    Text("Standardwebbläsare").tag("")
                    ForEach(browsers, id: \.id) { Text($0.name).tag($0.id) }
                }
                .frame(width: 320)
                Spacer()
            }
            .padding(8)
        }
        .frame(minWidth: 640, minHeight: 380)
        .onChange(of: selection) { id in
            draft = store.sites.first { $0.id == id }
        }
    }

    private func newSite() {
        let s = Site(name: "", url: "https://", user: "")
        selection = nil
        draft = s
    }

    private func pasteConfig() {
        guard let text = NSPasteboard.general.string(forType: .string),
              let c = PastedConfig.parse(text) else {
            Opener.alert("Ingen giltig konfiguration i urklipp",
                         "Kopiera rutan under Verktyg → Kallet WP Login på sajten.")
            return
        }
        // Samma adress finns redan: uppdatera nyckeln i stället för att skapa dubblett.
        var site = store.sites.first { $0.url == c.url } ?? Site(name: c.name, url: c.url, user: c.user)
        site.user = c.user
        store.upsert(site, secret: c.secret)
        selection = site.id
        draft = site
    }

    private func removeSelected() {
        guard let id = selection, let s = store.sites.first(where: { $0.id == id }) else { return }
        store.remove(s)
        selection = nil
        draft = nil
    }
}

struct SiteEditor: View {
    @State var site: Site
    @State private var secret = ""
    let store: SiteStore
    let onSave: (Site) -> Void

    private var hasSecret: Bool { store.secret(for: site) != nil }

    var body: some View {
        Form {
            TextField("Namn", text: $site.name)
            TextField("Adress", text: $site.url)
            TextField("Användare", text: $site.user)
            SecureField("Nyckel", text: $secret, prompt: Text(hasSecret ? "Sparad i nyckelringen" : "Klistra in nyckeln"))
            HStack {
                Spacer()
                Button("Spara") {
                    store.upsert(site, secret: secret.isEmpty ? nil : secret)
                    secret = ""
                    onSave(site)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(site.name.isEmpty || site.url.isEmpty || site.user.isEmpty)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
