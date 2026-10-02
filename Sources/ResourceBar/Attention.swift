enum Severity: Int, Comparable {
    case calm, warning, critical

    static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
}

enum MemoryPressure: Equatable {
    case normal, warning, critical

    init?(kernelLevel: Int32) {
        switch kernelLevel {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: return nil
        }
    }

    var severity: Severity {
        switch self {
        case .normal: .calm
        case .warning: .warning
        case .critical: .critical
        }
    }
}

extension DiskUsage {
    static let warningBelow: Int64 = 10_000_000_000
    static let criticalBelow: Int64 = 5_000_000_000

    var severity: Severity {
        if available < Self.criticalBelow { return .critical }
        if available < Self.warningBelow { return .warning }
        return .calm
    }
}

// Starts after `samplesToEnter` consecutive readings above `enterAbove` and stops after
// `samplesToExit` consecutive readings below `exitBelow`, so spikes and dips don't flip it.
struct SustainedThreshold {
    let enterAbove: Double
    let exitBelow: Double
    let samplesToEnter: Int
    let samplesToExit: Int
    private(set) var isActive = false
    private var streak = 0

    init(enterAbove: Double, exitBelow: Double, samplesToEnter: Int, samplesToExit: Int) {
        self.enterAbove = enterAbove
        self.exitBelow = exitBelow
        self.samplesToEnter = samplesToEnter
        self.samplesToExit = samplesToExit
    }

    mutating func record(_ value: Double) {
        let pushesTowardFlip = isActive ? value < exitBelow : value > enterAbove
        streak = pushesTowardFlip ? streak + 1 : 0
        if streak >= (isActive ? samplesToExit : samplesToEnter) {
            isActive.toggle()
            streak = 0
        }
    }
}
