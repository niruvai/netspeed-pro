import Cocoa
import SwiftUI

/// Renders the popover with demo data to PNG files (used for the README).
/// Usage: NetSpeedPro --render-screenshots <dir>
enum ScreenshotRenderer {
    static func run(outputDir: String, delegate d: AppDelegate) {
        // Never touch the user's real preferences: snapshot and restore them.
        let bid = Bundle.main.bundleIdentifier ?? "com.nirobislam.netspeedpro"
        let saved = UserDefaults.standard.persistentDomain(forName: bid)
        defer {
            if let s = saved { UserDefaults.standard.setPersistentDomain(s, forName: bid) }
            else { UserDefaults.standard.removePersistentDomain(forName: bid) }
            UserDefaults.standard.synchronize()
        }
        let dir = URL(fileURLWithPath: outputDir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        loadDemo(d)
        let tabs = ["overview", "apps", "speedtest", "settings"]
        for (i, name) in tabs.enumerated() {
            d.monitor.tab = i
            for dark in [true, false] {
                let file = dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
                render(d.makePopover(), dark: dark, to: file)
            }
        }
        renderMenuBar(d, to: dir.appendingPathComponent("menubar.png"))
    }

    static func loadDemo(_ d: AppDelegate) {
        let m = d.monitor!
        m.demoMode = true
        m.unitBits = false
        m.down = 24.6 * 1024 * 1024
        m.up = 3.2 * 1024 * 1024
        var h: [Sample] = []
        for i in 0..<60 {
            let x = Double(i)
            let dn = (12 + 9 * sin(x / 6) + 5 * sin(x / 2.3) + Double(i % 7)) * 1024 * 1024
            let upv = (2 + 1.2 * sin(x / 4 + 1) + Double(i % 3) * 0.4) * 1024 * 1024
            h.append(Sample(down: max(dn, 0), up: max(upv, 0)))
        }
        m.history = h
        m.peakDown = 41.8 * 1024 * 1024
        m.peakUp = 9.6 * 1024 * 1024
        m.todayDown = 6.42 * 1_000_000_000
        m.todayUp = 0.87 * 1_000_000_000
        m.sessionDown = 2.1 * 1_000_000_000
        m.sessionUp = 0.31 * 1_000_000_000
        m.ping = 18
        m.routerPing = 3
        m.wifi = WiFiInfo(rssi: -48, noise: -92, txRate: 1201, channel: 149, band: "5 GHz", ssid: nil)
        m.online = true
        m.publicIP = "203.0.113.42"
        m.localIP = "192.168.1.23"
        m.interfaceName = "Wi-Fi (en0)"

        func app(_ path: String) -> String? { FileManager.default.fileExists(atPath: path) ? path : nil }
        let rows: [(String, String, Double, Double)] = [
            ("Safari", "/Applications/Safari.app", 14.2, 0.6),
            ("App Store", "/System/Applications/App Store.app", 7.9, 0.1),
            ("Music", "/System/Applications/Music.app", 1.4, 0.05),
            ("Mail", "/System/Applications/Mail.app", 0.42, 0.9),
            ("Messages", "/System/Applications/Messages.app", 0.21, 0.35),
            ("FaceTime", "/System/Applications/FaceTime.app", 0.18, 0.31),
            ("mDNSResponder", "", 0.02, 0.01),
        ]
        let live = rows.map { AppUsage(id: $0.0, name: $0.0, iconPath: app($0.1), down: $0.2 * 1024 * 1024, up: $0.3 * 1024 * 1024) }
        let today = rows.map { AppUsage(id: $0.0, name: $0.0, iconPath: app($0.1), down: $0.2 * 280_000_000, up: $0.3 * 250_000_000) }
        d.apps.loadDemo(live: live, today: today)
        d.apps.enabled = true
        d.monitor.appsShowToday = false

        let t = d.tester!
        t.demoMode = true
        var recs: [SpeedTestRecord] = []
        let now = Date()
        for i in 0..<14 {
            let dn = 38 + 14 * sin(Double(i) / 2) + Double((i * 7) % 9)
            let upv = 9 + 3 * cos(Double(i) / 3) + Double(i % 4)
            recs.append(SpeedTestRecord(date: now.addingTimeInterval(-Double(i) * 3 * 3600), down: dn, up: upv, ping: 15 + Double(i % 6) * 2))
        }
        t.history = recs
        t.autoHours = 3

        d.updater.demoMode = true
    }

    static func render<V: View>(_ view: V, dark: Bool, to url: URL) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = view
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        host.appearance = appearance
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = appearance
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        win.orderOut(nil)
    }

    static func renderMenuBar(_ d: AppDelegate, to url: URL) {
        let view = HStack(spacing: 16) {
            Image(systemName: "wifi").font(.system(size: 14))
            VStack(alignment: .leading, spacing: 0) {
                Text("↑ 3.2 MB/s")
                Text("↓ 24.6 MB/s")
            }
            .font(.system(size: 9, weight: .semibold).monospacedDigit())
            Image(systemName: "battery.75").font(.system(size: 16))
            Text("Tue 15 Dec  9:41 PM").font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(Color(nsColor: .windowBackgroundColor))
        render(view, dark: true, to: url)
    }
}
