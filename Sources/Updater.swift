import Cocoa

// MARK: - Updater (GitHub Releases)
final class Updater: ObservableObject {
    static let repo = "niruvai/netspeed-pro"
    @Published var latestVersion: String? = nil
    @Published var updateAvailable = false
    @Published var working = false
    @Published var status = ""
    @Published var autoInstall: Bool = (UserDefaults.standard.object(forKey: "autoInstallUpdates") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoInstall, forKey: "autoInstallUpdates") }
    }
    private var downloadURL: URL? = nil
    var demoMode = false

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    func start() {
        guard !demoMode else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.check(manual: false) }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check(manual: false) }
        RunLoop.main.add(t, forMode: .common)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func check(manual: Bool) {
        if working { return }
        if manual { status = "Checking for updates…" }
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                DispatchQueue.main.async { if manual { self.status = "Couldn't check for updates" } }
                return
            }
            let v = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let assets = (json["assets"] as? [[String: Any]]) ?? []
            let zip = assets.first { (($0["name"] as? String) ?? "").hasSuffix(".zip") }
            let url = (zip?["browser_download_url"] as? String).flatMap { URL(string: $0) }
            DispatchQueue.main.async {
                self.latestVersion = v
                self.downloadURL = url
                self.updateAvailable = url != nil && Updater.isNewer(v, than: self.currentVersion)
                if self.updateAvailable {
                    self.status = ""
                    if !manual && self.autoInstall {
                        self.install()
                    } else if !manual {
                        notify("NetSpeed Pro update available", "Version \(v) is ready to install.")
                    }
                } else if manual {
                    self.status = "You're up to date (v\(self.currentVersion))"
                }
            }
        }.resume()
    }

    func install() {
        guard let url = downloadURL, !working else { return }
        working = true
        status = "Downloading update…"
        URLSession.shared.downloadTask(with: url) { tmp, _, err in
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("NetSpeedProUpdate-\(UUID().uuidString)")
            guard let tmp = tmp, err == nil,
                  (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil else {
                DispatchQueue.main.async { self.working = false; self.status = "Update download failed" }
                return
            }
            let zipURL = work.appendingPathComponent("update.zip")
            try? fm.moveItem(at: tmp, to: zipURL)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, work.path]
            try? unzip.run()
            unzip.waitUntilExit()
            let items = (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)) ?? []
            guard let newApp = items.first(where: { $0.pathExtension == "app" }) else {
                DispatchQueue.main.async { self.working = false; self.status = "Update package is invalid" }
                return
            }
            let target = Bundle.main.bundleURL.path
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
            rm -rf "\(target)"
            /usr/bin/ditto "\(newApp.path)" "\(target)"
            /usr/bin/xattr -dr com.apple.quarantine "\(target)" 2>/dev/null
            /usr/bin/open "\(target)"
            rm -rf "\(work.path)"
            """
            let sh = Process()
            sh.executableURL = URL(fileURLWithPath: "/bin/bash")
            sh.arguments = ["-c", script]
            do {
                try sh.run()
                DispatchQueue.main.async {
                    self.status = "Installing update…"
                    UserDefaults.standard.set(true, forKey: "justUpdated")
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async { self.working = false; self.status = "Update failed" }
            }
        }.resume()
    }
}

