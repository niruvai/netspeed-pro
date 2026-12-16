import Cocoa

struct AppUsage: Identifiable {
    let id: String      // grouping key (app bundle path or process name)
    var name: String
    var iconPath: String?
    var down: Double    // bytes/s (live) or bytes (today)
    var up: Double
    var total: Double { down + up }
}

/// Tracks network usage per app using macOS's built-in `nettop`.
final class AppUsageMonitor: ObservableObject {
    @Published var live: [AppUsage] = []
    @Published var today: [AppUsage] = []
    @Published var enabled: Bool = (UserDefaults.standard.object(forKey: "perAppEnabled") as? Bool) ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "perAppEnabled")
            if !enabled { live = [] }
        }
    }

    var demoMode = false
    private var todayTotals: [String: (name: String, iconPath: String?, down: Double, up: Double)] = [:]
    private var pidCache: [Int32: (key: String, name: String, iconPath: String?)] = [:]
    private var applyCount = 0
    private let interval: Double = 2
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        loadToday()
        let t = Thread { [weak self] in
            while true {
                guard let self = self else { return }
                if !((UserDefaults.standard.object(forKey: "perAppEnabled") as? Bool) ?? true) {
                    Thread.sleep(forTimeInterval: 3)
                    continue
                }
                let out = runCommand("/usr/bin/nettop", ["-P", "-d", "-L", "2", "-s", "\(Int(self.interval))", "-J", "bytes_in,bytes_out", "-x"], timeout: self.interval * 2 + 8)
                let rows = self.parse(out)
                let resolved = rows.map { row -> (String, String, String?, Double, Double) in
                    let info = self.resolve(pid: row.pid, raw: row.name)
                    return (info.key, info.name, info.iconPath, row.down, row.up)
                }
                DispatchQueue.main.async { self.apply(resolved) }
                Thread.sleep(forTimeInterval: 1)
            }
        }
        t.qualityOfService = .utility
        t.start()
    }

    /// Parses the last (delta) block of `nettop -P -d -L 2 -J bytes_in,bytes_out -x`.
    private func parse(_ out: String) -> [(name: String, pid: Int32, down: Double, up: Double)] {
        let lines = out.split(separator: "\n", omittingEmptySubsequences: true)
        guard let lastHeader = lines.lastIndex(where: { $0.hasPrefix(",bytes_in") }) else { return [] }
        var rows: [(String, Int32, Double, Double)] = []
        for line in lines[(lastHeader + 1)...] {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            let field = String(parts[0])
            let bin = Double(parts[1]) ?? 0
            let bout = Double(parts[2]) ?? 0
            if bin + bout <= 0 { continue }
            var name = field
            var pid: Int32 = 0
            if let dot = field.lastIndex(of: "."), let p = Int32(field[field.index(after: dot)...]) {
                name = String(field[..<dot])
                pid = p
            }
            rows.append((name, pid, bin, bout))
        }
        return rows
    }

    private func resolve(pid: Int32, raw: String) -> (key: String, name: String, iconPath: String?) {
        if pidCache.count > 2000 { pidCache.removeAll() }
        if let c = pidCache[pid], pid != 0 { return c }
        var result = (key: raw, name: raw.trimmingCharacters(in: .whitespaces), iconPath: String?.none)
        if pid > 0 {
            var buf = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
                let path = String(cString: buf)
                if let r = path.range(of: ".app/") {
                    let appPath = String(path[..<r.lowerBound]) + ".app"
                    var display = FileManager.default.displayName(atPath: appPath)
                    if display.hasSuffix(".app") { display = String(display.dropLast(4)) }
                    result = (appPath, display, appPath)
                } else {
                    let exe = (path as NSString).lastPathComponent
                    result = (path, exe, nil)
                }
            }
        }
        if pid != 0 { pidCache[pid] = result }
        return result
    }

    private func apply(_ rows: [(String, String, String?, Double, Double)]) {
        var liveDict: [String: AppUsage] = [:]
        for (key, name, icon, d, u) in rows {
            var e = liveDict[key] ?? AppUsage(id: key, name: name, iconPath: icon, down: 0, up: 0)
            e.down += d / interval
            e.up += u / interval
            liveDict[key] = e
            var t = todayTotals[key] ?? (name: name, iconPath: icon, down: 0.0, up: 0.0)
            t.down += d; t.up += u
            todayTotals[key] = t
        }
        if !enabled { return }
        live = liveDict.values.sorted { $0.total > $1.total }.prefix(12).map { $0 }
        refreshToday()
        applyCount += 1
        if applyCount % 10 == 0 { save() }
    }

    private func refreshToday() {
        if UserDefaults.standard.string(forKey: "appUsageDay") != dayKey() && !demoMode {
            todayTotals = [:]
            UserDefaults.standard.set(dayKey(), forKey: "appUsageDay")
        }
        today = todayTotals.map { AppUsage(id: $0.key, name: $0.value.name, iconPath: $0.value.iconPath, down: $0.value.down, up: $0.value.up) }
            .sorted { $0.total > $1.total }.prefix(15).map { $0 }
    }

    private func loadToday() {
        let d = UserDefaults.standard
        guard d.string(forKey: "appUsageDay") == dayKey(),
              let raw = d.dictionary(forKey: "appUsage") as? [String: [String: Any]] else {
            d.set(dayKey(), forKey: "appUsageDay")
            return
        }
        for (k, v) in raw {
            todayTotals[k] = ((v["name"] as? String) ?? k, v["icon"] as? String,
                              (v["down"] as? Double) ?? 0, (v["up"] as? Double) ?? 0)
        }
        refreshToday()
    }

    func save() {
        guard !demoMode else { return }
        var raw: [String: [String: Any]] = [:]
        for (k, v) in todayTotals {
            var e: [String: Any] = ["name": v.name, "down": v.down, "up": v.up]
            if let i = v.iconPath { e["icon"] = i }
            raw[k] = e
        }
        UserDefaults.standard.set(raw, forKey: "appUsage")
        UserDefaults.standard.set(dayKey(), forKey: "appUsageDay")
    }

    func reset() {
        todayTotals = [:]
        today = []
        save()
    }

    /// Demo data for README screenshots.
    func loadDemo(live l: [AppUsage], today t: [AppUsage]) {
        demoMode = true
        live = l
        today = t
    }
}
