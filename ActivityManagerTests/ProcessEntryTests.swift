import Testing
@testable import ActivityManager

@Suite("ProcessEntry")
struct ProcessEntryTests {
    @Test func formattedCPUShowsDashBelowThreshold() {
        let entry = makeEntry(cpu: 0.05)
        #expect(entry.formattedCPU == "\u{2014}")
    }

    @Test func formattedCPUShowsOneDecimalForNormalValues() {
        let entry = makeEntry(cpu: 45.3)
        #expect(entry.formattedCPU == "45.3%")
    }

    @Test func formattedCPUShowsNoDecimalAbove100() {
        let entry = makeEntry(cpu: 234.7)
        #expect(entry.formattedCPU == "235%")
    }

    @Test func memoryMBCalculation() {
        let entry = makeEntry(memoryBytes: 104_857_600)
        #expect(entry.memoryMB == 100.0)
    }

    @Test func formattedMemoryDecimal() {
        let entry = makeEntry(memoryBytes: 2_500_000_000)
        #expect(entry.formattedMemory(binary: false) == "2.5 GB")
    }

    @Test func formattedMemoryBinary() {
        let entry = makeEntry(memoryBytes: 2_147_483_648)
        #expect(entry.formattedMemory(binary: true) == "2.0 GiB")
    }

    @Test func identityUsesCompositeKey() {
        let a = ProcessEntry.Identity(pid: 123, startTime: 1000)
        let b = ProcessEntry.Identity(pid: 123, startTime: 2000)
        #expect(a != b)
    }

    private func makeEntry(
        pid: pid_t = 1,
        cpu: Double = 0,
        memoryBytes: UInt64 = 0
    ) -> ProcessEntry {
        ProcessEntry(
            id: .init(pid: pid, startTime: 0),
            parentID: 0,
            name: "test",
            path: "/usr/bin/test",
            cpuUsage: cpu,
            memoryBytes: memoryBytes,
            threadCount: 1,
            architecture: "arm64",
            userName: "root"
        )
    }
}
