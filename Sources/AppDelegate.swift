import Cocoa
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var monitor: NetMonitor!
    var apps: AppUsageMonitor!
    var tester: SpeedTester!
    var updater: Updater!

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor = NetMonitor()
        apps = AppUsageMonitor()
        tester = SpeedTester()
        updater = Updater()
        tester.currentPing = { [weak self] in self?.monitor.ping }

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-screenshots"), i + 1 < args.count {
            ScreenshotRenderer.run(outputDir: args[i + 1], delegate: self)
            NSApp.terminate(nil)
            return
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let host = NSHostingController(rootView: makePopover())
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        monitor.onTick = { [weak self] in self?.render() }
        monitor.start()
        apps.start()
        tester.start()
        updater.start()
        render()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        if UserDefaults.standard.bool(forKey: "justUpdated") {
            UserDefaults.standard.set(false, forKey: "justUpdated")
            notify("NetSpeed Pro updated ✅", "Now running version \(updater.currentVersion).")
        }
    }

    func makePopover() -> PopoverView {
        PopoverView(m: monitor, apps: apps, tester: tester, updater: updater)
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.save()
        apps?.save()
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
        let mode = monitor.displayMode
        let bits = monitor.unitBits
        let colorize = monitor.colorize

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
