import Darwin
import Foundation

struct CPUTicks: Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

struct CPUUsage: Equatable {
    var user: Double
    var system: Double
    var total: Double { user + system }

    // Tick counters are 32-bit and wrap, so deltas use wrapping subtraction.
    init(from old: CPUTicks, to new: CPUTicks) {
        let user = Double(new.user &- old.user) + Double(new.nice &- old.nice)
        let system = Double(new.system &- old.system)
        let all = user + system + Double(new.idle &- old.idle)
        self.user = all > 0 ? user / all : 0
        self.system = all > 0 ? system / all : 0
    }
}

struct MemoryUsage: Equatable {
    var used: UInt64
    var total: UInt64
    var swapUsed: UInt64
    var fraction: Double { Double(used) / Double(total) }
}

struct DiskUsage: Equatable {
    var available: Int64
    var total: Int64
    var used: Int64 { total - available }
    var fraction: Double { Double(used) / Double(total) }
}

enum Kernel {
    // mach_host_self() adds a port reference on every call, so take one and reuse it.
    private static let host = mach_host_self()
    private static let pageSize: UInt64 = {
        var size: vm_size_t = 0
        host_page_size(host, &size)
        return UInt64(size)
    }()

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        guard read(&info, flavor: HOST_CPU_LOAD_INFO, using: host_statistics) else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(
            user: t.0, // CPU_STATE_USER
            system: t.1, // CPU_STATE_SYSTEM
            idle: t.2, // CPU_STATE_IDLE
            nice: t.3 // CPU_STATE_NICE
        )
    }

    // Matches Activity Monitor's "Memory Used": app memory + wired + compressed.
    static func memoryUsage() -> MemoryUsage? {
        var stats = vm_statistics64()
        guard read(&stats, flavor: HOST_VM_INFO64, using: host_statistics64) else { return nil }
        let internalPages = UInt64(stats.internal_page_count)
        let purgeablePages = UInt64(stats.purgeable_count)
        // Fields are not read atomically; an underflow here would trap and quit the app.
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        let usedPages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 else { return nil }

        return MemoryUsage(
            used: usedPages * pageSize,
            total: ProcessInfo.processInfo.physicalMemory,
            swapUsed: swap.xsu_used
        )
    }

    static func memoryPressure() -> MemoryPressure? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return MemoryPressure(kernelLevel: level)
    }

    // Counts purgeable space as available, like Finder. Takes ~7 ms, so sample it sparingly.
    static func diskUsage() -> DiskUsage? {
        // A fresh URL each call: URL instances cache resource values.
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        guard let available = values?.volumeAvailableCapacityForImportantUsage,
              let total = values?.volumeTotalCapacity else { return nil }
        return DiskUsage(available: available, total: Int64(total))
    }

    private static func read<T>(
        _ value: inout T,
        flavor: Int32,
        using call: (host_t, Int32, host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t
    ) -> Bool {
        var count = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &value) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                call(host, flavor, $0, &count)
            }
        }
        return result == KERN_SUCCESS
    }
}
