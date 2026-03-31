import Darwin
import Foundation

// MARK: - Memory Workloads

extension BenchmarkEngine {

  // MARK: - Sequential Bandwidth (256MB memcpy)

  nonisolated func memSequentialBandwidth() -> Double {
    let bufferSize = 256 * 1024 * 1024  // 256 MB
    let src = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 64)
    let dst = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 64)
    defer {
      src.deallocate()
      dst.deallocate()
    }

    // Touch all pages to ensure physical allocation
    memset(src, 0xAA, bufferSize)
    memset(dst, 0, bufferSize)

    memcpy(dst, src, bufferSize)
    return Double(bufferSize)  // bytes per iteration
  }

  // MARK: - Random Access Latency (pointer chase, 16M entries)

  func memRandomLatency(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let count = 16 * 1024 * 1024  // 16M entries = 128MB
    var chain = Array(0..<count)
    var thermallyThrottled = false

    // Sattolo shuffle to create single cycle
    var seed: UInt64 = 0xDEAD_BEEF
    for i in stride(from: count - 1, through: 1, by: -1) {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1
      let j = Int(seed % UInt64(i))  // [0, i-1] for Sattolo
      chain.swapAt(i, j)
    }

    // Warmup
    var index = 0
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline {
      guard !Task.isCancelled else {
        return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
      }
      for _ in 0..<10000 {
        index = chain[index]
      }
    }

    // Scoring: count hops
    var hops: UInt64 = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }
      for _ in 0..<10000 {
        index = chain[index]
      }
      hops += 10000

      if hops % 1_000_000 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    _ = index  // prevent dead code elimination

    // Raw value = nanoseconds per hop (lower is better)
    let nsPerHop = hops > 0 ? (elapsedSec * 1e9) / Double(hops) : 0

    return WorkloadMeasurement(
      rawValue: nsPerHop, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Allocation Pressure (malloc/free burst)

  nonisolated func memAllocationPressure() -> Double {
    let sizes = [64, 256, 1024, 4096, 16384]
    var allocCount = 0

    for size in sizes {
      let ptr = malloc(size)
      if let ptr {
        // Touch memory to ensure real allocation
        memset(ptr, 0xCC, size)
        free(ptr)
        allocCount += 1
      }
    }
    return Double(allocCount)  // allocations per iteration
  }

}
