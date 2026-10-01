import Testing
@testable import ResourceBar

@Test func cpuUsageSplitsTicksBetweenUserSystemAndIdle() {
    let old = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
    let new = CPUTicks(user: 130, system: 70, idle: 840, nice: 60)
    let usage = CPUUsage(from: old, to: new)
    #expect(usage.user == 0.4)
    #expect(usage.system == 0.2)
    #expect(usage.total == 0.6000000000000001)
}

@Test func cpuUsageSurvivesCounterWraparound() {
    let old = CPUTicks(user: .max - 9, system: 0, idle: 0, nice: 0)
    let new = CPUTicks(user: 10, system: 0, idle: 20, nice: 0)
    let usage = CPUUsage(from: old, to: new)
    #expect(usage.user == 0.5)
}

@Test func cpuUsageIsZeroWhenNoTicksElapsed() {
    let ticks = CPUTicks(user: 1, system: 1, idle: 1, nice: 1)
    #expect(CPUUsage(from: ticks, to: ticks).total == 0)
}

@Test func kernelReportsPlausibleLiveValues() throws {
    let memory = try #require(Kernel.memoryUsage())
    #expect(memory.used > 0)
    #expect(memory.used < memory.total)
    let first = try #require(Kernel.cpuTicks())
    let second = try #require(Kernel.cpuTicks())
    #expect(second.idle >= first.idle)
}
