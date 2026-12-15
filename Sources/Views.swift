import Cocoa
import SwiftUI

// MARK: - Small components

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

struct InfoRow<Trailing: View>: View {
    let label: String
    let trailing: Trailing
    init(label: String, @ViewBuilder trailing: () -> Trailing) {
        self.label = label
        self.trailing = trailing()
    }
    var body: some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            trailing
        }
        .font(.callout)
    }
}

struct ValueText: View {
    let text: String
    var color: Color = .primary
    var body: some View {
        Text(text)
            .foregroundColor(color)
            .font(.system(.callout, design: .monospaced))
            .lineLimit(1)
            .textSelection(.enabled)
    }
}

struct SignalBars: View {
    let bars: Int
    var color: Color {
        switch bars {
        case 4: return .green
        case 3: return .green
        case 2: return .orange
        default: return .red
        }
    }
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i <= bars ? color : Color.primary.opacity(0.15))
                    .frame(width: 4, height: CGFloat(4 + i * 3))
            }
        }
    }
}

func pingColor(_ p: Double?) -> Color {
    guard let p = p else { return .secondary }
    if p < 50 { return .green }
    if p < 120 { return .orange }
    return .red
}

func msText(_ p: Double?) -> String {
    p.map { String(format: "%.0f ms", $0) } ?? "—"
}

struct AppIconView: View {
    let path: String?
    var body: some View {
        if let path = path {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "gearshape.2.fill")
                .foregroundColor(.secondary)
                .frame(width: 20, height: 20)
        }
    }
}

// MARK: - Tabs

struct OverviewTab: View {
    @ObservedObject var m: NetMonitor
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SpeedCard(title: "Download", icon: "arrow.down.circle.fill", value: formatSpeed(m.down, bits: m.unitBits), color: .blue)
                SpeedCard(title: "Upload", icon: "arrow.up.circle.fill", value: formatSpeed(m.up, bits: m.unitBits), color: .pink)
            }
            VStack(alignment: .leading, spacing: 4) {
                SparkGraph(samples: m.history).frame(height: 64)
                HStack {
                    Text("Last 60 seconds").font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    Text("● Download").font(.caption2).foregroundColor(.blue)
                    Text("● Upload").font(.caption2).foregroundColor(.pink)
                }
            }
            HStack(spacing: 6) {
                Circle().fill(Color(nsColor: m.diagnosis.color)).frame(width: 7, height: 7)
                Text(m.diagnosis.text).font(.caption).foregroundColor(.secondary)
            }
            VStack(spacing: 6) {
                InfoRow(label: "Internet ping") { ValueText(text: msText(m.ping), color: pingColor(m.ping)) }
                InfoRow(label: "Router ping") { ValueText(text: msText(m.routerPing), color: pingColor(m.routerPing.map { $0 * 3 })) }
                if let w = m.wifi {
                    InfoRow(label: "Wi-Fi signal") {
                        HStack(spacing: 6) {
                            SignalBars(bars: w.bars)
                            ValueText(text: "\(w.quality) · \(w.rssi) dBm")
                        }
                    }
                    InfoRow(label: "Wi-Fi link") {
                        ValueText(text: "\(Int(w.txRate)) Mbps · \(w.band) ch \(w.channel)")
                    }
                }
                InfoRow(label: "Used today") {
                    ValueText(text: "\(formatBytes(m.todayDown + m.todayUp))  (↓\(formatBytes(m.todayDown)) ↑\(formatBytes(m.todayUp)))")
                }
                InfoRow(label: "This session") { ValueText(text: "↓ \(formatBytes(m.sessionDown))  ↑ \(formatBytes(m.sessionUp))") }
                InfoRow(label: "Peak speed") { ValueText(text: "↓ \(formatSpeed(m.peakDown, bits: m.unitBits))  ↑ \(formatSpeed(m.peakUp, bits: m.unitBits))") }
                InfoRow(label: "Connection") { ValueText(text: m.interfaceName) }
                InfoRow(label: "Local IP") { ValueText(text: m.localIP) }
                InfoRow(label: "Public IP") { ValueText(text: m.publicIP) }
            }
        }
    }
}

