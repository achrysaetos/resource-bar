import Testing
@testable import ResourceBar

private func threshold() -> SustainedThreshold {
    SustainedThreshold(enterAbove: 0.85, exitBelow: 0.70, samplesToEnter: 3, samplesToExit: 2)
}

@Test func sustainedLoadActivatesOnlyAfterEnoughConsecutiveSamples() {
    var t = threshold()
    t.record(0.9); t.record(0.9)
    #expect(!t.isActive)
    t.record(0.9)
    #expect(t.isActive)
}

@Test func briefSpikesNeverActivate() {
    var t = threshold()
    for value in [0.9, 0.9, 0.5, 0.9, 0.9, 0.5, 0.9, 0.9] { t.record(value) }
    #expect(!t.isActive)
}

@Test func activeStateHoldsBetweenExitAndEnterThresholds() {
    var t = threshold()
    for _ in 0..<3 { t.record(0.9) }
    for _ in 0..<10 { t.record(0.75) }
    #expect(t.isActive)
}

@Test func activeStateClearsAfterSustainedDrop() {
    var t = threshold()
    for _ in 0..<3 { t.record(0.9) }
    t.record(0.5); t.record(0.9); t.record(0.5)
    #expect(t.isActive)
    t.record(0.5)
    #expect(!t.isActive)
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

@Test func diskSeverityFollowsFreeSpaceThresholds() {
    let gb: Int64 = 1_000_000_000
    #expect(DiskUsage(available: 50 * gb, total: 245 * gb).severity == .calm)
    #expect(DiskUsage(available: 10 * gb, total: 245 * gb).severity == .calm)
    #expect(DiskUsage(available: 9 * gb, total: 245 * gb).severity == .warning)
    #expect(DiskUsage(available: 4 * gb, total: 245 * gb).severity == .critical)
}

@Test func liveDiskUsageIsReadable() throws {
    let disk = try #require(Kernel.diskUsage())
    #expect(disk.available > 0)
    #expect(disk.used > 0)
    #expect(disk.fraction < 1)
}
