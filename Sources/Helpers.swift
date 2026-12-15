import Cocoa
import SystemConfiguration
import UserNotifications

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

func dayKey(_ date: Date = Date()) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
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

/// Runs a command and returns its standard output.
func runCommand(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    } catch {
        return ""
    }
}

/// Pings a host once and returns the round-trip time in ms.
func pingOnce(_ host: String, timeout: Int = 2) -> Double? {
    let out = runCommand("/sbin/ping", ["-c", "1", "-t", "\(timeout)", host])
    guard let r = out.range(of: "time=[0-9.]+", options: .regularExpression) else { return nil }
    return Double(String(out[r].dropFirst(5)))
}

func defaultGateway() -> String? {
    let out = runCommand("/sbin/route", ["-n", "get", "default"])
    for line in out.split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("gateway:") {
            return t.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces)
        }
    }
    return nil
}
