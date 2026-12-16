import Cocoa
import CoreWLAN
import ServiceManagement

struct WiFiInfo {
    var rssi: Int
    var noise: Int
    var txRate: Double
    var channel: Int
    var band: String
    var ssid: String?

    var bars: Int {
        if rssi >= -55 { return 4 }
        if rssi >= -65 { return 3 }
        if rssi >= -75 { return 2 }
        return 1
    }
    var quality: String {
        switch bars {
        case 4: return "Excellent"
        case 3: return "Good"
        case 2: return "Fair"
        default: return "Weak"
        }
    }
}

final class NetMonitor: ObservableObject {
    // Live stats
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
    @Published var routerPing: Double? = nil
    @Published var gateway: String? = nil
    @Published var wifi: WiFiInfo? = nil
    @Published var online = true
    @Published var publicIP = "…"
    @Published var localIP = "—"
    @Published var interfaceName = "—"

    // UI state (kept here: no SwiftUI property-wrapper macros needed)
    @Published var tab = 0
    @Published var appsShowToday = false

    // Settings
    @Published var unitBits: Bool = UserDefaults.standard.bool(forKey: "unitBits") { didSet { UserDefaults.standard.set(unitBits, forKey: "unitBits") } }
    @Published var displayMode: Int = UserDefaults.standard.integer(forKey: "displayMode") { didSet { UserDefaults.standard.set(displayMode, forKey: "displayMode") } }
    @Published var colorize: Bool = UserDefaults.standard.bool(forKey: "colorize") { didSet { UserDefaults.standard.set(colorize, forKey: "colorize") } }
    @Published var notifyOn: Bool = (UserDefaults.standard.object(forKey: "notifyOn") as? Bool) ?? true { didSet { UserDefaults.standard.set(notifyOn, forKey: "notifyOn") } }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled {
        didSet {
            guard !demoMode else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {}
        }
    }

    var demoMode = false
    var onTick: (() -> Void)?
    private var last: [String: (UInt32, UInt32)] = [:]
    private var lastTime = Date()
    private var activeBSD = ""
    private var tickCount = 0
    private var pingBusy = false
    private var pingStarted = Date.distantPast
    private var lastGatewayCheck = Date.distantPast
    private var pingFails = 0
    private var hasPingResult = false
    private let defaults = UserDefaults.standard

    var diagnosis: (text: String, color: NSColor) {
        if !online { return ("No internet connection", .systemRed) }
        if let w = wifi, w.bars <= 1 { return ("Weak Wi-Fi signal: move closer to the router", .systemOrange) }
        if let r = routerPing, r > 40 { return ("Slow link to your router: Wi-Fi is the bottleneck", .systemOrange) }
        if let p = ping, p > 120 { return ("Your ISP is slow right now (router link is fine)", .systemOrange) }
        return ("Connection looks healthy", .systemGreen)
    }

    func start() {
        loadToday()
        last = readCounters()
        lastTime = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        let pt = Timer(timeInterval: 4, repeats: true) { [weak self] _ in self?.doPing() }
        RunLoop.main.add(pt, forMode: .common)
        doPing()
        fetchPublicIP()
        updateWiFi()
        // After sleep the network changes under us: start the checks fresh.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.resetAfterWake()
        }
    }

    private func resetAfterWake() {
        pingBusy = false
        pingFails = 0
        gateway = nil
        lastGatewayCheck = .distantPast
        last = readCounters()
        lastTime = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.doPing() }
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
        guard !demoMode else { return }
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

    func updateWiFi() {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn() else { wifi = nil; return }
        let rssi = iface.rssiValue()
        if rssi == 0 { wifi = nil; return }
        var band = ""
        var channel = 0
        if let ch = iface.wlanChannel() {
            channel = ch.channelNumber
            switch ch.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default: band = ""
            }
        }
        wifi = WiFiInfo(rssi: rssi, noise: iface.noiseMeasurement(), txRate: iface.transmitRate(),
                        channel: channel, band: band, ssid: iface.ssid())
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
        if tickCount % 3 == 0 { updateWiFi() }
        if tickCount % 10 == 0 {
            if defaults.string(forKey: "usageDay") != dayKey() { todayDown = 0; todayUp = 0 }
            save()
        }
        if tickCount % 300 == 0 { fetchPublicIP() }
        onTick?()
    }

    private func doPing() {
        // Watchdog: a check that never finished must not block the next ones.
        if pingBusy && Date().timeIntervalSince(pingStarted) < 20 { return }
        pingBusy = true
        pingStarted = Date()
        let needGateway = gateway == nil || Date().timeIntervalSince(lastGatewayCheck) > 30
        if needGateway { lastGatewayCheck = Date() }
        let gw = gateway
        DispatchQueue.global(qos: .utility).async {
            let result = pingOnce("1.1.1.1") ?? pingOnce("8.8.8.8")
            // Ping can fail while the internet works (blocked ICMP, VPN): confirm with HTTPS before saying offline.
            let reachable = result != nil ? true : httpReachable()
            let newGateway = needGateway ? (defaultGateway() ?? gw) : gw
            let rPing = newGateway.flatMap { pingOnce($0, timeout: 1) }
            DispatchQueue.main.async {
                self.gateway = newGateway
                self.routerPing = rPing
                self.handlePing(result, reachable: reachable)
            }
        }
    }

    private func handlePing(_ r: Double?, reachable: Bool) {
        pingBusy = false
        let wasOnline = online
        if let r = r {
            ping = r; pingFails = 0; online = true
        } else if reachable {
            ping = nil; pingFails = 0; online = true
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
}
