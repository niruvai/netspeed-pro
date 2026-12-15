import Cocoa
import UniformTypeIdentifiers

struct SpeedTestRecord: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var down: Double?   // Mbps
    var up: Double?     // Mbps
    var ping: Double?   // ms
}

final class SpeedTester: ObservableObject {
    @Published var testing = false
    @Published var status = ""
    @Published var history: [SpeedTestRecord] = []
    @Published var autoHours: Int = UserDefaults.standard.integer(forKey: "autoTestHours") {
        didSet { UserDefaults.standard.set(autoHours, forKey: "autoTestHours") }
    }
    var currentPing: () -> Double? = { nil }
    var demoMode = false

    var latest: SpeedTestRecord? { history.first }

    func start() {
        if let data = UserDefaults.standard.data(forKey: "speedHistory"),
           let h = try? JSONDecoder().decode([SpeedTestRecord].self, from: data) {
            history = h
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.checkAuto() }
        RunLoop.main.add(t, forMode: .common)
    }

    private func checkAuto() {
        guard autoHours > 0, !testing else { return }
        let lastDate = history.first?.date ?? .distantPast
        if Date().timeIntervalSince(lastDate) >= Double(autoHours) * 3600 { run() }
    }

    private func save() {
        guard !demoMode else { return }
        if let data = try? JSONEncoder().encode(Array(history.prefix(500))) {
            UserDefaults.standard.set(data, forKey: "speedHistory")
        }
    }

    func clear() {
        history = []
        save()
    }

    func run() {
        guard !testing else { return }
        testing = true
        status = "Testing download…"
        let pingAtStart = currentPing()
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
            DispatchQueue.main.async { self.status = "Testing upload…" }
            var req = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!)
            req.httpMethod = "POST"
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let body = Data(count: 8_000_000)
            let t1 = Date()
            session.uploadTask(with: req, from: body) { _, _, err2 in
                let dt2 = Date().timeIntervalSince(t1)
                let uMbps: Double? = err2 == nil ? Double(body.count) * 8 / dt2 / 1_000_000 : nil
                DispatchQueue.main.async {
                    self.testing = false
                    if dMbps == nil && uMbps == nil {
                        self.status = "Test failed"
                    } else {
                        self.status = ""
                        self.history.insert(SpeedTestRecord(date: Date(), down: dMbps, up: uMbps, ping: pingAtStart), at: 0)
                        self.save()
                    }
                }
                session.finishTasksAndInvalidate()
            }.resume()
        }.resume()
    }

    func exportCSV() {
        let f = ISO8601DateFormatter()
        var csv = "date,download_mbps,upload_mbps,ping_ms\n"
        for r in history {
            csv += "\(f.string(from: r.date)),\(r.down.map { String(format: "%.2f", $0) } ?? ""),\(r.up.map { String(format: "%.2f", $0) } ?? ""),\(r.ping.map { String(format: "%.0f", $0) } ?? "")\n"
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NetSpeed-Pro-speed-tests.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
