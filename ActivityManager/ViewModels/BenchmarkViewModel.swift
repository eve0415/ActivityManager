import Foundation
import Observation

// MARK: - Benchmark State

nonisolated enum BenchmarkState: Equatable, Sendable {
  case idle
  case running
  case results
}

// MARK: - Benchmark ViewModel

@Observable
@MainActor
final class BenchmarkViewModel {

  // MARK: - Public State

  var state: BenchmarkState = .idle
  var config = BenchmarkConfiguration()
  var hardwareInfo: HardwareInfo?
  var progress: BenchmarkProgress?
  var result: BenchmarkResult?
  var elapsedTime: TimeInterval = 0
  var expandedSubsystems: Set<BenchmarkSubsystem> = []

  // MARK: - Private State

  private let engine = BenchmarkEngine()
  private var benchmarkTask: Task<Void, Never>?
  private var timerTask: Task<Void, Never>?
  private var startTime: Date?

  // MARK: - Computed Properties

  var isRunning: Bool { state == .running }

  var currentSubsystem: BenchmarkSubsystem? {
    progress?.currentSubsystem
  }

  var completedTestIDs: Set<String> {
    Set(progress?.completedResults.map(\.id) ?? [])
  }

  var currentTestID: String? {
    guard let progress, progress.currentTestIndex < config.testDefinitions.count else {
      return nil
    }
    return config.testDefinitions[progress.currentTestIndex].id
  }

  // MARK: - Actions

  func loadHardware() async {
    let info = await engine.detectHardware()
    hardwareInfo = info
  }

  func startBenchmark() {
    guard state == .idle else { return }
    state = .running
    progress = nil
    result = nil
    elapsedTime = 0

    startElapsedTimer()

    benchmarkTask = Task { [weak self] in
      guard let self else { return }
      await self.runBenchmark()
    }
  }

  func cancelBenchmark() {
    guard state == .running else { return }
    benchmarkTask?.cancel()

    Task {
      await engine.cancel()
    }

    stopElapsedTimer()
    buildResultFromProgress(wasCancelled: true)
    state = .results
  }

  func reset() {
    state = .idle
    progress = nil
    result = nil
    elapsedTime = 0
    expandedSubsystems = []
  }

  func toggleSubsystem(_ subsystem: BenchmarkSubsystem) {
    if config.enabledSubsystems.contains(subsystem) {
      config.enabledSubsystems.remove(subsystem)
    } else {
      config.enabledSubsystems.insert(subsystem)
    }
  }

  func isSubsystemEnabled(_ subsystem: BenchmarkSubsystem) -> Bool {
    config.enabledSubsystems.contains(subsystem)
  }

  // MARK: - Private

  private func runBenchmark() async {
    let stream = await engine.run(config: config)

    for await update in stream {
      progress = update
    }

    stopElapsedTimer()

    if state == .running {
      buildResultFromProgress(wasCancelled: false)
      state = .results
    }
  }

  private func buildResultFromProgress(wasCancelled: Bool) {
    guard let progress else { return }
    let hardware =
      hardwareInfo
      ?? HardwareInfo(
        chipName: "Unknown", coreLayout: CoreLayout(performanceCores: 0, efficiencyCores: 0),
        totalMemoryBytes: 0, diskModel: "Unknown", macOSVersion: "Unknown")

    var grouped: [BenchmarkSubsystem: [BenchmarkTestResult]] = [:]
    for r in progress.completedResults {
      grouped[r.subsystem, default: []].append(r)
    }

    let subsystemResults = BenchmarkSubsystem.allCases.compactMap {
      subsystem
        -> SubsystemResult? in
      guard let tests = grouped[subsystem], !tests.isEmpty else { return nil }
      return SubsystemResult(
        id: subsystem.rawValue,
        subsystem: subsystem,
        testResults: tests,
        thermalWarning: tests.contains { $0.thermalWarning }
      )
    }

    result = BenchmarkResult(
      id: UUID(),
      timestamp: Date(),
      hardwareInfo: hardware,
      subsystemResults: subsystemResults,
      thermalWarning: subsystemResults.contains { $0.thermalWarning },
      totalDuration: elapsedTime,
      wasCancelled: wasCancelled
    )
  }

  private func startElapsedTimer() {
    startTime = Date()
    timerTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
        guard let self, let start = self.startTime else { continue }
        self.elapsedTime = Date().timeIntervalSince(start)
      }
    }
  }

  private func stopElapsedTimer() {
    timerTask?.cancel()
    timerTask = nil
  }
}
