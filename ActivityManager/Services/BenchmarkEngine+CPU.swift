import Accelerate
import Foundation

// MARK: - CPU Workloads

extension BenchmarkEngine {

  // MARK: - Matrix Multiply (512x512 Double, tiled)

  nonisolated func cpuMatrixMultiply() -> Double {
    let n = 512
    let count = n * n
    var a = [Double](repeating: 0, count: count)
    var b = [Double](repeating: 0, count: count)
    var c = [Double](repeating: 0, count: count)

    for i in 0..<count {
      a[i] = Double(i % 1000) * 0.001
      b[i] = Double((i &* 7 &+ 3) % 1000) * 0.001
    }

    let tile = 32
    for i0 in stride(from: 0, to: n, by: tile) {
      let iEnd = min(i0 + tile, n)
      for j0 in stride(from: 0, to: n, by: tile) {
        let jEnd = min(j0 + tile, n)
        for k0 in stride(from: 0, to: n, by: tile) {
          let kEnd = min(k0 + tile, n)
          for i in i0..<iEnd {
            for k in k0..<kEnd {
              let aik = a[i * n + k]
              for j in j0..<jEnd {
                c[i * n + j] += aik * b[k * n + j]
              }
            }
          }
        }
      }
    }

    _ = c.last  // prevent dead code elimination
    return Double(2 * n * n * n)  // FLOPs per multiply
  }

  // MARK: - Prime Sieve (Eratosthenes, 10M)

  nonisolated func cpuPrimeSieve() -> Double {
    let limit = 10_000_000
    var sieve = [Bool](repeating: true, count: limit + 1)
    sieve[0] = false
    sieve[1] = false

    var i = 2
    while i * i <= limit {
      if sieve[i] {
        var j = i * i
        while j <= limit {
          sieve[j] = false
          j += i
        }
      }
      i += 1
    }

    var count = 0
    for val in sieve where val { count += 1 }
    return Double(count)  // primes found per iteration
  }

  // MARK: - LZ Compression (1MB block, LZ4)

  nonisolated func cpuLZCompress() -> Double {
    let blockSize = 1_048_576  // 1 MB
    var data = Data(count: blockSize)
    // Semi-compressible pattern
    for i in 0..<blockSize {
      data[i] = UInt8((i &* 131 &+ 17) & 0xFF)
    }

    let nsData = data as NSData
    guard let compressed = try? nsData.compressed(using: .lz4) else { return 0 }
    guard (try? compressed.decompressed(using: .lz4)) != nil else { return 0 }

    return Double(blockSize * 2)  // bytes processed (compress + decompress)
  }

  // MARK: - Array Sort (2M UInt64, Fisher-Yates + sort)

  nonisolated func cpuArraySort() -> Double {
    let count = 2_000_000
    var array = [UInt64](repeating: 0, count: count)

    // Fill with pseudo-random via LCG
    var seed: UInt64 = 0x1234_5678
    for i in 0..<count {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      array[i] = seed
    }

    array.sort()
    _ = array.last  // prevent dead code elimination
    return Double(count)  // elements sorted per iteration
  }

  // MARK: - SIMD via Accelerate (1024x1024 cblas_dgemm)

  nonisolated func cpuSIMDMultiply() -> Double {
    let size = 1024
    let n = Int32(size)
    let count = size * size
    var a = [Double](repeating: 0, count: count)
    var b = [Double](repeating: 0, count: count)
    var c = [Double](repeating: 0, count: count)

    for i in 0..<count {
      a[i] = Double(i % 997) * 0.001
      b[i] = Double((i &* 13 &+ 5) % 997) * 0.001
    }

    a.withUnsafeBufferPointer { aPtr in
      b.withUnsafeBufferPointer { bPtr in
        c.withUnsafeMutableBufferPointer { cPtr in
          vDSP_mmulD(
            aPtr.baseAddress!, 1,
            bPtr.baseAddress!, 1,
            cPtr.baseAddress!, 1,
            vDSP_Length(size), vDSP_Length(size), vDSP_Length(size)
          )
        }
      }
    }

    _ = c.last  // prevent dead code elimination
    return Double(2 * Int(n) * Int(n) * Int(n))  // FLOPs
  }
}
