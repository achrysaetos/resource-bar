import AppKit
import ServiceManagement

@MainActor
final class Monitor {
    private(set) var cpu: CPUUsage?
    private(set) var memory: MemoryUsage?
    private(set) var pressure: MemoryPressure?
    private(set) var disk: DiskUsage?
    private(set) var cpuAlarm = LevelAlarm(
        warning: Hysteresis(enterAbove: 0.50, exitBelow: 0.40),
        critical: Hysteresis(enterAbove: 0.85, exitBelow: 0.75)
    )
    private var lastTicks: CPUTicks?

    var meters: [Meter] {
        [
            Meter("CPU", fraction: cpu?.total, severity: cpuAlarm.severity),
            Meter("RAM", fraction: memory?.fraction, severity: pressure?.severity ?? .calm),
            Meter("SSD", fraction: disk?.fraction, severity: disk?.severity ?? .calm),
        ]
    }

    func start(onSample: @escaping @MainActor () -> Void) {
        Task {
            var second = 0
            while !Task.isCancelled {
                if second % 60 == 0 { disk = Kernel.diskUsage() ?? disk }
                sample()
                onSample()
                second += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func sample() {
        if let ticks = Kernel.cpuTicks() {
            if let lastTicks {
                let usage = CPUUsage(from: lastTicks, to: ticks)
                cpu = usage
                cpuAlarm.record(usage.total)
            }
            lastTicks = ticks
        }
        memory = Kernel.memoryUsage() ?? memory
        pressure = Kernel.memoryPressure() ?? pressure
    }
}

// Built with AppKit rather than SwiftUI's MenuBarExtra: MenuBarExtra replaces every menu
// item when its content changes, which drops the hover highlight in an open menu. Here the
// items are created once and only their titles change, so the menu updates live while open.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let monitor = Monitor()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let cpuAlert = NSMenuItem()
    private let pressureAlert = NSMenuItem()
    private let diskAlert = NSMenuItem()
    private let alertSeparator = NSMenuItem.separator()
    private let cpuItem = NSMenuItem()
    private let ramItem = NSMenuItem()
    private let ssdItem = NSMenuItem()
    private let launchAtLoginItem = NSMenuItem(title: "Open at Login", action: nil, keyEquivalent: "")
    private var shownMeters: [Meter] = []

    override init() {
        super.init()
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        launchAtLoginItem.target = self
        let quitItem = NSMenuItem(title: "Quit Resource Bar", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self

        let menu = NSMenu()
        menu.delegate = self
        for item in [
            cpuAlert, pressureAlert, diskAlert, alertSeparator,
            cpuItem, ramItem, ssdItem, .separator(),
            launchAtLoginItem,
            quitItem,
        ] {
            menu.addItem(item)
        }
        statusItem.menu = menu

        refresh()
        monitor.start { [weak self] in self?.refresh() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleLaunchAtLogin() {
        // The checkmark is re-read from SMAppService each time the menu opens, so a failure here shows there.
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        } else {
            try? SMAppService.mainApp.register()
        }
    }

    // A custom action instead of NSApplication.terminate(_:): macOS 26 adds a symbol to menu items
    // whose action it recognizes as Quit.
    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func refresh() {
        let meters = monitor.meters
        if meters != shownMeters {
            shownMeters = meters
            statusItem.button?.image = Self.icon(for: meters)
        }

        let cpuAlertText: String? = switch monitor.cpuAlarm.severity {
        case .calm: nil
        case .warning: "⚠︎ CPU usage is high"
        case .critical: "⚠︎ CPU usage is very high"
        }
        show(cpuAlert, cpuAlertText)
        show(pressureAlert, monitor.pressure.flatMap { $0 == .normal ? nil : "⚠︎ Memory pressure is \($0)" })
        show(diskAlert, monitor.disk.flatMap {
            $0.severity == .calm ? nil : "⚠︎ SSD is \(percent($0.fraction)) full (\(storage($0.available)) free)"
        })
        let noAlerts = cpuAlert.isHidden && pressureAlert.isHidden && diskAlert.isHidden
        if alertSeparator.isHidden != noAlerts { alertSeparator.isHidden = noAlerts }

        show(cpuItem, monitor.cpu.map {
            "CPU \(percent($0.total)) (user \(percent($0.user)), system \(percent($0.system)))"
        })
        show(ramItem, monitor.memory.map {
            "RAM \(percent($0.fraction)) (\(bytes($0.used)) used, \(bytes($0.swapUsed)) swap)"
        })
        show(ssdItem, monitor.disk.map {
            "SSD \(percent($0.fraction)) (\(storage($0.used)) of \(storage($0.total)) used)"
        })
    }

    // Touches the item only when something changed, so an open menu redraws only what moved.
    private func show(_ item: NSMenuItem, _ title: String?) {
        if item.isHidden != (title == nil) { item.isHidden = title == nil }
        if let title, item.title != title { item.title = title }
    }

    // One bar per meter: a 15% track with the level filled at 60%, or solid yellow or red when that
    // resource needs attention. All calm is a template image so it matches the menu bar like any
    // system icon; otherwise colors resolve at draw time so the calm bars follow light or dark.
    private static func icon(for meters: [Meter]) -> NSImage {
        let allCalm = meters.allSatisfy { $0.severity == .calm }
        let base: NSColor = allCalm ? .black : .labelColor
        let image = NSImage(size: NSSize(width: 14, height: 16), flipped: false) { _ in
            for (index, meter) in meters.enumerated() {
                let track = NSRect(x: CGFloat(index) * 5.5, y: 1, width: 3, height: 14)
                base.withAlphaComponent(0.15).setFill()
                NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()

                let fill: NSColor = switch meter.severity {
                case .calm: base.withAlphaComponent(0.6)
                case .warning: .systemYellow
                case .critical: .systemRed
                }
                fill.setFill()
                var level = track
                level.size.height = track.height * meter.fraction
                let radius = min(1.5, level.height / 2)
                NSBezierPath(roundedRect: level, xRadius: radius, yRadius: radius).fill()
            }
            return true
        }
        image.isTemplate = allCalm
        // States only: levels are rounded to pixels here, and the exact numbers are in the menu.
        image.accessibilityDescription = "Resource Bar: " + meters.map { meter in
            let state = switch meter.severity {
            case .calm: "normal"
            case .warning: "warning"
            case .critical: "critical"
            }
            return "\(meter.name) \(state)"
        }.joined(separator: ", ")
        return image
    }
}

// Rounds down so a shown percentage never reaches a threshold the color hasn't (94.9% shows 94%).
private func percent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
}

private func bytes(_ count: UInt64) -> String {
    Int64(count).formatted(.byteCount(style: .memory, spellsOutZero: false))
}

// Decimal gigabytes, matching Finder and the drive's advertised size.
private func storage(_ count: Int64) -> String {
    "\((Double(count) / 1e9).formatted(.number.precision(.fractionLength(2)))) GB"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusMenu = StatusMenu()
    }
}

@main
@MainActor
enum ResourceBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
