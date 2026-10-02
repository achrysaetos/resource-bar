import AppKit
import Observation
import ServiceManagement
import SwiftUI

@MainActor @Observable
final class Monitor {
    private(set) var cpu: CPUUsage?
    private(set) var memory: MemoryUsage?
    private(set) var pressure: MemoryPressure?
    private(set) var disk: DiskUsage?
    private(set) var cpuLoad = SustainedThreshold(enterAbove: 0.85, exitBelow: 0.70, samplesToEnter: 30, samplesToExit: 10)
    // Written only on change so the menu bar icon redraws only when the alert level moves.
    private(set) var severity = Severity.calm
    private var lastTicks: CPUTicks?

    init() {
        Task {
            var second = 0
            while !Task.isCancelled {
                if second % 60 == 0 { disk = Kernel.diskUsage() ?? disk }
                sample()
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

        let next = max(
            pressure?.severity ?? .calm,
            disk?.severity ?? .calm,
            cpuLoad.isActive ? .warning : .calm
        )
        if next != severity { severity = next }
    }
}

struct StatusIcon: View {
    let monitor: Monitor

    var body: some View {
        Image(nsImage: Self.image(for: monitor.severity))
    }

    private static func image(for severity: Severity) -> NSImage {
        let (symbol, color): (String, NSColor?) = switch severity {
        case .calm: ("gauge.with.dots.needle.33percent", nil)
        case .warning: ("gauge.with.dots.needle.67percent", .systemOrange)
        case .critical: ("gauge.with.dots.needle.100percent", .systemRed)
        }
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Resource Bar")!
        guard let color else { return base }
        let tinted = base.withSymbolConfiguration(.init(paletteColors: [color]))!
        tinted.isTemplate = false
        return tinted
    }
}

struct StatsMenu: View {
    let monitor: Monitor

    var body: some View {
        ForEach(alerts, id: \.self) { Text($0) }
        if !alerts.isEmpty { Divider() }
        if let cpu = monitor.cpu {
            Text("CPU \(percent(cpu.total)) (user \(percent(cpu.user)), system \(percent(cpu.system)))")
        }
        if let memory = monitor.memory {
            Text("RAM \(percent(memory.fraction)) (\(bytes(memory.used)) used, \(bytes(memory.swapUsed)) swap)")
        }
        if let disk = monitor.disk {
            Text("SSD \(percent(disk.fraction)) (\(storage(disk.used)) of \(storage(disk.total)) used)")
        }
        Divider()
        LaunchAtLoginToggle()
        Button("Quit Resource Bar") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var alerts: [String] {
        var alerts: [String] = []
        if monitor.cpuLoad.isActive {
            alerts.append("⚠︎ CPU has stayed above \(percent(monitor.cpuLoad.enterAbove))")
        }
        if let pressure = monitor.pressure, pressure != .normal {
            alerts.append("⚠︎ Memory pressure is \(pressure)")
        }
        if let disk = monitor.disk, disk.severity != .calm {
            alerts.append("⚠︎ SSD has only \(storage(disk.available)) free")
        }
        return alerts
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
}

struct LaunchAtLoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("Open at Login", isOn: $enabled)
            .onChange(of: enabled) { _, enabled in
                do {
                    if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    self.enabled = SMAppService.mainApp.status == .enabled
                }
            }
    }
}

@main
struct ResourceBarApp: App {
    @State private var monitor = Monitor()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            StatsMenu(monitor: monitor)
        } label: {
            StatusIcon(monitor: monitor)
        }
    }
}
