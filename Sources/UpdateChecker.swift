import AppKit

/// Checks GitHub Releases for a newer version of the app.
/// Runs automatically at launch (at most once a day) and on demand from the app menu.
enum UpdateChecker {
    static let repository = "udiweinstein/notepad-for-mac"
    private static let lastCheckKey = "LastUpdateCheck"
    private static let skippedVersionKey = "SkippedUpdateVersion"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Silent check at launch: only speaks up when a newer version exists.
    static func checkInBackground() {
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < 24 * 3600 { return }
        check(userInitiated: false)
    }

    /// App ▸ Check for Updates… — always reports a result.
    static func checkNow() { check(userInitiated: true) }

    private static func check(userInitiated: Bool) {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Notepad-for-Mac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, _ in
            DispatchQueue.main.async {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    if userInitiated { alertFailure() }
                    return
                }
                UserDefaults.standard.set(Date(), forKey: lastCheckKey)
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let page = (json["html_url"] as? String).flatMap(URL.init(string:))
                    ?? URL(string: "https://github.com/\(repository)/releases/latest")!

                if isNewer(latest, than: currentVersion) {
                    if !userInitiated,
                       UserDefaults.standard.string(forKey: skippedVersionKey) == latest { return }
                    alertUpdate(latest: latest, page: page)
                } else if userInitiated {
                    alertUpToDate()
                }
            }
        }.resume()
    }

    /// Numeric dotted-version comparison ("1.10" > "1.9").
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private static func alertUpdate(latest: String, page: URL) {
        let alert = NSAlert()
        alert.messageText = "A new version of Notepad is available"
        alert.informativeText = "Version \(latest) is available. You have \(currentVersion)."
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(page)
        case .alertThirdButtonReturn: UserDefaults.standard.set(latest, forKey: skippedVersionKey)
        default: break
        }
    }

    private static func alertUpToDate() {
        let alert = NSAlert()
        alert.messageText = "You're up to date"
        alert.informativeText = "Notepad \(currentVersion) is the latest version."
        alert.runModal()
    }

    private static func alertFailure() {
        let alert = NSAlert()
        alert.messageText = "Couldn't check for updates"
        alert.informativeText = "Check your internet connection and try again."
        alert.runModal()
    }
}
