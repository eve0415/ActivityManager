import Darwin
import Foundation

// MARK: - Disk I/O Workloads

extension BenchmarkEngine {

  // MARK: - Sequential Read/Write (1GB, F_NOCACHE)

  func diskSequentialRW(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let fileSize = 1_073_741_824  // 1 GB
    let chunkSize = 1_048_576  // 1 MB
    var thermallyThrottled = false

    // Check available disk space (need at least 2 GB)
    if !hasSufficientDiskSpace(bytes: UInt64(fileSize * 2)) {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    let path = tempFilePath()
    let fd = Darwin.open(path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
    guard fd >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }
    defer {
      Darwin.close(fd)
      Darwin.unlink(path)
    }

    // Bypass OS buffer cache for accurate raw throughput
    _ = fcntl(fd, F_NOCACHE, 1)

    let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 4096)
    defer { buffer.deallocate() }
    memset(buffer, 0xAB, chunkSize)

    // Warmup: one write pass
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    var offset = 0
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      if offset >= fileSize {
        lseek(fd, 0, SEEK_SET)
        offset = 0
      }
      let written = Darwin.write(fd, buffer, chunkSize)
      if written <= 0 { break }
      offset += written
    }

    // Scoring: alternating write and read passes
    var totalBytes: Double = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)
    var iterations = 0

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      // Write pass
      lseek(fd, 0, SEEK_SET)
      var bytesWritten = 0
      while bytesWritten < fileSize && ContinuousClock.now < scoringDeadline && !Task.isCancelled {
        let n = Darwin.write(fd, buffer, chunkSize)
        if n <= 0 { break }
        bytesWritten += n
      }
      totalBytes += Double(bytesWritten)

      guard ContinuousClock.now < scoringDeadline && !Task.isCancelled else { break }

      // Read pass
      lseek(fd, 0, SEEK_SET)
      var bytesRead = 0
      while bytesRead < fileSize && ContinuousClock.now < scoringDeadline && !Task.isCancelled {
        let n = Darwin.read(fd, buffer, chunkSize)
        if n <= 0 { break }
        bytesRead += n
      }
      totalBytes += Double(bytesRead)

      iterations += 1
      if iterations % 2 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    let bytesPerSec = elapsedSec > 0 ? totalBytes / elapsedSec : 0
    return WorkloadMeasurement(
      rawValue: bytesPerSec, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Random 4K IOPS

  func diskRandom4K(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let fileSize = 1_073_741_824  // 1 GB
    let blockSize = 4096
    let maxBlocks = fileSize / blockSize
    var thermallyThrottled = false

    if !hasSufficientDiskSpace(bytes: UInt64(fileSize * 2)) {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    let path = tempFilePath()
    let fd = Darwin.open(path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
    guard fd >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }
    defer {
      Darwin.close(fd)
      Darwin.unlink(path)
    }

    // No F_NOCACHE — OS cache allowed for random IOPS (realistic)

    let buffer = UnsafeMutableRawPointer.allocate(byteCount: blockSize, alignment: 4096)
    defer { buffer.deallocate() }
    memset(buffer, 0xCD, blockSize)

    // Pre-fill file with sequential write
    let chunk = UnsafeMutableRawPointer.allocate(byteCount: 1_048_576, alignment: 4096)
    defer { chunk.deallocate() }
    memset(chunk, 0, 1_048_576)
    var filled = 0
    while filled < fileSize {
      let n = Darwin.write(fd, chunk, 1_048_576)
      if n <= 0 { break }
      filled += n
    }

    // Warmup
    var seed: UInt64 = 0xCAFE_BABE
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1
      let blockIndex = Int(seed % UInt64(maxBlocks))
      let offset = off_t(blockIndex * blockSize)
      pread(fd, buffer, blockSize, offset)
    }

    // Scoring
    var ops = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      seed = seed &* 6_364_136_223_846_793_005 &+ 1
      let blockIndex = Int(seed % UInt64(maxBlocks))
      let offset = off_t(blockIndex * blockSize)

      if ops % 2 == 0 {
        pread(fd, buffer, blockSize, offset)
      } else {
        pwrite(fd, buffer, blockSize, offset)
      }
      ops += 1

      if ops % 10000 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    let iops = elapsedSec > 0 ? Double(ops) / elapsedSec : 0
    return WorkloadMeasurement(
      rawValue: iops, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Mixed Workload (70/30 sequential/random)

  func diskMixed(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let fileSize = 1_073_741_824  // 1 GB
    let seqChunk = 1_048_576  // 1 MB for sequential
    let randBlock = 4096  // 4 KB for random
    let maxRandBlocks = fileSize / randBlock
    var thermallyThrottled = false

    if !hasSufficientDiskSpace(bytes: UInt64(fileSize * 2)) {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    let path = tempFilePath()
    let fd = Darwin.open(path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
    guard fd >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }
    defer {
      Darwin.close(fd)
      Darwin.unlink(path)
    }

    let seqBuffer = UnsafeMutableRawPointer.allocate(byteCount: seqChunk, alignment: 4096)
    let randBuffer = UnsafeMutableRawPointer.allocate(byteCount: randBlock, alignment: 4096)
    defer {
      seqBuffer.deallocate()
      randBuffer.deallocate()
    }
    memset(seqBuffer, 0xEF, seqChunk)
    memset(randBuffer, 0xDC, randBlock)

    // Pre-fill
    var filled = 0
    while filled < fileSize {
      let n = Darwin.write(fd, seqBuffer, seqChunk)
      if n <= 0 { break }
      filled += n
    }

    // Warmup
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    var seqPos: off_t = 0
    var seed: UInt64 = 0xBEEF_CAFE
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      lseek(fd, seqPos, SEEK_SET)
      Darwin.read(fd, seqBuffer, seqChunk)
      seqPos += off_t(seqChunk)
      if seqPos >= off_t(fileSize) { seqPos = 0 }
    }

    // Scoring: 70% sequential, 30% random (modulo 10)
    var totalBytes: Double = 0
    var opIndex = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)
    seqPos = 0

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      let opType = opIndex % 10
      if opType < 7 {
        // Sequential read
        if seqPos >= off_t(fileSize) { seqPos = 0 }
        lseek(fd, seqPos, SEEK_SET)
        let n = Darwin.read(fd, seqBuffer, seqChunk)
        if n > 0 {
          totalBytes += Double(n)
          seqPos += off_t(n)
        }
      } else {
        // Random 4K
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        let blockIndex = Int(seed % UInt64(maxRandBlocks))
        let offset = off_t(blockIndex * randBlock)
        let n = pread(fd, randBuffer, randBlock, offset)
        if n > 0 { totalBytes += Double(n) }
      }

      opIndex += 1
      if opIndex % 5000 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    let bytesPerSec = elapsedSec > 0 ? totalBytes / elapsedSec : 0
    return WorkloadMeasurement(
      rawValue: bytesPerSec, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Disk Helpers

  func tempFilePath() -> String {
    NSTemporaryDirectory() + "benchmark_\(ProcessInfo.processInfo.processIdentifier).tmp"
  }

  func hasSufficientDiskSpace(bytes: UInt64) -> Bool {
    do {
      let attrs = try FileManager.default.attributesOfFileSystem(
        forPath: NSTemporaryDirectory())
      if let freeSpace = attrs[.systemFreeSize] as? UInt64 {
        return freeSpace >= bytes
      }
    } catch {}
    return true  // assume sufficient if we can't check
  }
}
