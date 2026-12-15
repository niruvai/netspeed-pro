import Cocoa
import SwiftUI
import ServiceManagement
import UserNotifications
import SystemConfiguration

// MARK: - Helpers
func formatSpeed(_ bytesPerSec: Double, bits: Bool) -> String {
    let units = bits ? ["b/s", "Kb/s", "Mb/s", "Gb/s"] : ["B/s", "KB/s", "MB/s", "GB/s"]
    let base: Double = bits ? 1000 : 1024
    var v = bits ? bytesPerSec * 8 : bytesPerSec
    var i = 0
    while v >= base && i < units.count - 1 { v /= base; i += 1 }
    if i == 0 || v >= 100 { return String(format: "%.0f ", v) + units[i] }
    return String(format: "%.1f ", v) + units[i]
}

func formatBytes(_ b: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(max(b, 0)), countStyle: .file)
}

struct Sample { var down: Double; var up: Double }

func isCounted(_ n: String) -> Bool {
    let skip = ["lo", "utun", "awdl", "llw", "anpi", "ap", "gif", "stf", "bridge", "ipsec"]
    return !skip.contains { n.hasPrefix($0) }
}

func readCounters() -> [String: (UInt32, UInt32)] {
    var result: [String: (UInt32, UInt32)] = [:]
    var ifaddr: UnsafeMutablePointer<ifaddrs>? = nil
    guard getifaddrs(&ifaddr) == 0 else { return result }
    defer { freeifaddrs(ifaddr) }
    var ptr = ifaddr
    while let p = ptr {
        let ifa = p.pointee
        if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
            let name = String(cString: ifa.ifa_name)
            if isCounted(name) {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                result[name] = (d.ifi_ibytes, d.ifi_obytes)
            }
        }
        ptr = ifa.ifa_next
    }
    return result
}

func ipv4(of iface: String) -> String? {
    var ifaddr: UnsafeMutablePointer<ifaddrs>? = nil
    guard getifaddrs(&ifaddr) == 0 else { return nil }
    defer { freeifaddrs(ifaddr) }
    var ptr = ifaddr
    while let p = ptr {
        let ifa = p.pointee
        if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), String(cString: ifa.ifa_name) == iface {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        ptr = ifa.ifa_next
    }
    return nil
}