struct AppsTab: View {
    @ObservedObject var m: NetMonitor
    @ObservedObject var apps: AppUsageMonitor
    var body: some View {
        let list = m.appsShowToday ? apps.today : apps.live
        let maxTotal = max(list.map { $0.total }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $m.appsShowToday) {
                Text("Right now").tag(false)
                Text("Today").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if !apps.enabled {
                Text("Per-app tracking is turned off in Settings.")
                    .font(.callout).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else if list.isEmpty {
                Text(m.appsShowToday ? "No usage recorded yet today." : "No app is using the network right now.")
                    .font(.callout).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                VStack(spacing: 8) {
                    ForEach(list) { a in
                        VStack(spacing: 3) {
                            HStack(spacing: 8) {
                                AppIconView(path: a.iconPath)
                                Text(a.name).font(.callout).lineLimit(1)
                                Spacer()
                                Text(m.appsShowToday
                                     ? "↓\(formatBytes(a.down)) ↑\(formatBytes(a.up))"
                                     : "↓\(formatSpeed(a.down, bits: m.unitBits)) ↑\(formatSpeed(a.up, bits: m.unitBits))")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.06))
                                    Capsule()
                                        .fill(LinearGradient(colors: [.blue, .pink], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(3, g.size.width * CGFloat(a.total / maxTotal)))
                                }
                            }
                            .frame(height: 4)
                            .padding(.leading, 28)
                        }
                    }
                }
            }
            HStack {
                Text(m.appsShowToday ? "Total per app since midnight" : "Updates every 3 seconds")
                    .font(.caption2).foregroundColor(.secondary)
                Spacer()
                if m.appsShowToday {
                    Button("Reset") { apps.reset() }.buttonStyle(.link).font(.caption)
                }
            }
        }
    }
}

struct SpeedTestTab: View {
    @ObservedObject var m: NetMonitor
    @ObservedObject var tester: SpeedTester

