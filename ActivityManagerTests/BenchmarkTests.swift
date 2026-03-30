import Testing

@testable import ActivityManager

// MARK: - Benchmark Subsystem Tests

@Suite("BenchmarkSubsystem")
struct BenchmarkSubsystemTests {

  @Test func allCasesCount() {
    #expect(BenchmarkSubsystem.allCases.count == 4)
  }

  @Test func displayNames() {
    #expect(BenchmarkSubsystem.cpu.displayName == "CPU")
    #expect(BenchmarkSubsystem.memory.displayName == "Memory")
    #expect(BenchmarkSubsystem.disk.displayName == "Disk I/O")
    #expect(BenchmarkSubsystem.network.displayName == "Network")
  }

  @Test func identifiableIDs() {
    for subsystem in BenchmarkSubsystem.allCases {
      #expect(subsystem.id == subsystem.rawValue)
    }
  }

  @Test func iconNames() {
    for subsystem in BenchmarkSubsystem.allCases {
      #expect(!subsystem.iconName.isEmpty)
    }
  }

  @Test func colorNames() {
    for subsystem in BenchmarkSubsystem.allCases {
      #expect(!subsystem.colorName.isEmpty)
    }
  }
}

// MARK: - Test Definition Tests

@Suite("BenchmarkTestDefinition")
struct BenchmarkTestDefinitionTests {

  @Test func allTestsCount() {
    #expect(BenchmarkTestDefinition.allTests.count == 26)
  }

  @Test func cpuTestCount() {
    let cpuTests = BenchmarkTestDefinition.tests(for: .cpu)
    #expect(cpuTests.count == 17)
  }

  @Test func memoryTestCount() {
    let memTests = BenchmarkTestDefinition.tests(for: .memory)
    #expect(memTests.count == 3)
  }

  @Test func diskTestCount() {
    let diskTests = BenchmarkTestDefinition.tests(for: .disk)
    #expect(diskTests.count == 3)
  }

  @Test func networkTestCount() {
    let netTests = BenchmarkTestDefinition.tests(for: .network)
    #expect(netTests.count == 3)
  }

  @Test func allIDsUnique() {
    let ids = BenchmarkTestDefinition.allTests.map(\.id)
    #expect(Set(ids).count == ids.count)
  }

  @Test func allHavePositiveBaseline() {
    for test in BenchmarkTestDefinition.allTests {
      #expect(test.baselineRawValue > 0, "Test \(test.id) has non-positive baseline")
    }
  }

  @Test func defaultWarmupDuration() {
    for test in BenchmarkTestDefinition.allTests {
      #expect(test.warmupDuration == 2.0)
    }
  }

  @Test func defaultScoringDuration() {
    for test in BenchmarkTestDefinition.allTests {
      #expect(test.scoringDuration == 10.0)
    }
  }
}

// MARK: - Score Computation Tests

@Suite("ScoreComputation")
struct ScoreComputationTests {

  @Test func geometricMeanOfEqualValues() {
    let mean = geometricMean([1000, 1000, 1000])
    #expect(abs(mean - 1000.0) < 0.01)
  }

  @Test func geometricMeanOfDifferentValues() {
    // Geometric mean of [100, 1000, 10000] = (100 * 1000 * 10000)^(1/3) = 1000
    let mean = geometricMean([100, 1000, 10000])
    #expect(abs(mean - 1000.0) < 0.01)
  }

  @Test func geometricMeanSingleValue() {
    let mean = geometricMean([500])
    #expect(abs(mean - 500.0) < 0.01)
  }

  @Test func geometricMeanEmptyArray() {
    let mean = geometricMean([])
    #expect(mean == 0)
  }

  @Test func geometricMeanSkipsZero() {
    let mean = geometricMean([0, 1000, 1000])
    #expect(abs(mean - 1000.0) < 0.01)
  }

  @Test func scoreNormalizationThroughput() {
    // 2x baseline → score 2000
    let score = computeBenchmarkScore(measured: 200, baseline: 100, invertForLatency: false)
    #expect(abs(score - 2000.0) < 0.01)
  }

  @Test func scoreNormalizationHalfBaseline() {
    let score = computeBenchmarkScore(measured: 50, baseline: 100, invertForLatency: false)
    #expect(abs(score - 500.0) < 0.01)
  }

  @Test func scoreNormalizationLatencyInverted() {
    // For latency: lower is better. Baseline 100ns, measured 50ns → score 2000
    let score = computeBenchmarkScore(measured: 50, baseline: 100, invertForLatency: true)
    #expect(abs(score - 2000.0) < 0.01)
  }

  @Test func scoreNormalizationLatencySlower() {
    // Baseline 100ns, measured 200ns → score 500
    let score = computeBenchmarkScore(measured: 200, baseline: 100, invertForLatency: true)
    #expect(abs(score - 500.0) < 0.01)
  }

