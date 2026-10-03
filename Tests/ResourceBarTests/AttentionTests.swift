import Testing
@testable import ResourceBar

@Test func hysteresisTurnsOnAboveEnterAndOffBelowExit() {
    var h = Hysteresis(enterAbove: 0.50, exitBelow: 0.40)
    h.record(0.50)
    #expect(!h.isActive)
    h.record(0.51)
    #expect(h.isActive)
    h.record(0.45)
    #expect(h.isActive)
    h.record(0.40)
    #expect(h.isActive)
    h.record(0.39)
    #expect(!h.isActive)
    h.record(0.45)
    #expect(!h.isActive)
}

@Test func kernelPressureLevelsMapToSeverity() {
    #expect(MemoryPressure(kernelLevel: 1)?.severity == .calm)
    #expect(MemoryPressure(kernelLevel: 2)?.severity == .warning)
    #expect(MemoryPressure(kernelLevel: 4)?.severity == .critical)
    #expect(MemoryPressure(kernelLevel: 3) == nil)
}

@Test func liveMemoryPressureIsReadable() {
    #expect(Kernel.memoryPressure() != nil)
}

@Test func diskSeverityFollowsPercentUsedThresholds() {
    #expect(DiskUsage(available: 50, total: 100).severity == .calm)
    #expect(DiskUsage(available: 11, total: 100).severity == .calm)
    #expect(DiskUsage(available: 10, total: 100).severity == .warning)
    #expect(DiskUsage(available: 6, total: 100).severity == .warning)
    #expect(DiskUsage(available: 5, total: 100).severity == .critical)
}

@Test func liveDiskUsageIsReadable() throws {
    let disk = try #require(Kernel.diskUsage())
    #expect(disk.available > 0)
    #expect(disk.used > 0)
    #expect(disk.fraction < 1)
}

@Test func meterLevelRoundsToPixelStepsAndClamps() {
    #expect(Meter("CPU", fraction: 0.5, severity: .calm).level == 14)
    #expect(Meter("CPU", fraction: 0.51, severity: .calm) == Meter("CPU", fraction: 0.505, severity: .calm))
    #expect(Meter("CPU", fraction: 1.4, severity: .calm).level == Meter.steps)
    #expect(Meter("CPU", fraction: nil, severity: .calm).level == 0)
}

@Test func meterTreatsNonFiniteFractionsAsEmpty() {
    #expect(Meter("SSD", fraction: .nan, severity: .calm).level == 0)
    #expect(Meter("SSD", fraction: .infinity, severity: .calm).level == 0)
}

@Test func levelAlarmEscalatesAndRecoversThroughWarning() {
    var alarm = LevelAlarm(
        warning: Hysteresis(enterAbove: 0.50, exitBelow: 0.40),
        critical: Hysteresis(enterAbove: 0.85, exitBelow: 0.75)
    )
    alarm.record(0.6)
    #expect(alarm.severity == .warning)
    alarm.record(0.9)
    #expect(alarm.severity == .critical)
    alarm.record(0.8)
    #expect(alarm.severity == .critical)
    alarm.record(0.6)
    #expect(alarm.severity == .warning)
    alarm.record(0.45)
    #expect(alarm.severity == .warning)
    alarm.record(0.2)
    #expect(alarm.severity == .calm)
}
