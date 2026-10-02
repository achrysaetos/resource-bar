import AppKit
import ServiceManagement

@MainActor
final class Monitor {
    static let cpuAlertAbove = 0.85

    private(set) var cpu: CPUUsage?
    private(set) var memory: MemoryUsage?
    private(set) var pressure: MemoryPressure?
    private(set) var disk: DiskUsage?
    private(set) var cpuLoad = SustainedThreshold(
        enterAbove: Monitor.cpuAlertAbove, exitBelow: 0.70, samplesToEnter: 30, samplesToExit: 10
    )
    private var lastTicks: CPUTicks?

    var severity: Severity {
        max(
            pressure?.severity ?? .calm,
            disk?.severity ?? .calm,
            cpuLoad.isActive ? .warning : .calm
        )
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
                cpuLoad.record(usage.total)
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
    private var shownSeverity: Severity?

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
        if monitor.severity != shownSeverity {
            shownSeverity = monitor.severity
            statusItem.button?.image = Self.icon(for: monitor.severity)
        }

        show(cpuAlert, monitor.cpuLoad.isActive ? "⚠︎ CPU has stayed above \(percent(Monitor.cpuAlertAbove))" : nil)
        show(pressureAlert, monitor.pressure.flatMap { $0 == .normal ? nil : "⚠︎ Memory pressure is \($0)" })
        show(diskAlert, monitor.disk.flatMap { $0.severity == .calm ? nil : "⚠︎ SSD has only \(storage($0.available)) free" })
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

    private static func icon(for severity: Severity) -> NSImage {
        let (symbol, color): (String, NSColor?) = switch severity {
        case .calm: ("gauge.with.dots.needle.33percent", nil)
        case .warning: ("gauge.with.dots.needle.67percent", .systemOrange)
        case .critical: ("gauge.with.dots.needle.100percent", .systemRed)
        }
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Resource Bar")!
        guard let color else {
            base.isTemplate = true
            return base
        }
        let tinted = base.withSymbolConfiguration(.init(paletteColors: [color]))!
        tinted.isTemplate = false
        return tinted
    }
}

private func percent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)))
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