func friendlyName(_ bsd: String) -> String {
    let all = (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? []
    for i in all {
        if let n = SCNetworkInterfaceGetBSDName(i) as String?, n == bsd,
           let disp = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? {
            return "\(disp) (\(bsd))"
        }
    }
    return bsd.isEmpty ? "—" : bsd
}

func notify(_ title: String, _ body: String) {
    guard (UserDefaults.standard.object(forKey: "notifyOn") as? Bool) ?? true else { return }
    let c = UNMutableNotificationContent()
    c.title = title
    c.body = body
    c.sound = .default
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
}

// MARK: - Monitor
final class NetMonitor: ObservableObject {
    @Published var down: Double = 0
    @Published var up: Double = 0
    @Published var history: [Sample] = Array(repeating: Sample(down: 0, up: 0), count: 60)
    @Published var peakDown: Double = 0
    @Published var peakUp: Double = 0
    @Published var sessionDown: Double = 0
    @Published var sessionUp: Double = 0
    @Published var todayDown: Double = 0
    @Published var todayUp: Double = 0
    @Published var ping: Double? = nil
    @Published var online = true
    @Published var publicIP = "…"
    @Published var localIP = "—"
    @Published var interfaceName = "—"
    @Published var testing = false
    @Published var testStatus = ""
    @Published var testDown: Double? = nil
    @Published var testUp: Double? = nil

    // Settings (no SwiftUI property-wrapper macros needed)
    @Published var unitBits: Bool = UserDefaults.standard.bool(forKey: "unitBits") { didSet { UserDefaults.standard.set(unitBits, forKey: "unitBits") } }
    @Published var displayMode: Int = UserDefaults.standard.integer(forKey: "displayMode") { didSet { UserDefaults.standard.set(displayMode, forKey: "displayMode") } }
    @Published var colorize: Bool = UserDefaults.standard.bool(forKey: "colorize") { didSet { UserDefaults.standard.set(colorize, forKey: "colorize") } }
    @Published var notifyOn: Bool = (UserDefaults.standard.object(forKey: "notifyOn") as? Bool) ?? true { didSet { UserDefaults.standard.set(notifyOn, forKey: "notifyOn") } }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled {
        didSet {
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {}
        }
    }

    var onTick: (() -> Void)?
    private var last: [String: (UInt32, UInt32)] = [:]
    private var lastTime = Date()
    private var activeBSD = ""
    private var tickCount = 0
    private var pingBusy = false
    private var pingFails = 0
    private var hasPingResult = false
    private let defaults = UserDefaults.standard

    func start() {
        loadToday()
        if defaults.object(forKey: "lastTestDown") != nil { testDown = defaults.double(forKey: "lastTestDown") }
        if defaults.object(forKey: "lastTestUp") != nil { testUp = defaults.double(forKey: "lastTestUp") }
        last = readCounters()
        lastTime = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        let pt = Timer(timeInterval: 4, repeats: true) { [weak self] _ in self?.doPing() }
        RunLoop.main.add(pt, forMode: .common)
        doPing()
        fetchPublicIP()
    }

    private func dayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func loadToday() {
        if defaults.string(forKey: "usageDay") != dayKey() {
            defaults.set(dayKey(), forKey: "usageDay")
            defaults.set(0.0, forKey: "usageDown")
            defaults.set(0.0, forKey: "usageUp")
        }
        todayDown = defaults.double(forKey: "usageDown")
        todayUp = defaults.double(forKey: "usageUp")
    }

    func save() {
        defaults.set(dayKey(), forKey: "usageDay")
        defaults.set(todayDown, forKey: "usageDown")
        defaults.set(todayUp, forKey: "usageUp")
    }

    func resetToday() {
        todayDown = 0; todayUp = 0
        sessionDown = 0; sessionUp = 0
        peakDown = 0; peakUp = 0
        save()
    }

    private func wrapDelta(_ cur: UInt32, _ old: UInt32) -> UInt64 {
        cur >= old ? UInt64(cur - old) : UInt64(cur) + (UInt64(UInt32.max) - UInt64(old)) + 1
    }

    private func updateInterfaceInfo() {
        interfaceName = friendlyName(activeBSD)
        localIP = ipv4(of: activeBSD) ?? "—"
    }

    private func tick() {
        let cur = readCounters()
        let now = Date()
        let dt = max(now.timeIntervalSince(lastTime), 0.25)
        lastTime = now
        var dIn: UInt64 = 0, dOut: UInt64 = 0
        var best: UInt64 = 0
        var bestName: String? = nil
        for (name, val) in cur {
            guard let old = last[name] else { continue }
            let i = wrapDelta(val.0, old.0), o = wrapDelta(val.1, old.1)
            if i + o > 2_000_000_000 { continue }
            dIn += i; dOut += o
            if i + o > best { best = i + o; bestName = name }
        }
        last = cur
        down = Double(dIn) / dt
        up = Double(dOut) / dt
        var h = history
        h.removeFirst()
        h.append(Sample(down: down, up: up))
        history = h
        peakDown = max(peakDown, down)
        peakUp = max(peakUp, up)
        sessionDown += Double(dIn); sessionUp += Double(dOut)
        todayDown += Double(dIn); todayUp += Double(dOut)
        tickCount += 1

        if let n = bestName, best > 4096, n != activeBSD {
            activeBSD = n
            updateInterfaceInfo()
            fetchPublicIP()
        } else if activeBSD.isEmpty || tickCount % 15 == 0 {
            if activeBSD.isEmpty { activeBSD = cur.keys.contains("en0") ? "en0" : (cur.keys.sorted().first ?? "") }
            updateInterfaceInfo()
        }
        if tickCount % 10 == 0 {
            if defaults.string(forKey: "usageDay") != dayKey() { todayDown = 0; todayUp = 0 }
            save()
        }
        if tickCount % 300 == 0 { fetchPublicIP() }
        onTick?()
    }

    private func doPing() {
        if pingBusy { return }
        pingBusy = true
        DispatchQueue.global(qos: .utility).async {
            var result: Double? = nil
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/sbin/ping")
            p.arguments = ["-c", "1", "-t", "2", "1.1.1.1"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if let s = String(data: data, encoding: .utf8),
                   let r = s.range(of: "time=[0-9.]+", options: .regularExpression) {
                    result = Double(String(s[r].dropFirst(5)))
                }
            } catch {}
            DispatchQueue.main.async { self.handlePing(result) }
        }
    }

    private func handlePing(_ r: Double?) {
        pingBusy = false
        let wasOnline = online
        if let r = r {
            ping = r; pingFails = 0; online = true
        } else {
            pingFails += 1; ping = nil
            if pingFails >= 2 { online = false }
        }
        if hasPingResult && wasOnline != online {
            if online {
                notify("Internet is back ✅", "You are online again.")
                fetchPublicIP()
            } else {
                notify("No internet connection ⚠️", "Your connection has dropped.")
            }
        }
        hasPingResult = true
    }

    func fetchPublicIP() {
        guard let url = URL(string: "https://api.ipify.org") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let ip = data.flatMap { String(data: $0, encoding: .utf8) }?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            DispatchQueue.main.async { self.publicIP = ip.isEmpty ? "—" : ip }
        }.resume()
    }

    func runSpeedTest() {
        guard !testing else { return }
        testing = true
        testDown = nil; testUp = nil
        testStatus = "Testing download…"
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.timeoutIntervalForRequest = 40
        let session = URLSession(configuration: cfg)
        let dlURL = URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!
        let t0 = Date()
        session.dataTask(with: dlURL) { data, _, err in
            let dt = Date().timeIntervalSince(t0)
            let count = data?.count ?? 0
            let dMbps: Double? = (err == nil && count > 0) ? Double(count) * 8 / dt / 1_000_000 : nil
            DispatchQueue.main.async {
                self.testDown = dMbps
                self.testStatus = "Testing upload…"
            }
            var req = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!)
            req.httpMethod = "POST"
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let body = Data(count: 8_000_000)
            let t1 = Date()
            session.uploadTask(with: req, from: body) { _, _, err2 in
                let dt2 = Date().timeIntervalSince(t1)
                let uMbps: Double? = err2 == nil ? Double(body.count) * 8 / dt2 / 1_000_000 : nil
                DispatchQueue.main.async {
                    self.testUp = uMbps
                    self.testing = false
                    self.testStatus = (dMbps == nil && uMbps == nil) ? "Test failed" : ""
                    if let d = dMbps { self.defaults.set(d, forKey: "lastTestDown") }
                    if let u = uMbps { self.defaults.set(u, forKey: "lastTestUp") }
                }
                session.finishTasksAndInvalidate()
            }.resume()
        }.resume()
    }
}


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

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    func start() {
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

// MARK: - Views
struct SparkGraph: View {
    let samples: [Sample]
    var body: some View {
        GeometryReader { g in
            let mx = max(samples.map { max($0.down, $0.up) }.max() ?? 0, 2048)
            let w = g.size.width
            let h = g.size.height
            let step = w / CGFloat(max(samples.count - 1, 1))
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h))
                    for (i, s) in samples.enumerated() {
                        p.addLine(to: CGPoint(x: CGFloat(i) * step, y: h - CGFloat(s.down / mx) * h * 0.9))
                    }
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }.fill(LinearGradient(colors: [Color.blue.opacity(0.35), Color.blue.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    for (i, s) in samples.enumerated() {
                        let pt = CGPoint(x: CGFloat(i) * step, y: h - CGFloat(s.down / mx) * h * 0.9)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }.stroke(Color.blue, lineWidth: 1.5)
                Path { p in
                    for (i, s) in samples.enumerated() {
                        let pt = CGPoint(x: CGFloat(i) * step, y: h - CGFloat(s.up / mx) * h * 0.9)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }.stroke(Color.pink, lineWidth: 1.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct SpeedCard: View {
    let title: String
    let icon: String
    let value: String
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption).foregroundColor(color)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.12)))
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary
    var body: some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            Text(value)
                .foregroundColor(valueColor)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .textSelection(.enabled)
        }
        .font(.callout)
    }
}