    private static let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d, HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SpeedCard(title: "Download", icon: "arrow.down.circle.fill",
                          value: tester.latest?.down.map { String(format: "%.1f Mbps", $0) } ?? "—", color: .blue)
                SpeedCard(title: "Upload", icon: "arrow.up.circle.fill",
                          value: tester.latest?.up.map { String(format: "%.1f Mbps", $0) } ?? "—", color: .pink)
            }
            HStack(spacing: 8) {
                Button(action: { tester.run() }) {
                    Label(tester.testing ? "Testing…" : "Run speed test", systemImage: "speedometer")
                }
                .disabled(tester.testing)
                if tester.testing { ProgressView().controlSize(.small) }
                Spacer()
                Text(tester.status.isEmpty ? (tester.latest.map { "Last: " + SpeedTestTab.df.string(from: $0.date) } ?? "No tests yet") : tester.status)
                    .font(.caption).foregroundColor(.secondary)
            }

            if tester.history.count > 1 {
                let recent = Array(tester.history.prefix(24).reversed())
                let mx = max(recent.compactMap { $0.down }.max() ?? 1, recent.compactMap { $0.up }.max() ?? 1, 1)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(recent) { r in
                            HStack(alignment: .bottom, spacing: 1) {
                                RoundedRectangle(cornerRadius: 2).fill(Color.blue)
                                    .frame(height: max(2, CGFloat((r.down ?? 0) / mx) * 60))
                                RoundedRectangle(cornerRadius: 2).fill(Color.pink)
                                    .frame(height: max(2, CGFloat((r.up ?? 0) / mx) * 60))
                            }
                        }
                    }
                    .frame(height: 60, alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                    Text("Last \(recent.count) tests (Mbps)").font(.caption2).foregroundColor(.secondary)
                }
            }

            if !tester.history.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                        Text("↓ Mbps").frame(width: 62, alignment: .trailing)
                        Text("↑ Mbps").frame(width: 62, alignment: .trailing)
                        Text("Ping").frame(width: 48, alignment: .trailing)
                    }
                    .font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                    .padding(.bottom, 4)
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(tester.history.prefix(100)) { r in
                                HStack {
                                    Text(SpeedTestTab.df.string(from: r.date)).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(r.down.map { String(format: "%.1f", $0) } ?? "—").frame(width: 62, alignment: .trailing)
                                    Text(r.up.map { String(format: "%.1f", $0) } ?? "—").frame(width: 62, alignment: .trailing)
                                    Text(r.ping.map { String(format: "%.0f", $0) } ?? "—").frame(width: 48, alignment: .trailing)
                                }
                                .font(.system(.caption, design: .monospaced))
                            }
                        }
                    }
                    .frame(height: min(CGFloat(tester.history.count) * 18, 130))
                }
            }

            HStack {
                Text("Auto test").font(.callout).foregroundColor(.secondary)
                Picker("", selection: $tester.autoHours) {
                    Text("Off").tag(0)
                    Text("Every hour").tag(1)
                    Text("Every 3 h").tag(3)
                    Text("Every 6 h").tag(6)
                    Text("Every 12 h").tag(12)
                }
                .labelsHidden()
                .frame(width: 110)
                Spacer()
                Button("Export CSV") { tester.exportCSV() }.disabled(tester.history.isEmpty)
            }
            Text("Each test uses about 33 MB of data. Results are saved so you can show your ISP the proof.")
                .font(.caption2).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SettingsTab: View {
    @ObservedObject var m: NetMonitor
    @ObservedObject var apps: AppUsageMonitor
    @ObservedObject var updater: Updater
    @ObservedObject var tester: SpeedTester
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Menu bar display").font(.caption).foregroundColor(.secondary)
            Picker("", selection: $m.displayMode) {
                Text("Two lines ↑↓").tag(0)
                Text("Download only").tag(1)
                Text("One line").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Group {
                Toggle("Show in Mbps (bits)", isOn: $m.unitBits)
                Toggle("Color by speed", isOn: $m.colorize)
                Toggle("Track usage per app", isOn: $apps.enabled)
                Toggle("Notify when connection drops/returns", isOn: $m.notifyOn)
                Toggle("Launch at login", isOn: $m.launchAtLogin)
                Toggle("Install updates automatically", isOn: $updater.autoInstall)
            }
            Divider()
            HStack {
                Button("Reset usage stats") { m.resetToday(); apps.reset() }
                Button("Clear test history") { tester.clear() }.disabled(tester.history.isEmpty)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

// MARK: - Popover

struct PopoverView: View {
    @ObservedObject var m: NetMonitor
    @ObservedObject var apps: AppUsageMonitor
    @ObservedObject var tester: SpeedTester
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable().frame(width: 22, height: 22)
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

            Picker("", selection: $m.tab) {
                Text("Overview").tag(0)
                Text("Apps").tag(1)
                Text("Speed Test").tag(2)
                Text("Settings").tag(3)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch m.tab {
                case 1: AppsTab(m: m, apps: apps)
                case 2: SpeedTestTab(m: m, tester: tester)
                case 3: SettingsTab(m: m, apps: apps, updater: updater, tester: tester)
                default: OverviewTab(m: m)
                }
            }

            Divider()
            HStack(spacing: 10) {
                Text(updater.status.isEmpty ? "v\(updater.currentVersion)" : updater.status)
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                Spacer()
                Button("Check for Updates") { updater.check(manual: true) }
                    .buttonStyle(.link).font(.caption).disabled(updater.working)
                Button("GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/\(Updater.repo)")!) }
                    .buttonStyle(.link).font(.caption)
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}
