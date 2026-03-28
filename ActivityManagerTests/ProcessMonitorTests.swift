import Testing
@testable import ActivityManager

@Suite("ProcessMonitor")
struct ProcessMonitorTests {
    @Test func snapshotReturnsProcesses() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        #expect(!entries.isEmpty, "Should find at least the test runner process")
    }

    @Test func snapshotIncludesCurrentProcess() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let found = entries.contains { $0.id.pid == currentPID }
        #expect(found, "Should include the current process (PID \(currentPID))")
    }

    @Test func cpuDeltaIsZeroOnFirstSample() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let allZeroCPU = entries.allSatisfy { $0.cpuUsage == 0 }
        #expect(allZeroCPU, "First sample should report 0% CPU for all processes")
    }

    @Test func secondSampleHasNonZeroCPU() async {
        let monitor = ProcessMonitor()
        _ = await monitor.snapshot()
        try? await Task.sleep(for: .milliseconds(500))
        let entries = await monitor.snapshot()
        let hasNonZero = entries.contains { $0.cpuUsage > 0 }
        #expect(hasNonZero, "Second sample should have at least one process with non-zero CPU")
    }

    @Test func groupingProducesGroups() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(entries)
        #expect(!groups.isEmpty, "Should produce at least one group")
    }

    @Test func systemMetricsReturnsValidMemory() async {
        let monitor = ProcessMonitor()
        let metrics = await monitor.systemMetrics()
        #expect(metrics.totalMemoryBytes > 0, "Total memory should be > 0")
        #expect(metrics.usedMemoryBytes > 0, "Used memory should be > 0")
        #expect(metrics.usedMemoryBytes <= metrics.totalMemoryBytes, "Used should not exceed total")
    }

    @Test func systemMetricsHistoryGrows() async {
        let monitor = ProcessMonitor()
        _ = await monitor.systemMetrics()
        _ = await monitor.systemMetrics()
        let metrics = await monitor.systemMetrics()
        #expect(metrics.cpuHistory.count == 3)
        #expect(metrics.memoryHistory.count == 3)
    }

    @Test func processEntriesHaveValidPaths() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        for entry in entries.prefix(10) {
            #expect(!entry.path.isEmpty, "Path should not be empty for PID \(entry.id.pid)")
            #expect(!entry.name.isEmpty, "Name should not be empty for PID \(entry.id.pid)")
        }
    }
}
