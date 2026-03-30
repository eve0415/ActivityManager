import Foundation

// MARK: - Benchmark Subsystem

nonisolated enum BenchmarkSubsystem: String, CaseIterable, Identifiable, Sendable {
  case cpu
  case memory
  case disk
  case network

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .cpu: return "CPU"
    case .memory: return "Memory"
    case .disk: return "Disk I/O"
    case .network: return "Network"
    }
  }

  var iconName: String {
    switch self {
    case .cpu: return "cpu"
    case .memory: return "memorychip"
    case .disk: return "internaldrive"
    case .network: return "network"
    }
  }

  var colorName: String {
    switch self {
    case .cpu: return "blue"
    case .memory: return "green"
    case .disk: return "orange"
    case .network: return "purple"
    }
  }
}

// MARK: - Benchmark Phase

nonisolated enum BenchmarkPhase: String, Sendable {
  case warmup
  case scoring
}

// MARK: - Test Definition

nonisolated struct BenchmarkTestDefinition: Identifiable, Sendable {
  let id: String
  let name: String
  let subsystem: BenchmarkSubsystem
  let warmupDuration: TimeInterval
  let scoringDuration: TimeInterval
  let baselineRawValue: Double
  let rawUnit: String
  let invertForLatency: Bool
}

nonisolated extension BenchmarkTestDefinition {
  // swiftlint:disable function_body_length
  static let allTests: [BenchmarkTestDefinition] = {
    let warmup: TimeInterval = 2.0
    let scoring: TimeInterval = 10.0

    return [
      // MARK: CPU Single-Core (4)
      BenchmarkTestDefinition(
        id: "cpu.sc.matrix", name: "Matrix Multiply (SC)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 2.8e9, rawUnit: "FLOPS", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.sc.prime", name: "Prime Sieve (SC)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 6.5e6, rawUnit: "primes/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.sc.compress", name: "LZ Compression (SC)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 850e6, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.sc.sort", name: "Array Sort (SC)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 4.2e6, rawUnit: "elem/s", invertForLatency: false),

      // MARK: CPU Multi-Core All (4)
      BenchmarkTestDefinition(
        id: "cpu.mc.all.matrix", name: "Matrix Multiply (All-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 16.0e9, rawUnit: "FLOPS", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.all.prime", name: "Prime Sieve (All-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 40.0e6, rawUnit: "primes/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.all.compress", name: "LZ Compression (All-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 5.0e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.all.sort", name: "Array Sort (All-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 25.0e6, rawUnit: "elem/s", invertForLatency: false),

      // MARK: CPU Multi-Core P-Only (4)
      BenchmarkTestDefinition(
        id: "cpu.mc.p.matrix", name: "Matrix Multiply (P-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 11.2e9, rawUnit: "FLOPS", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.p.prime", name: "Prime Sieve (P-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 26.0e6, rawUnit: "primes/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.p.compress", name: "LZ Compression (P-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 3.4e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.p.sort", name: "Array Sort (P-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 16.8e6, rawUnit: "elem/s", invertForLatency: false),

      // MARK: CPU Multi-Core E-Only (4)
      BenchmarkTestDefinition(
        id: "cpu.mc.e.matrix", name: "Matrix Multiply (E-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 4.8e9, rawUnit: "FLOPS", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.e.prime", name: "Prime Sieve (E-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 14.0e6, rawUnit: "primes/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.e.compress", name: "LZ Compression (E-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 1.6e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "cpu.mc.e.sort", name: "Array Sort (E-Core)", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 9.2e6, rawUnit: "elem/s", invertForLatency: false),

      // MARK: CPU SIMD (1)
      BenchmarkTestDefinition(
        id: "cpu.simd", name: "SIMD Vector Ops", subsystem: .cpu,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 45.0e9, rawUnit: "FLOPS", invertForLatency: false),

      // MARK: Memory (3)
      BenchmarkTestDefinition(
        id: "mem.bandwidth", name: "Sequential Bandwidth", subsystem: .memory,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 52.0e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "mem.latency", name: "Random Access Latency", subsystem: .memory,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 95.0, rawUnit: "ns", invertForLatency: true),
      BenchmarkTestDefinition(
        id: "mem.alloc", name: "Allocation Pressure", subsystem: .memory,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 18.0e6, rawUnit: "alloc/s", invertForLatency: false),

      // MARK: Disk I/O (3)
      BenchmarkTestDefinition(
        id: "disk.sequential", name: "Sequential Read/Write", subsystem: .disk,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 2.8e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "disk.random4k", name: "Random 4K IOPS", subsystem: .disk,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 350_000.0, rawUnit: "IOPS", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "disk.mixed", name: "Mixed Workload", subsystem: .disk,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 1.5e9, rawUnit: "B/s", invertForLatency: false),

      // MARK: Network (3)
      BenchmarkTestDefinition(
        id: "net.tcp", name: "TCP Throughput", subsystem: .network,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 28.0e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "net.udp", name: "UDP Throughput", subsystem: .network,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 8.0e9, rawUnit: "B/s", invertForLatency: false),
      BenchmarkTestDefinition(
        id: "net.latency", name: "Connection Latency", subsystem: .network,
        warmupDuration: warmup, scoringDuration: scoring,
        baselineRawValue: 35.0, rawUnit: "us", invertForLatency: true),
    ]
  }()
  // swiftlint:enable function_body_length

  static func tests(for subsystem: BenchmarkSubsystem) -> [BenchmarkTestDefinition] {
    allTests.filter { $0.subsystem == subsystem }
  }
}

// MARK: - Test Result

nonisolated struct BenchmarkTestResult: Identifiable, Sendable {
  let id: String
  let displayName: String
  let subsystem: BenchmarkSubsystem
  let score: Double
  let rawValue: Double
  let rawUnit: String
  let thermalWarning: Bool
  let duration: TimeInterval

  var formattedScore: String {
    if score >= 10000 {
      return String(format: "%.0f", score)
    }
    return String(format: "%.0f", score)
  }

  var formattedRawValue: String {
    if rawValue >= 1_000_000_000 {
      return String(format: "%.1f G%@", rawValue / 1_000_000_000, rawUnit)
    }
    if rawValue >= 1_000_000 {
      return String(format: "%.1f M%@", rawValue / 1_000_000, rawUnit)
    }
    if rawValue >= 1000 {
      return String(format: "%.1f K%@", rawValue / 1000, rawUnit)
    }
    if rawValue >= 10 {
      return String(format: "%.1f %@", rawValue, rawUnit)
    }
    return String(format: "%.2f %@", rawValue, rawUnit)
  }
}

// MARK: - Subsystem Result

nonisolated struct SubsystemResult: Identifiable, Sendable {
  let id: String
  let subsystem: BenchmarkSubsystem
  let testResults: [BenchmarkTestResult]
  let thermalWarning: Bool

  var score: Double {
    let scores = testResults.map(\.score).filter { $0 > 0 }
    guard !scores.isEmpty else { return 0 }
    let logSum = scores.reduce(0.0) { $0 + log($1) }
    return exp(logSum / Double(scores.count))
  }

  var formattedScore: String {
    let s = score
    if s >= 10000 {
      return String(format: "%.0f", s)
    }
    return String(format: "%.0f", s)
  }
}

// MARK: - Hardware Info

nonisolated struct HardwareInfo: Sendable {
  let chipName: String
  let coreLayout: CoreLayout
  let totalMemoryBytes: UInt64
  let diskModel: String
  let macOSVersion: String

  var formattedMemory: String {
    let gb = Double(totalMemoryBytes) / 1_073_741_824
    if gb >= 10 {
      return String(format: "%.0f GB", gb)
    }
    return String(format: "%.1f GB", gb)
  }

  var formattedCores: String {
    "\(coreLayout.performanceCores)P + \(coreLayout.efficiencyCores)E"
  }
}

// MARK: - Benchmark Result

nonisolated struct BenchmarkResult: Identifiable, Sendable {
  let id: UUID
  let timestamp: Date
  let hardwareInfo: HardwareInfo
  let subsystemResults: [SubsystemResult]
  let thermalWarning: Bool
  let totalDuration: TimeInterval
  let wasCancelled: Bool

  var compositeScore: Double {
    subsystemResults.reduce(0.0) { $0 + $1.score }
  }

  var formattedCompositeScore: String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 0
    return formatter.string(from: NSNumber(value: compositeScore)) ?? "0"
  }

  var formattedDuration: String {
    let minutes = Int(totalDuration) / 60
    let seconds = Int(totalDuration) % 60
    if minutes > 0 {
      return "\(minutes)m \(seconds)s"
    }
    return "\(seconds)s"
  }
}

// MARK: - Configuration

nonisolated struct BenchmarkConfiguration: Sendable {
  var enabledSubsystems: Set<BenchmarkSubsystem>

  init(enabledSubsystems: Set<BenchmarkSubsystem> = Set(BenchmarkSubsystem.allCases)) {
    self.enabledSubsystems = enabledSubsystems
  }

  var testDefinitions: [BenchmarkTestDefinition] {
    BenchmarkTestDefinition.allTests.filter { enabledSubsystems.contains($0.subsystem) }
  }

  var estimatedDuration: TimeInterval {
    testDefinitions.reduce(0) { $0 + $1.warmupDuration + $1.scoringDuration }
  }

  var formattedEstimatedDuration: String {
    let total = Int(estimatedDuration)
    let minutes = total / 60
    let seconds = total % 60
    if minutes > 0 {
      return "~\(minutes)m \(seconds)s"
    }
    return "~\(seconds)s"
  }
}

// MARK: - Progress

nonisolated struct BenchmarkProgress: Sendable {
  let currentTestIndex: Int
  let totalTests: Int
  let currentTestName: String
  let currentSubsystem: BenchmarkSubsystem
  let phase: BenchmarkPhase
  let completedResults: [BenchmarkTestResult]

  var overallPercentage: Double {
    guard totalTests > 0 else { return 0 }
    return Double(currentTestIndex) / Double(totalTests) * 100
  }

  var overallFraction: Double {
    guard totalTests > 0 else { return 0 }
    return Double(currentTestIndex) / Double(totalTests)
  }

  var formattedPercentage: String {
    String(format: "%.0f%%", overallPercentage)
  }

  var formattedProgress: String {
    "\(currentTestIndex + 1) of \(totalTests)"
  }
}

// MARK: - Score Computation

nonisolated func computeBenchmarkScore(
  measured: Double, baseline: Double, invertForLatency: Bool
) -> Double {
  if invertForLatency {
    guard measured > 0 else { return 0 }
    return (baseline / measured) * 1000.0
  }
  guard baseline > 0 else { return 0 }
  return (measured / baseline) * 1000.0
}

nonisolated func geometricMean(_ values: [Double]) -> Double {
  let filtered = values.filter { $0 > 0 }
  guard !filtered.isEmpty else { return 0 }
  let logSum = filtered.reduce(0.0) { $0 + log($1) }
  return exp(logSum / Double(filtered.count))
}
