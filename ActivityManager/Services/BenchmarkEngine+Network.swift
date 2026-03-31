import Darwin
import Foundation

// MARK: - Network Workloads (Loopback)

extension BenchmarkEngine {

  // MARK: - TCP Throughput

  func networkTCPThroughput(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let bufferSize = 65536  // 64 KB send buffer
    var thermallyThrottled = false

    // Create server socket
    let serverFD = socket(AF_INET, SOCK_STREAM, 0)
    guard serverFD >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    var yes: Int32 = 1
    setsockopt(serverFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0  // OS-assigned ephemeral port
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let bindResult = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        bind(serverFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0 else {
      Darwin.close(serverFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    listen(serverFD, 1)

    // Get assigned port
    var boundAddr = sockaddr_in()
    var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        getsockname(serverFD, sa, &addrLen)
      }
    }
    let port = boundAddr.sin_port

    // Connect client
    let clientFD = socket(AF_INET, SOCK_STREAM, 0)
    guard clientFD >= 0 else {
      Darwin.close(serverFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    var connectAddr = sockaddr_in()
    connectAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    connectAddr.sin_family = sa_family_t(AF_INET)
    connectAddr.sin_port = port
    connectAddr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let connectResult = withUnsafePointer(to: &connectAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        connect(clientFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard connectResult == 0 else {
      Darwin.close(clientFD)
      Darwin.close(serverFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    let acceptFD = accept(serverFD, nil, nil)
    guard acceptFD >= 0 else {
      Darwin.close(clientFD)
      Darwin.close(serverFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    // Set non-blocking on accept socket for receiver
    _ = fcntl(acceptFD, F_SETFL, O_NONBLOCK)

    defer {
      Darwin.close(acceptFD)
      Darwin.close(clientFD)
      Darwin.close(serverFD)
    }

    let sendBuffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 64)
    let recvBuffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 64)
    defer {
      sendBuffer.deallocate()
      recvBuffer.deallocate()
    }
    memset(sendBuffer, 0xAA, bufferSize)

    // Warmup
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      let sent = Darwin.send(clientFD, sendBuffer, bufferSize, 0)
      if sent > 0 {
        // Drain receiver
        while recv(acceptFD, recvBuffer, bufferSize, 0) > 0 {}
      }
    }
    // Drain remaining
    while recv(acceptFD, recvBuffer, bufferSize, 0) > 0 {}

    // Scoring
    var totalBytes: Double = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)
    var iterations = 0

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      let sent = Darwin.send(clientFD, sendBuffer, bufferSize, 0)
      if sent > 0 {
        totalBytes += Double(sent)
        // Periodically drain receiver to prevent buffer backup
        if iterations % 100 == 0 {
          while recv(acceptFD, recvBuffer, bufferSize, 0) > 0 {}
        }
      }

      iterations += 1
      if iterations % 10000 == 0 {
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

  // MARK: - UDP Throughput

  func networkUDPThroughput(_ definition: BenchmarkTestDefinition) async -> WorkloadMeasurement {
    let datagramSize = 8192  // 8 KB
    var thermallyThrottled = false

    // Create receiver socket
    let recvFD = socket(AF_INET, SOCK_DGRAM, 0)
    guard recvFD >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let bindResult = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        bind(recvFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0 else {
      Darwin.close(recvFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    var boundAddr = sockaddr_in()
    var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        getsockname(recvFD, sa, &addrLen)
      }
    }
    let port = boundAddr.sin_port

    // Create sender socket
    let sendFD = socket(AF_INET, SOCK_DGRAM, 0)
    guard sendFD >= 0 else {
      Darwin.close(recvFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    // Set non-blocking on receiver
    _ = fcntl(recvFD, F_SETFL, O_NONBLOCK)

    defer {
      Darwin.close(sendFD)
      Darwin.close(recvFD)
    }

    var destAddr = sockaddr_in()
    destAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    destAddr.sin_family = sa_family_t(AF_INET)
    destAddr.sin_port = port
    destAddr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let sendBuffer = UnsafeMutableRawPointer.allocate(byteCount: datagramSize, alignment: 64)
    let recvBuffer = UnsafeMutableRawPointer.allocate(byteCount: datagramSize, alignment: 64)
    defer {
      sendBuffer.deallocate()
      recvBuffer.deallocate()
    }
    memset(sendBuffer, 0xBB, datagramSize)

    // Warmup
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      withUnsafePointer(to: &destAddr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
          _ = sendto(
            sendFD, sendBuffer, datagramSize, 0, sa,
            socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
      // Drain
      while recvfrom(recvFD, recvBuffer, datagramSize, 0, nil, nil) > 0 {}
    }

    // Scoring
    var totalBytes: Double = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)
    var iterations = 0

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      let sent = withUnsafePointer(to: &destAddr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
          sendto(
            sendFD, sendBuffer, datagramSize, 0, sa,
            socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
      if sent > 0 { totalBytes += Double(sent) }

      // Periodically drain receiver
      if iterations % 100 == 0 {
        while recvfrom(recvFD, recvBuffer, datagramSize, 0, nil, nil) > 0 {}
      }

      iterations += 1
      if iterations % 10000 == 0 {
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

  // MARK: - Connection Latency

  func networkConnectionLatency(_ definition: BenchmarkTestDefinition)
    async -> WorkloadMeasurement
  {
    var thermallyThrottled = false

    // Create persistent server
    let serverFD = socket(AF_INET, SOCK_STREAM, 0)
    guard serverFD >= 0 else {
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    var yes: Int32 = 1
    setsockopt(serverFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let bindResult = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        bind(serverFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0 else {
      Darwin.close(serverFD)
      return WorkloadMeasurement(rawValue: 0, elapsed: 0, thermallyThrottled: false)
    }

    listen(serverFD, 128)

    var boundAddr = sockaddr_in()
    var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        getsockname(serverFD, sa, &addrLen)
      }
    }
    let port = boundAddr.sin_port

    defer { Darwin.close(serverFD) }

    // Warmup
    let warmupDeadline = ContinuousClock.now + .seconds(definition.warmupDuration)
    while ContinuousClock.now < warmupDeadline && !Task.isCancelled {
      performTCPRoundTrip(serverFD: serverFD, port: port)
    }

    // Scoring: count connections
    var connections = 0
    let scoringStart = ContinuousClock.now
    let scoringDeadline = scoringStart + .seconds(definition.scoringDuration)

    while ContinuousClock.now < scoringDeadline {
      guard !Task.isCancelled else { break }

      if performTCPRoundTrip(serverFD: serverFD, port: port) {
        connections += 1
      }

      if connections % 5000 == 0 {
        if checkThermalThrottling() { thermallyThrottled = true }
      }
    }

    let elapsed = ContinuousClock.now - scoringStart
    let elapsedSec =
      Double(elapsed.components.seconds)
      + Double(elapsed.components.attoseconds) / 1e18

    // Raw value = microseconds per connection (lower is better)
    let usPerConnection = connections > 0 ? (elapsedSec * 1e6) / Double(connections) : 0

    return WorkloadMeasurement(
      rawValue: usPerConnection, elapsed: elapsedSec, thermallyThrottled: thermallyThrottled)
  }

  // MARK: - Network Helpers

  @discardableResult
  private func performTCPRoundTrip(serverFD: Int32, port: in_port_t) -> Bool {
    let clientFD = socket(AF_INET, SOCK_STREAM, 0)
    guard clientFD >= 0 else { return false }

    var connectAddr = sockaddr_in()
    connectAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    connectAddr.sin_family = sa_family_t(AF_INET)
    connectAddr.sin_port = port
    connectAddr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let result = withUnsafePointer(to: &connectAddr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
        connect(clientFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard result == 0 else {
      Darwin.close(clientFD)
      return false
    }

    let acceptFD = accept(serverFD, nil, nil)
    guard acceptFD >= 0 else {
      Darwin.close(clientFD)
      return false
    }

    // 1-byte round trip
    var byte: UInt8 = 0x42
    Darwin.send(clientFD, &byte, 1, 0)
    var recvByte: UInt8 = 0
    _ = recv(acceptFD, &recvByte, 1, 0)

    Darwin.close(acceptFD)
    Darwin.close(clientFD)
    return true
  }
}