struct PopoverView: View {
    @ObservedObject var m: NetMonitor
    @ObservedObject var updater: Updater
    private var unitBits: Bool { m.unitBits }

    private var pingColor: Color {
        guard let p = m.ping else { return .secondary }
        if p < 50 { return .green }
        if p < 120 { return .orange }
        return .red
    }

    private var testText: String {
        if !m.testStatus.isEmpty { return m.testStatus }
        var parts: [String] = []
        if let d = m.testDown { parts.append(String(format: "↓ %.1f", d)) }
        if let u = m.testUp { parts.append(String(format: "↑ %.1f", u)) }
        return parts.isEmpty ? "Not tested yet" : parts.joined(separator: "  ") + " Mbps"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "network").foregroundColor(.accentColor)
                Text("NetSpeed Pro").font(.headline)
                Spacer()
                Circle().fill(m.online ? Color.green : Color.red).frame(width: 8, height: 8)
                Text(m.online ? "Online" : "Offline").font(.caption).foregroundColor(.secondary)
            }

            if updater.updateAvailable {
                HStack {
                    Image(systemName: "arrow.down.app.fill").foregroundColor(.white)
                    Text("Version \(updater.latestVersion ?? "") available").foregroundColor(.white).font(.callout.weight(.semibold))
                    Spacer()
                    Button(updater.working ? "Updating…" : "Update now") { updater.install() }
                        .disabled(updater.working)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor))
            }

            HStack(spacing: 10) {
                SpeedCard(title: "Download", icon: "arrow.down.circle.fill", value: formatSpeed(m.down, bits: unitBits), color: .blue)
                SpeedCard(title: "Upload", icon: "arrow.up.circle.fill", value: formatSpeed(m.up, bits: unitBits), color: .pink)
            }

            VStack(alignment: .leading, spacing: 4) {
                SparkGraph(samples: m.history).frame(height: 70)
                HStack {
                    Text("Last 60 seconds").font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    Text("● Download").font(.caption2).foregroundColor(.blue)
                    Text("● Upload").font(.caption2).foregroundColor(.pink)
                }
            }

            VStack(spacing: 6) {
                InfoRow(label: "Ping", value: m.ping.map { String(format: "%.0f ms", $0) } ?? "—", valueColor: pingColor)
                InfoRow(label: "Peak speed", value: "↓ \(formatSpeed(m.peakDown, bits: unitBits))  ↑ \(formatSpeed(m.peakUp, bits: unitBits))")
                InfoRow(label: "Used today", value: "↓ \(formatBytes(m.todayDown))  ↑ \(formatBytes(m.todayUp))")
                InfoRow(label: "This session", value: "↓ \(formatBytes(m.sessionDown))  ↑ \(formatBytes(m.sessionUp))")
                InfoRow(label: "Connection", value: m.interfaceName)
                InfoRow(label: "Local IP", value: m.localIP)
                InfoRow(label: "Public IP", value: m.publicIP)
            }

            Divider()

            HStack(spacing: 8) {
                Button(action: { m.runSpeedTest() }) {
                    Label(m.testing ? "Testing…" : "Speed Test", systemImage: "speedometer")
                }
                .disabled(m.testing)
                if m.testing { ProgressView().controlSize(.small) }
                Spacer()
                Text(testText).font(.system(.callout, design: .monospaced)).foregroundColor(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Menu bar display").font(.caption).foregroundColor(.secondary)
                Picker("", selection: $m.displayMode) {
                    Text("Two lines ↑↓").tag(0)
                    Text("Download only").tag(1)
                    Text("One line").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Toggle("Show in Mbps (bits)", isOn: $m.unitBits)
                Toggle("Color by speed", isOn: $m.colorize)
                Toggle("Notify when connection drops/returns", isOn: $m.notifyOn)
                Toggle("Launch at login", isOn: $m.launchAtLogin)
                Toggle("Install updates automatically", isOn: $updater.autoInstall)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()

            HStack {
                Button("Reset stats") { m.resetToday() }
                Button("Check for Updates") { updater.check(manual: true) }.disabled(updater.working)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            HStack {
                Text(updater.status.isEmpty ? "NetSpeed Pro v\(updater.currentVersion)" : updater.status)
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("GitHub") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/\(Updater.repo)")!)
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var monitor: NetMonitor!
    var updater: Updater!

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor = NetMonitor()
        updater = Updater()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: PopoverView(m: monitor, updater: updater))
        monitor.onTick = { [weak self] in self?.render() }
        monitor.start()
        updater.start()
        render()
        if UserDefaults.standard.bool(forKey: "justUpdated") {
            UserDefaults.standard.set(false, forKey: "justUpdated")
            notify("NetSpeed Pro updated ✅", "Now running version \(updater.currentVersion).")
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.save()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func speedColor(_ v: Double) -> NSColor {
        if v < 10 * 1024 { return .secondaryLabelColor }
        if v < 1024 * 1024 { return .systemBlue }
        if v < 5 * 1024 * 1024 { return .systemGreen }
        return .systemOrange
    }

    func render() {
        guard let button = statusItem.button else { return }
        let d = UserDefaults.standard
        let mode = d.integer(forKey: "displayMode")
        let bits = d.bool(forKey: "unitBits")
        let colorize = d.bool(forKey: "colorize")

        if !monitor.online {
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = NSAttributedString(string: "⚠︎ Offline", attributes: [
                .foregroundColor: NSColor.systemRed,
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold)])
            statusItem.length = NSStatusItem.variableLength
            return
        }

        let downS = "↓ " + formatSpeed(monitor.down, bits: bits)
        let upS = "↑ " + formatSpeed(monitor.up, bits: bits)
        let sample = "↓ 888.8 " + (bits ? "Mb/s" : "MB/s")

        if mode == 0 {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
            let w = ceil((sample as NSString).size(withAttributes: [.font: font]).width) + 2
            let upC = colorize ? speedColor(monitor.up) : NSColor.black
            let downC = colorize ? speedColor(monitor.down) : NSColor.black
            let img = NSImage(size: NSSize(width: w, height: 22), flipped: false) { _ in
                (upS as NSString).draw(at: NSPoint(x: 0, y: 11), withAttributes: [.font: font, .foregroundColor: upC])
                (downS as NSString).draw(at: NSPoint(x: 0, y: 0.5), withAttributes: [.font: font, .foregroundColor: downC])
                return true
            }
            img.isTemplate = !colorize
            button.attributedTitle = NSAttributedString(string: "")
            button.image = img
            button.imagePosition = .imageOnly
            statusItem.length = w + 8
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            let text = mode == 1 ? downS : "\(downS)  \(upS)"
            let widthSample = mode == 1 ? sample : "\(sample)  \(sample)"
            let w = ceil((widthSample as NSString).size(withAttributes: [.font: font]).width)
            var attrs: [NSAttributedString.Key: Any] = [.font: font]
            if colorize { attrs[.foregroundColor] = speedColor(mode == 1 ? monitor.down : max(monitor.down, monitor.up)) }
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = NSAttributedString(string: text, attributes: attrs)
            statusItem.length = w + 12
        }
    }
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
