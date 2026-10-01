import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class Monitor {
    private(set) var cpu: CPUUsage?
    private(set) var memory: MemoryUsage?
    private var lastTicks: CPUTicks?

    init() {
        Task {
            while !Task.isCancelled {
                sample()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func sample() {
        if let ticks = Kernel.cpuTicks() {
            if let lastTicks { cpu = CPUUsage(from: lastTicks, to: ticks) }
            lastTicks = ticks
        }
        memory = Kernel.memoryUsage() ?? memory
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
            if let cpu = monitor.cpu {
                Text("CPU \(percent(cpu.total))  (user \(percent(cpu.user)), system \(percent(cpu.system)))")
            }
            if let memory = monitor.memory {
                Text("Memory \(bytes(memory.used)) of \(bytes(memory.total))")
            }
            Divider()
            Button("Quit Resource Bar") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Text("CPU \(monitor.cpu.map { percent($0.total) } ?? "–")  MEM \(monitor.memory.map { percent($0.fraction) } ?? "–")")
                .monospacedDigit()
        }
    }

    private func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    private func bytes(_ count: UInt64) -> String {
        Int64(count).formatted(.byteCount(style: .memory))
    }
}