  @Test func scoreNormalizationZeroMeasured() {
    let score = computeBenchmarkScore(measured: 0, baseline: 100, invertForLatency: true)
    #expect(score == 0)
  }

  @Test func scoreNormalizationZeroBaseline() {
    let score = computeBenchmarkScore(measured: 100, baseline: 0, invertForLatency: false)
    #expect(score == 0)
  }
}

// MARK: - Test Result Tests

@Suite("BenchmarkTestResult")
struct BenchmarkTestResultTests {

  @Test func formattedScore() {
    let result = makeTestResult(score: 1234)
    #expect(result.formattedScore == "1234")
  }

  @Test func formattedScoreAbove10K() {
    let result = makeTestResult(score: 12345)
    #expect(result.formattedScore == "12345")
  }

  @Test func formattedRawValueGiga() {
    let result = makeTestResult(rawValue: 2.8e9, rawUnit: "FLOPS")
    #expect(result.formattedRawValue.contains("G"))
  }

  @Test func formattedRawValueMega() {
    let result = makeTestResult(rawValue: 850e6, rawUnit: "B/s")
    #expect(result.formattedRawValue.contains("M"))
  }

  @Test func formattedRawValueSmall() {
    let result = makeTestResult(rawValue: 5.5, rawUnit: "ns")
    #expect(result.formattedRawValue.contains("5.50"))
  }

  private func makeTestResult(
    score: Double = 1000, rawValue: Double = 100, rawUnit: String = "ops/s"
  ) -> BenchmarkTestResult {
    BenchmarkTestResult(
      id: "test.default", displayName: "Test", subsystem: .cpu,
      score: score, rawValue: rawValue, rawUnit: rawUnit,
      thermalWarning: false, duration: 10.0
    )
  }
}

// MARK: - Subsystem Result Tests

@Suite("SubsystemResult")
struct SubsystemResultTests {

  @Test func scoreIsGeometricMean() {
    let result = makeSubsystemResult(scores: [100, 1000, 10000])
    #expect(abs(result.score - 1000.0) < 0.01)
  }

  @Test func scoreWithSingleTest() {
    let result = makeSubsystemResult(scores: [2000])
    #expect(abs(result.score - 2000.0) < 0.01)
  }

  @Test func emptyTestResultsYieldZero() {
    let result = SubsystemResult(
      id: "cpu", subsystem: .cpu, testResults: [], thermalWarning: false)
    #expect(result.score == 0)
  }

  @Test func thermalWarningStored() {
    let result = SubsystemResult(
      id: "cpu", subsystem: .cpu, testResults: [], thermalWarning: true)
    #expect(result.thermalWarning)
  }

  private func makeSubsystemResult(scores: [Double]) -> SubsystemResult {
    let tests = scores.enumerated().map { index, score in
      BenchmarkTestResult(
        id: "test.\(index)", displayName: "Test \(index)", subsystem: .cpu,
        score: score, rawValue: 100, rawUnit: "ops/s",
        thermalWarning: false, duration: 10.0
      )
    }
    return SubsystemResult(
      id: "cpu", subsystem: .cpu, testResults: tests, thermalWarning: false)
  }
}

// MARK: - Configuration Tests

@Suite("BenchmarkConfiguration")
struct BenchmarkConfigurationTests {

  @Test func defaultEnablesAllSubsystems() {
    let config = BenchmarkConfiguration()
    #expect(config.enabledSubsystems.count == 4)
  }

  @Test func defaultIncludesAllTests() {
    let config = BenchmarkConfiguration()
    #expect(config.testDefinitions.count == 26)
  }

  @Test func disablingCPULeaves9Tests() {
    var config = BenchmarkConfiguration()
    config.enabledSubsystems.remove(.cpu)
    #expect(config.testDefinitions.count == 9)
  }

  @Test func disablingAllSubsystemsGivesZero() {
    let config = BenchmarkConfiguration(enabledSubsystems: [])
    #expect(config.testDefinitions.isEmpty)
  }

  @Test func estimatedDurationAllTests() {
    let config = BenchmarkConfiguration()
    // 26 tests * (2s warmup + 10s scoring) = 312s
    #expect(config.estimatedDuration == 312.0)
  }

  @Test func formattedDurationShowsMinutes() {
    let config = BenchmarkConfiguration()
    #expect(config.formattedEstimatedDuration.contains("5m"))
  }

  @Test func disablingCPUReducesDuration() {
    var config = BenchmarkConfiguration()
    config.enabledSubsystems.remove(.cpu)
    // 9 tests * 12s = 108s
    #expect(config.estimatedDuration == 108.0)
  }
}

// MARK: - Progress Tests

@Suite("BenchmarkProgress")
struct BenchmarkProgressTests {

  @Test func overallPercentageAtStart() {
    let progress = makeProgress(currentIndex: 0, total: 26)
    #expect(progress.overallPercentage == 0)
  }

