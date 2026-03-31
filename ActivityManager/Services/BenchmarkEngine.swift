import Darwin
import Foundation
import IOKit

// MARK: - Benchmark Engine

actor BenchmarkEngine {

  // MARK: - State

  private var currentTask: Task<Void, Never>?
  private var isCancelled = false
  private var cachedHardware: HardwareInfo?

  // MARK: - Public API

  func detectHardware() -> HardwareInfo {
    if let cached = cachedHardware { return cached }
    let info = collectHardwareInfo()
    cachedHardware = info
    return info
  }

  func run(config: BenchmarkConfiguration) -> AsyncStream<BenchmarkProgress> {
    currentTask?.cancel()
    isCancelled = false

    let (stream, continuation) = AsyncStream<BenchmarkProgress>.makeStream()

    currentTask = Task { [weak self] in
      guard let self else {
        continuation.finish()
        return
      }
      await self.executeRun(config: config, continuation: continuation)
      continuation.finish()
    }

    return stream
  }

  func cancel() {
    isCancelled = true
    currentTask?.cancel()
  }

  // MARK: - Run Loop

  private func executeRun(
    config: BenchmarkConfiguration,
    continuation: AsyncStream<BenchmarkProgress>.Continuation
  ) async {
    let hardware = detectHardware()
    let tests = config.testDefinitions
    var completedResults: [BenchmarkTestResult] = []
    let startTime = ContinuousClock.now

    for (index, testDef) in tests.enumerated() {
      guard !isCancelled && !Task.isCancelled else { break }

      continuation.yield(
        BenchmarkProgress(
          currentTestIndex: index,
          totalTests: tests.count,
          currentTestName: testDef.name,
          currentSubsystem: testDef.subsystem,
          phase: .warmup,
          completedResults: completedResults
        ))

      let result = await runSingleTest(definition: testDef)
      completedResults.append(result)

      continuation.yield(
        BenchmarkProgress(
          currentTestIndex: index + 1,
          totalTests: tests.count,
          currentTestName: testDef.name,
          currentSubsystem: testDef.subsystem,
          phase: .scoring,
          completedResults: completedResults
        ))
    }

    let elapsed = ContinuousClock.now - startTime
    let elapsedSeconds =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    let subsystemResults = buildSubsystemResults(from: completedResults)
    let thermalWarning = subsystemResults.contains { $0.thermalWarning }

    let finalResult = BenchmarkResult(
      id: UUID(),
      timestamp: Date(),
      hardwareInfo: hardware,
      subsystemResults: subsystemResults,
      thermalWarning: thermalWarning,
      totalDuration: elapsedSeconds,
      wasCancelled: isCancelled || Task.isCancelled
    )

    // Yield final progress with all results
    if !completedResults.isEmpty {
      continuation.yield(
        BenchmarkProgress(
          currentTestIndex: completedResults.count,
          totalTests: tests.count,
          currentTestName: completedResults.last?.displayName ?? "",
          currentSubsystem: completedResults.last?.subsystem ?? .cpu,
          phase: .scoring,
          completedResults: completedResults
        ))
    }

    _ = finalResult  // Result is embedded in the last progress update's completedResults
  }

  // MARK: - Single Test Execution

  private func runSingleTest(definition: BenchmarkTestDefinition) async -> BenchmarkTestResult {
    let measurement = await executeWorkload(for: definition)

    let score = computeBenchmarkScore(
      measured: measurement.rawValue,
      baseline: definition.baselineRawValue,
      invertForLatency: definition.invertForLatency
    )

    return BenchmarkTestResult(
      id: definition.id,
      displayName: definition.name,
      subsystem: definition.subsystem,
      score: score,
      rawValue: measurement.rawValue,
      rawUnit: definition.rawUnit,
      thermalWarning: measurement.thermallyThrottled,
      duration: measurement.elapsed
    )
  }

  // MARK: - Workload Dispatch

  nonisolated struct WorkloadMeasurement: Sendable {
    let rawValue: Double
    let elapsed: TimeInterval
    let thermallyThrottled: Bool
  }

  private func executeWorkload(for definition: BenchmarkTestDefinition)
    async -> WorkloadMeasurement
  {
    switch definition.id {
    // CPU Single-Core
    case "cpu.sc.matrix": return await timedWorkload(definition) { self.cpuMatrixMultiply() }
    case "cpu.sc.prime": return await timedWorkload(definition) { self.cpuPrimeSieve() }
    case "cpu.sc.compress": return await timedWorkload(definition) { self.cpuLZCompress() }
    case "cpu.sc.sort": return await timedWorkload(definition) { self.cpuArraySort() }

    // CPU Multi-Core All
    case "cpu.mc.all.matrix":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.totalCores,
        qos: nil
      ) { self.cpuMatrixMultiply() }
    case "cpu.mc.all.prime":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.totalCores,
        qos: nil
      ) { self.cpuPrimeSieve() }
    case "cpu.mc.all.compress":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.totalCores,
        qos: nil
      ) { self.cpuLZCompress() }
    case "cpu.mc.all.sort":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.totalCores,
        qos: nil
      ) { self.cpuArraySort() }

    // CPU Multi-Core P-Only
    case "cpu.mc.p.matrix":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.performanceCores,
        qos: .userInitiated
      ) { self.cpuMatrixMultiply() }
    case "cpu.mc.p.prime":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.performanceCores,
        qos: .userInitiated
      ) { self.cpuPrimeSieve() }
    case "cpu.mc.p.compress":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.performanceCores,
        qos: .userInitiated
      ) { self.cpuLZCompress() }
    case "cpu.mc.p.sort":
      return await multiCoreWorkload(
        definition, threads: detectHardware().coreLayout.performanceCores,
        qos: .userInitiated
      ) { self.cpuArraySort() }

    // CPU Multi-Core E-Only
    case "cpu.mc.e.matrix":
      return await multiCoreWorkload(
        definition, threads: max(1, detectHardware().coreLayout.efficiencyCores),
        qos: .background
      ) { self.cpuMatrixMultiply() }
    case "cpu.mc.e.prime":
      return await multiCoreWorkload(
        definition, threads: max(1, detectHardware().coreLayout.efficiencyCores),
        qos: .background
      ) { self.cpuPrimeSieve() }
    case "cpu.mc.e.compress":
      return await multiCoreWorkload(
        definition, threads: max(1, detectHardware().coreLayout.efficiencyCores),
        qos: .background
      ) { self.cpuLZCompress() }
    case "cpu.mc.e.sort":
      return await multiCoreWorkload(
        definition, threads: max(1, detectHardware().coreLayout.efficiencyCores),
        qos: .background
      ) { self.cpuArraySort() }

    // CPU SIMD
    case "cpu.simd": return await timedWorkload(definition) { self.cpuSIMDMultiply() }

    // Memory
    case "mem.bandwidth": return await timedWorkload(definition) { self.memSequentialBandwidth() }
    case "mem.latency": return await memRandomLatency(definition)
    case "mem.alloc": return await timedWorkload(definition) { self.memAllocationPressure() }

    // Disk
    case "disk.sequential": return await diskSequentialRW(definition)
    case "disk.random4k": return await diskRandom4K(definition)
    case "disk.mixed": return await diskMixed(definition)

    // Network
    case "net.tcp": return await networkTCPThroughput(definition)
    case "net.udp": return await networkUDPThroughput(definition)
    case "net.latency": return await networkConnectionLatency(definition)

    default:
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }
  }

  // MARK: - Timing Harness

  func timedWorkload(
    _ definition: BenchmarkTestDefinition,
    work: @Sendable () -> Double
  ) async -> WorkloadMeasurement {
    var thermallyThrottled = false

    // Warmup
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline {
      guard !Task.isCancelled && !isCancelled else {
        return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
      }
      _ = work()
    }

    // Scoring
    var rawTotal: Double = 0
    var iterations = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled && !isCancelled else { break }
      rawTotal += work()
      iterations += 1

      if iterations % 500 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    if checkThermalThrottling() { thermallyThrottled = true }

    let rawPerSecond = elapsedSec > 0 ? rawTotal / elapsedSec : 0
    return WorkloadMeasurement(
      rawValue: rawPerSecond, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Multi-Core Harness

  func multiCoreWorkload(
    _ definition: BenchmarkTestDefinition,
    threads: Int,
    qos: TaskPriority?,
    work: @Sendable @escaping () -> Double
  ) async -> WorkloadMeasurement {
    var thermallyThrottled = false
    let warmupSec = definition.warmupDuration
    let scoringSec = definition.scoringDuration

    let aggregate = await withTaskGroup(of: Double.self) { group in
      for _ in 0..<threads {
        group.addTask(priority: qos) {
          // Warmup
          let warmupDeadline = ContinuousClock.now + .seconds(warmupSec)
          while ContinuousClock.now < warmupDeadline {
            guard !Task.isCancelled else { return 0 }
            _ = work()
          }

          // Scoring
          var total: Double = 0
          let scoringDeadline = ContinuousClock.now + .seconds(scoringSec)
          while ContinuousClock.now < scoringDeadline {
            guard !Task.isCancelled else { break }
            total += work()
          }
          return total
        }
      }

      var sum: Double = 0
      for await result in group {
        sum += result
      }
      return sum
    }

    if checkThermalThrottling() { thermallyThrottled = true }

    let rawPerSecond = scoringSec > 0 ? aggregate / scoringSec : 0
    return WorkloadMeasurement(
      rawValue: rawPerSecond, elapsed: scoringSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Subsystem Result Builder

  private func buildSubsystemResults(from results: [BenchmarkTestResult]) -> [SubsystemResult] {
    var grouped: [BenchmarkSubsystem: [BenchmarkTestResult]] = [:]
    for result in results {
      grouped[result.subsystem, default: []].append(result)
    }

    return BenchmarkSubsystem.allCases.compactMap { subsystem in
      guard let tests = grouped[subsystem], !tests.isEmpty else { return nil }
      let thermalWarning = tests.contains { $0.thermalWarning }
      return SubsystemResult(
        id: subsystem.rawValue,
        subsystem: subsystem,
        testResults: tests,
        thermalWarning: thermalWarning
      )
    }
  }

  // MARK: - Thermal Monitoring

  func checkThermalThrottling() -> Bool {
    let state = ProcessInfo.processInfo.thermalState
    return state == .serious || state == .critical
  }

  // MARK: - Hardware Detection

  private func collectHardwareInfo() -> HardwareInfo {
    let chipName =
      sysctlString("machdep.cpu.brand_string")
      ?? sysctlString("hw.model") ?? "Unknown"

    let coreLayout = queryCoreLayout()
    let totalRAM = ProcessInfo.processInfo.physicalMemory

    let version = ProcessInfo.processInfo.operatingSystemVersion
    let macOSVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"

    let diskModel = queryPrimaryDiskModel()

    return HardwareInfo(
      chipName: chipName,
      coreLayout: coreLayout,
      totalMemoryBytes: totalRAM,
      diskModel: diskModel,
      macOSVersion: macOSVersion
    )
  }

  private func sysctlString(_ name: String) -> String? {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    guard size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: size)
    sysctlbyname(name, &buffer, &size, nil, 0)
    return String(decoding: buffer.prefix(while: { $0 != 0 }).map(UInt8.init), as: UTF8.self)
  }

  private func queryCoreLayout() -> CoreLayout {
    var perfCount: Int32 = 0
    var effCount: Int32 = 0
    var size = MemoryLayout<Int32>.size

    let perfResult = sysctlbyname("hw.perflevel0.logicalcpu", &perfCount, &size, nil, 0)
    size = MemoryLayout<Int32>.size
    let effResult = sysctlbyname("hw.perflevel1.logicalcpu", &effCount, &size, nil, 0)

    if perfResult == 0 && effResult == 0 {
      return CoreLayout(performanceCores: Int(perfCount), efficiencyCores: Int(effCount))
    }
    let totalCores = ProcessInfo.processInfo.processorCount
    return CoreLayout(performanceCores: totalCores, efficiencyCores: 0)
  }

  private func queryPrimaryDiskModel() -> String {
    let matching = IOServiceMatching("IOBlockStorageDriver")
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
    else {
      return "Unknown"
    }
    defer { IOObjectRelease(iterator) }

    var service = IOIteratorNext(iterator)
    while service != 0 {
      defer {
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
      }

      var parent: io_object_t = 0
      if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
        defer { IOObjectRelease(parent) }
        var grandparent: io_object_t = 0
        if IORegistryEntryGetParentEntry(parent, kIOServicePlane, &grandparent) == KERN_SUCCESS {
          defer { IOObjectRelease(grandparent) }
          if let name = IORegistryEntryCreateCFProperty(
            grandparent, "Model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
          {
            if let data = name as? Data, let str = String(data: data, encoding: .utf8) {
              return str.trimmingCharacters(in: .controlCharacters)
            }
            if let str = name as? String {
              return str
            }
          }
        }
        if let name = IORegistryEntryCreateCFProperty(
          parent, "Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
          as? String
        {
          return name
        }
      }
    }
    return "Unknown"
  }

}
