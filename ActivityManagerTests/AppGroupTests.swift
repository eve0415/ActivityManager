import Testing

@testable import ActivityManager

@Suite("AppGroup")
struct AppGroupTests {
  @Test func totalCPUAggregatesAllProcesses() {
    let group = makeGroup(cpuValues: [10.0, 20.0, 30.0])
    #expect(group.totalCPU == 60.0)
  }

  @Test func totalMemoryAggregatesAllProcesses() {
    let group = makeGroup(cpuValues: [0, 0, 0], memoryValues: [100_000, 200_000, 300_000])
    #expect(group.totalMemoryBytes == 600_000)
  }

  @Test func totalThreadsAggregatesAllProcesses() {
    let group = makeGroup(cpuValues: [0, 0, 0], threadValues: [5, 10, 3])
    #expect(group.totalThreads == 18)
  }

  @Test func processCountReturnsCorrectValue() {
    let group = makeGroup(cpuValues: [1.0, 2.0])
    #expect(group.processCount == 2)
  }

  @Test func formattedCPUShowsDashWhenAllNil() {
    let group = makeGroup(cpuValues: [nil, nil])
    #expect(group.formattedCPU.text == "\u{2014}")
    #expect(group.formattedCPU.isAvailable == false)
  }

  @Test func formattedCPUShowsZeroWhenAllIdle() {
    let group = makeGroup(cpuValues: [0.0, 0.0])
    #expect(group.formattedCPU.text == "0.0%")
    #expect(group.formattedCPU.isAvailable == true)
  }

  @Test func mixedNilAndMeasuredAggregatesCorrectly() {
    let group = makeGroup(cpuValues: [10.0, nil, 5.0])
    #expect(group.totalCPU == 15.0)
    #expect(group.formattedCPU.isAvailable == true)
  }

  @Test func categoryIsPreserved() {
    let group = makeGroup(cpuValues: [1.0], category: .system)
    #expect(group.category == .system)
  }

  @Test func defaultCategoryIsApp() {
    let group = makeGroup(cpuValues: [1.0])
    #expect(group.category == .app)
  }

  // MARK: - Disk Rate Aggregation

  @Test func totalDiskReadRateAggregatesAllProcesses() {
    let group = makeGroup(
      cpuValues: [0, 0, 0], diskReadRates: [100_000, 200_000, 300_000])
    #expect(group.totalDiskReadRate == 600_000)
  }

  @Test func totalDiskWriteRateAggregatesAllProcesses() {
    let group = makeGroup(
      cpuValues: [0, 0, 0], diskWriteRates: [50_000, 100_000, 150_000])
    #expect(group.totalDiskWriteRate == 300_000)
  }

  @Test func diskRateAggregationIsNilWhenAllNil() {
    let group = makeGroup(cpuValues: [0, 0])
    #expect(group.totalDiskReadRate == nil)
    #expect(group.totalDiskWriteRate == nil)
  }

  @Test func formattedDiskReadShowsRate() {
    let group = makeGroup(cpuValues: [0], diskReadRates: [2_500_000])
    #expect(group.formattedDiskRead(binary: false).text == "2.5 MB/s")
    #expect(group.formattedDiskRead(binary: false).isAvailable == true)
  }

  @Test func formattedDiskReadShowsDashWhenNil() {
    let group = makeGroup(cpuValues: [0])
    #expect(group.formattedDiskRead(binary: false).text == "\u{2014}")
    #expect(group.formattedDiskRead(binary: false).isAvailable == false)
  }

  private func makeGroup(
    cpuValues: [Double?] = [0],
    memoryValues: [UInt64?]? = nil,
    threadValues: [Int32?]? = nil,
    diskReadRates: [Double?]? = nil,
    diskWriteRates: [Double?]? = nil,
    category: ProcessCategory = .app
  ) -> AppGroup {
    let processes = cpuValues.enumerated().map { index, cpu in
      ProcessEntry(
        id: .init(pid: pid_t(index + 1), startTime: 0),
        parentID: 0,
        name: "proc\(index)",
        path: "/usr/bin/proc\(index)",
        cpuUsage: cpu,
        memoryBytes: memoryValues?[index] ?? 0,
        threadCount: threadValues?[index] ?? 1,
        architecture: "arm64",
        userName: "root",
        diskReadRate: diskReadRates?[index],
        diskWriteRate: diskWriteRates?[index]
      )
    }
    let measuredCPUs = processes.compactMap(\.cpuUsage)
    let totalCPU: Double? = measuredCPUs.isEmpty ? nil : measuredCPUs.reduce(0.0, +)
    let measuredMemory = processes.compactMap(\.memoryBytes)
    let totalMemory: UInt64? = measuredMemory.isEmpty ? nil : measuredMemory.reduce(0, +)
    let measuredThreads = processes.compactMap(\.threadCount)
    let totalThreads: Int32? = measuredThreads.isEmpty ? nil : measuredThreads.reduce(0, +)
    let measuredDiskRead = processes.compactMap(\.diskReadRate)
    let totalDiskRead: Double? = measuredDiskRead.isEmpty ? nil : measuredDiskRead.reduce(0.0, +)
    let measuredDiskWrite = processes.compactMap(\.diskWriteRate)
    let totalDiskWrite: Double? =
      measuredDiskWrite.isEmpty ? nil : measuredDiskWrite.reduce(0.0, +)
    return AppGroup(
      id: "com.test.app",
      displayName: "Test App",
      bundlePath: "/Applications/Test.app",
      category: category,
      processes: processes,
      totalCPU: totalCPU,
      totalMemoryBytes: totalMemory,
      totalThreads: totalThreads,
      totalDiskReadRate: totalDiskRead,
      totalDiskWriteRate: totalDiskWrite
    )
  }
}