  @Test func overallPercentageMidway() {
    let progress = makeProgress(currentIndex: 13, total: 26)
    #expect(progress.overallPercentage == 50)
  }

  @Test func overallPercentageAtEnd() {
    let progress = makeProgress(currentIndex: 26, total: 26)
    #expect(progress.overallPercentage == 100)
  }

  @Test func overallPercentageZeroTotal() {
    let progress = makeProgress(currentIndex: 0, total: 0)
    #expect(progress.overallPercentage == 0)
  }

  @Test func formattedProgress() {
    let progress = makeProgress(currentIndex: 5, total: 26)
    #expect(progress.formattedProgress == "6 of 26")
  }

  @Test func overallFraction() {
    let progress = makeProgress(currentIndex: 13, total: 26)
    #expect(abs(progress.overallFraction - 0.5) < 0.001)
  }

  private func makeProgress(currentIndex: Int, total: Int) -> BenchmarkProgress {
    BenchmarkProgress(
      currentTestIndex: currentIndex,
      totalTests: total,
      currentTestName: "Test",
      currentSubsystem: .cpu,
      phase: .scoring,
      completedResults: []
    )
  }
}

// MARK: - Benchmark Result Tests

@Suite("BenchmarkResult")
struct BenchmarkResultTests {

  @Test func compositeScoreIsSumOfSubsystems() {
    let result = makeBenchmarkResult(
      subsystemScores: [(.cpu, 2000), (.memory, 1500), (.disk, 2500), (.network, 1000)])
    // Composite = sum of subsystem scores
    // Each subsystem has score = geometric mean of its tests (which is just the single score here)
    let expected = 2000.0 + 1500.0 + 2500.0 + 1000.0
    #expect(abs(result.compositeScore - expected) < 0.01)
  }

  @Test func thermalWarningPropagatesFromSubsystem() {
    let result = makeBenchmarkResult(
      subsystemScores: [(.cpu, 1000)], thermalWarning: true)
    #expect(result.thermalWarning)
  }

  @Test func formattedDuration() {
    let result = BenchmarkResult(
      id: UUID(), timestamp: Date(),
      hardwareInfo: makeHardwareInfo(),
      subsystemResults: [], thermalWarning: false,
      totalDuration: 195, wasCancelled: false
    )
    #expect(result.formattedDuration == "3m 15s")
  }

  // MARK: - Factories

  private func makeBenchmarkResult(
    subsystemScores: [(BenchmarkSubsystem, Double)],
    thermalWarning: Bool = false
  ) -> BenchmarkResult {
    let subsystems = subsystemScores.map { subsystem, score in
      SubsystemResult(
        id: subsystem.rawValue, subsystem: subsystem,
        testResults: [
          BenchmarkTestResult(
            id: "\(subsystem.rawValue).test", displayName: "Test",
            subsystem: subsystem, score: score, rawValue: 100,
            rawUnit: "ops/s", thermalWarning: false, duration: 10.0
          )
        ],
        thermalWarning: false
      )
    }
    return BenchmarkResult(
      id: UUID(), timestamp: Date(),
      hardwareInfo: makeHardwareInfo(),
      subsystemResults: subsystems,
      thermalWarning: thermalWarning,
      totalDuration: 120, wasCancelled: false
    )
  }

  private func makeHardwareInfo() -> HardwareInfo {
    HardwareInfo(
      chipName: "Apple M1",
      coreLayout: CoreLayout(performanceCores: 4, efficiencyCores: 4),
      totalMemoryBytes: 16_000_000_000,
      diskModel: "APPLE SSD AP0512Q",
      macOSVersion: "15.0.0"
    )
  }
}

// MARK: - Hardware Info Tests

@Suite("HardwareInfo")
struct HardwareInfoTests {

  @Test func formattedMemory() {
    let hw = HardwareInfo(
      chipName: "M1", coreLayout: CoreLayout(performanceCores: 4, efficiencyCores: 4),
      totalMemoryBytes: 34_359_738_368, diskModel: "SSD", macOSVersion: "15.0"
    )
    #expect(hw.formattedMemory == "32 GB")
  }

  @Test func formattedCores() {
    let hw = HardwareInfo(
      chipName: "M4 Pro", coreLayout: CoreLayout(performanceCores: 10, efficiencyCores: 4),
      totalMemoryBytes: 16_000_000_000, diskModel: "SSD", macOSVersion: "15.0"
    )
    #expect(hw.formattedCores == "10P + 4E")
  }

  @Test func formattedMemorySmall() {
    let hw = HardwareInfo(
      chipName: "M1", coreLayout: CoreLayout(performanceCores: 4, efficiencyCores: 4),
      totalMemoryBytes: 8_589_934_592, diskModel: "SSD", macOSVersion: "15.0"
    )
    #expect(hw.formattedMemory == "8.0 GB")
  }
}
