import AppKit

/// Hämtar nya versioner från GitHub-releaser och byter ut appen på plats.
/// Filer som hämtas av appen själv får ingen karantänflagga, så macOS visar ingen säkerhetsruta.
final class AppUpdater {
    static let repo = "Kallet-Dev/kallet-wp-login"
    static let assetName = "Kallet-WP-Login-mac.zip"
    static let appName = "Kallet WP Login.app"

    /// Ny version som redan ligger på disk men ännu inte körs.
    private(set) var installedVersion: String?
    var onChange: (() -> Void)?
    private var busy = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Bara när appen körs som en riktig .app, inte vid `swift run`.
    var canUpdateInPlace: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    func check(userInitiated: Bool) {
        guard !busy else { return }
        guard canUpdateInPlace else {
            if userInitiated { tell("Kan inte uppdatera härifrån", "Appen körs inte som en vanlig app.") }
            return
        }
        busy = true
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(AppUpdater.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Kallet-WP-Login/\(AppUpdater.currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, error in
            guard let self else { return }
            guard error == nil, (resp as? HTTPURLResponse)?.statusCode == 200, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String, tag.hasPrefix("v"),
                  json["draft"] as? Bool != true, json["prerelease"] as? Bool != true else {
                self.finish(userInitiated, "Kunde inte söka efter uppdatering", "Ingen kontakt med GitHub.")
                return
            }
            let version = String(tag.dropFirst())
            guard AppUpdater.isNewer(version, than: AppUpdater.currentVersion) else {
                self.finish(userInitiated, "Du har den senaste versionen", "Version \(AppUpdater.currentVersion).")
                return
            }
            let prefix = "https://github.com/\(AppUpdater.repo)/releases/download/"
            let assets = json["assets"] as? [[String: Any]] ?? []
            guard let urlString = assets.first(where: { $0["name"] as? String == AppUpdater.assetName })?["browser_download_url"] as? String,
                  urlString.hasPrefix(prefix), let url = URL(string: urlString) else {
                self.finish(userInitiated, "Uppdateringen saknar appfil", "Version \(version) har ingen nedladdning för Mac än. Försök igen senare.")
                return
            }
            self.download(url, version: version, userInitiated: userInitiated)
        }.resume()
    }

    private func download(_ url: URL, version: String, userInitiated: Bool) {
        URLSession.shared.downloadTask(with: url) { [weak self] tmp, resp, error in
            guard let self else { return }
            guard let tmp, error == nil, (resp as? HTTPURLResponse)?.statusCode == 200 else {
                self.finish(userInitiated, "Nedladdningen misslyckades", "Försök igen om en stund.")
                return
            }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("kallet-update-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: work) }
            do {
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let zip = work.appendingPathComponent("update.zip")
                try FileManager.default.moveItem(at: tmp, to: zip)
                let out = work.appendingPathComponent("out")
                guard AppUpdater.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) else { throw UpdateError("Kunde inte packa upp filen.") }
                let newApp = out.appendingPathComponent(AppUpdater.appName)
                let plist = newApp.appendingPathComponent("Contents/Info.plist")
                guard let info = NSDictionary(contentsOf: plist),
                      info["CFBundleShortVersionString"] as? String == version,
                      info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
                    throw UpdateError("Filen innehåller inte rätt app.")
                }
                guard AppUpdater.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) else {
                    throw UpdateError("Appens signatur är ogiltig.")
                }
                _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: newApp)
                DispatchQueue.main.async {
                    self.busy = false
                    self.installedVersion = version
                    self.onChange?()
                    if userInitiated { self.tell("Version \(version) är installerad", "Välj Starta om i menyn för att börja använda den.") }
                }
            } catch let e as UpdateError {
                self.finish(userInitiated, "Uppdateringen misslyckades", e.message)
            } catch {
                self.finish(userInitiated, "Uppdateringen misslyckades",
                            "Appen kunde inte ersättas där den ligger (\(error.localizedDescription)). Flytta den till Program och försök igen.")
            }
        }.resume()
    }

    func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: Hjälpare

    private struct UpdateError: Error { let message: String; init(_ m: String) { message = m } }

    private static func run(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private func finish(_ userInitiated: Bool, _ title: String, _ text: String) {
        DispatchQueue.main.async {
            self.busy = false
            if userInitiated { self.tell(title, text) }
        }
    }

    private func tell(_ title: String, _ text: String) {
        DispatchQueue.main.async { Opener.alert(title, text) }
    }
}
