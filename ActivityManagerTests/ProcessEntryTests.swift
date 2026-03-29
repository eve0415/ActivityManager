import Testing
@testable import ActivityManager

@Suite("ProcessEntry")
struct ProcessEntryTests {
    @Test func formattedCPUShowsDashForNil() {
        let entry = makeEntry(cpu: nil)
        #expect(entry.formattedCPU.text == "\u{2014}")
        #expect(entry.formattedCPU.isAvailable == false)
    }

    @Test func formattedCPUShowsZeroForIdleProcess() {
        let entry = makeEntry(cpu: 0.0)
        #expect(entry.formattedCPU.text == "0.0%")
        #expect(entry.formattedCPU.isAvailable == true)
    }

    @Test func formattedCPUShowsOneDecimalForNormalValues() {
        let entry = makeEntry(cpu: 45.3)
        #expect(entry.formattedCPU.text == "45.3%")
        #expect(entry.formattedCPU.isAvailable == true)
    }

    @Test func formattedCPUShowsNoDecimalAbove100() {
        let entry = makeEntry(cpu: 234.7)
        #expect(entry.formattedCPU.text == "235%")
        #expect(entry.formattedCPU.isAvailable == true)
    }

    @Test func formattedMemoryShowsDashForNil() {
        let entry = makeEntry(memoryBytes: nil)
        #expect(entry.formattedMemory.text == "\u{2014}")
        #expect(entry.formattedMemory.isAvailable == false)
    }

    @Test func formattedMemoryShowsValueWhenAvailable() {
        let entry = makeEntry(memoryBytes: 2_500_000_000)
        #expect(entry.formattedMemory(binary: false).text == "2.5 GB")
        #expect(entry.formattedMemory(binary: false).isAvailable == true)
    }

    @Test func formattedMemoryBinary() {
        let entry = makeEntry(memoryBytes: 2_147_483_648)
        #expect(entry.formattedMemory(binary: true).text == "2.0 GiB")
    }

    @Test func memoryMBCalculation() {
        let entry = makeEntry(memoryBytes: 104_857_600)
        #expect(entry.memoryMB == 100.0)
    }

    @Test func memoryMBDefaultsToZeroForNil() {
        let entry = makeEntry(memoryBytes: nil)
        #expect(entry.memoryMB == 0.0)
    }

    @Test func identityUsesCompositeKey() {
        let a = ProcessEntry.Identity(pid: 123, startTime: 1000)
        let b = ProcessEntry.Identity(pid: 123, startTime: 2000)
        #expect(a != b)
    }

    @Test func formatThreadsShowsDashForNil() {
        let result = formatThreads(nil)
        #expect(result.text == "\u{2014}")
        #expect(result.isAvailable == false)
    }

    @Test func formatThreadsShowsValueWhenAvailable() {
        let result = formatThreads(5)
        #expect(result.text == "5")
        #expect(result.isAvailable == true)
    }

    private func makeEntry(
        pid: pid_t = 1,
        cpu: Double? = 0,
        memoryBytes: UInt64? = 0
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
            userName: "root",
            diskBytesRead: nil,
            diskBytesWritten: nil
        )
    }
}
