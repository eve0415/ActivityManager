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

  @Test func cpuIsNilOnFirstSample() async {
    let monitor = ProcessMonitor()
    let entries = await monitor.snapshot()
    let allNilCPU = entries.allSatisfy { $0.cpuUsage == nil }
    #expect(
      allNilCPU,
      "First sample should report nil CPU for all processes (no prior snapshot for delta)")
  }

  @Test func secondSampleHasNonZeroCPU() async {
    let monitor = ProcessMonitor()
    _ = await monitor.snapshot()
    try? await Task.sleep(for: .milliseconds(500))
    let entries = await monitor.snapshot()
    let hasNonZero = entries.contains { ($0.cpuUsage ?? 0) > 0 }
    #expect(hasNonZero, "Second sample should have at least one process with non-zero CPU")
  }

  @Test func groupingProducesGroups() async {
    let monitor = ProcessMonitor()
    let entries = await monitor.snapshot()
    let groups = await monitor.groupedByApp(entries, dockAppPIDs: [], currentUserName: NSUserName())
    #expect(!groups.isEmpty, "Should produce at least one group")
  }

  @Test func groupsHaveCategories() async {
    let monitor = ProcessMonitor()
    let entries = await monitor.snapshot()
    let groups = await monitor.groupedByApp(entries, dockAppPIDs: [], currentUserName: NSUserName())
    let categories = Set(groups.map(\.category))
    #expect(
      !categories.contains(.app), "With empty dockAppPIDs, nothing should be classified as .app")
    let hasBackground = groups.contains { $0.category == .background }
    let hasSystem = groups.contains { $0.category == .system }
    #expect(hasBackground, "Should have background processes for current user")
    #expect(hasSystem, "Should have system processes owned by root or other accounts")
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

  @Test func systemMetricsIncludesPerCoreData() async {
    let monitor = ProcessMonitor()
    _ = await monitor.systemMetrics()  // first sample (per-core will be 0)
    let metrics = await monitor.systemMetrics()
    #expect(!metrics.perCoreUsage.isEmpty, "Per-core usage should have at least one core")
    #expect(metrics.coreLayout.totalCores > 0, "Should detect at least one core")
    #expect(metrics.coreLayout.performanceCores > 0, "Should have at least one performance core")
  }

  @Test func systemMetricsIncludesProcessCount() async {
    let monitor = ProcessMonitor()
    let entries = await monitor.snapshot()
    await monitor.updateProcessCount(entries.count)
    let metrics = await monitor.systemMetrics()
    #expect(metrics.processCount > 0, "Process count should be > 0")
  }

  @Test func systemMetricsIncludesFreeMemory() async {
    let monitor = ProcessMonitor()
    let metrics = await monitor.systemMetrics()
    // free = total - used - cached, should be non-negative for a healthy system
    #expect(metrics.freeMemoryBytes <= metrics.totalMemoryBytes, "Free should not exceed total")
  }

  @Test func perCoreHistoryGrows() async {
    let monitor = ProcessMonitor()
    _ = await monitor.systemMetrics()
    _ = await monitor.systemMetrics()
    let metrics = await monitor.systemMetrics()
    #expect(!metrics.perCoreHistory.isEmpty, "Should have per-core history arrays")
    if let firstCore = metrics.perCoreHistory.first {
      #expect(firstCore.count == 3, "Each core should have 3 history entries after 3 samples")
    }
  }

  // MARK: - Disk Metrics

  @Test func systemMetricsIncludesDiskFields() async {
    let monitor = ProcessMonitor()
    let metrics = await monitor.systemMetrics()
    // Disk I/O may be zero in a VM but the fields should exist and not crash
    #expect(metrics.diskReadBytesPerSec >= 0)
    #expect(metrics.diskWriteBytesPerSec >= 0)
    #expect(metrics.diskTotalBytesRead >= 0)
    #expect(metrics.diskTotalBytesWritten >= 0)
  }

  @Test func diskHistoryGrows() async {
    let monitor = ProcessMonitor()
    _ = await monitor.systemMetrics()
    _ = await monitor.systemMetrics()
    let metrics = await monitor.systemMetrics()
    #expect(metrics.diskReadHistory.count == 3)
    #expect(metrics.diskWriteHistory.count == 3)
  }

  @Test func systemMetricsIncludesVolumes() async {
    let monitor = ProcessMonitor()
    let metrics = await monitor.systemMetrics()
    // Should have at least one volume (the root filesystem)
    #expect(!metrics.volumes.isEmpty, "Should detect at least one mounted volume")
    if let root = metrics.volumes.first(where: { $0.mountPoint == "/" }) {
      #expect(root.totalBytes > 0)
      #expect(root.usedBytes > 0)
    }
  }

  // MARK: - Network Metrics

  @Test func systemMetricsIncludesNetworkFields() async {
    let monitor = ProcessMonitor()
    let metrics = await monitor.systemMetrics()
    #expect(metrics.netInBytesPerSec >= 0)
    #expect(metrics.netOutBytesPerSec >= 0)
    #expect(metrics.netTotalBytesIn >= 0)
    #expect(metrics.netTotalBytesOut >= 0)
  }

  @Test func networkHistoryGrows() async {
    let monitor = ProcessMonitor()
    _ = await monitor.systemMetrics()
    _ = await monitor.systemMetrics()
    let metrics = await monitor.systemMetrics()
    #expect(metrics.netInHistory.count == 3)
    #expect(metrics.netOutHistory.count == 3)
  }

  @Test func networkInterfacesHaveNonZeroTrafficFilter() async {
    let monitor = ProcessMonitor()
    let metrics = await monitor.systemMetrics()
    // All returned interfaces should have non-zero traffic
    for iface in metrics.networkInterfaces {
      #expect(
        iface.bytesIn + iface.bytesOut > 0,
        "Interface \(iface.id) should have non-zero traffic")
    }
  }

  // MARK: - History Pruning

  @Test func historyPrunesAndRetainsMostRecent() async {
    let max = 5
    let monitor = ProcessMonitor(maxHistoryCount: max)
    let totalCalls = max + 5

    for _ in 0..<totalCalls {
      _ = await monitor.systemMetrics()
    }
    let metrics = await monitor.systemMetrics()

    // Bounds: no history exceeds maxHistoryCount
    #expect(metrics.cpuHistory.count <= max)
    #expect(metrics.memoryHistory.count <= max)
    #expect(metrics.diskReadHistory.count <= max)
    #expect(metrics.diskWriteHistory.count <= max)
    #expect(metrics.netInHistory.count <= max)
    #expect(metrics.netOutHistory.count <= max)

    // Exact count: pruning retains exactly max entries (FIFO)
    #expect(metrics.cpuHistory.count == max)
    #expect(metrics.memoryHistory.count == max)
  }

  // MARK: - Per-Process Disk

  @Test func firstSnapshotHasNilDiskRates() async {
    let monitor = ProcessMonitor()
    let entries = await monitor.snapshot()
    // First snapshot has no previous data, so all disk rates should be nil
    for entry in entries {
      #expect(entry.diskReadRate == nil, "First snapshot should have nil disk read rate")
      #expect(entry.diskWriteRate == nil, "First snapshot should have nil disk write rate")
    }
  }

  @Test func secondSnapshotHasDiskRates() async {
    let monitor = ProcessMonitor()
    _ = await monitor.snapshot()
    try? await Task.sleep(for: .milliseconds(500))
    let entries = await monitor.snapshot()
    // At least some processes should now have non-nil disk rates
    let hasDiskRate = entries.contains { $0.diskReadRate != nil }
    #expect(hasDiskRate, "Second snapshot should have disk rates for some processes")
  }

  @Test func systemDiskRateIsNonNegative() async {
    let monitor = ProcessMonitor()
    _ = await monitor.snapshot()
    let rate = await monitor.currentSystemDiskRate()
    #expect(rate >= 0, "System disk rate should be non-negative")
  }
}
