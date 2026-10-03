enum Severity: Equatable {
    case calm, warning, critical
}

// One bar of the menu bar icon. The level is rounded to the bar's pixel resolution, so two
// meters are equal exactly when they draw the same pixels and the icon redraws only on change.
struct Meter: Equatable {
    static let steps = 28 // a 14 pt bar is 28 pixels tall on a Retina display

    var name: String
    var level: Int // 0...steps
    var severity: Severity

    init(_ name: String, fraction: Double?, severity: Severity) {
        self.name = name
        // min/max pass NaN through, and Int(NaN) traps, so non-finite values draw an empty bar.
        let clamped = fraction.map { $0.isFinite ? min(max($0, 0), 1) : 0 } ?? 0
        self.level = Int((clamped * Double(Self.steps)).rounded())
        self.severity = severity
    }

    var fraction: Double { Double(level) / Double(Self.steps) }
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
    static let warningAt = 0.90
    static let criticalAt = 0.95

    // No hysteresis needed: disk is sampled once a minute, so it can flip at most that often.
    var severity: Severity {
        if fraction >= Self.criticalAt { return .critical }
        if fraction >= Self.warningAt { return .warning }
        return .calm
    }
}

// A warning and a critical Hysteresis over the same reading.
struct LevelAlarm {
    private(set) var warning: Hysteresis
    private(set) var critical: Hysteresis

    mutating func record(_ value: Double) {
        warning.record(value)
        critical.record(value)
    }

    var severity: Severity {
        if critical.isActive { return .critical }
        if warning.isActive { return .warning }
        return .calm
    }
}

// Turns on above `enterAbove` and off below `exitBelow`. Between the two lines it keeps its state,
// so a reading hovering at a line doesn't flicker.
struct Hysteresis {
    let enterAbove: Double
    let exitBelow: Double
    private(set) var isActive = false

    init(enterAbove: Double, exitBelow: Double) {
        self.enterAbove = enterAbove
        self.exitBelow = exitBelow
    }

    mutating func record(_ value: Double) {
        if isActive ? value < exitBelow : value > enterAbove { isActive.toggle() }
    }
}
