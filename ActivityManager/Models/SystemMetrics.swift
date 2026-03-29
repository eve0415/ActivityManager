import Foundation

nonisolated struct CoreLayout: Sendable {
    let performanceCores: Int
    let efficiencyCores: Int
    var totalCores: Int { performanceCores + efficiencyCores }
}

// MARK: - Disk I/O Stats

nonisolated struct DiskIOStats: Sendable, Identifiable {
    let id: String              // BSD name (e.g., "disk0")
    let name: String            // Human-readable (e.g., "APPLE SSD AP0512Q")
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    let readOpsPerSec: Double
    let writeOpsPerSec: Double
    let readLatencyMs: Double
    let writeLatencyMs: Double
    let totalBytesRead: UInt64
    let totalBytesWritten: UInt64
    let readHistory: [Double]   // bytes/sec per-disk history
    let writeHistory: [Double]
}

// MARK: - Volume Info

nonisolated struct VolumeInfo: Sendable, Identifiable {
    let id: String              // mount point
    let name: String            // volume name
    let mountPoint: String
    let totalBytes: UInt64
    let usedBytes: UInt64
    let availableBytes: UInt64
    let diskBSDName: String?    // links to DiskIOStats.id
}

// MARK: - Network Interface Info

nonisolated struct NetworkInterfaceInfo: Sendable, Identifiable {
    let id: String              // interface name (e.g., "en0")
    let displayName: String     // "Wi-Fi", "Ethernet", "VPN"
    let interfaceType: String   // "Wi-Fi", "Ethernet", "VPN", "Bridge", etc.

    // Addresses
    let ipv4Address: String?
    let ipv6Address: String?
    let macAddress: String?
    let subnetMask: String?

    // Stats (cumulative since boot)
    let bytesIn: UInt64
    let bytesOut: UInt64
    let packetsIn: UInt64
    let packetsOut: UInt64
    let errorsIn: UInt64
    let errorsOut: UInt64

    // Throughput (computed from deltas)
    let inBytesPerSec: Double
    let outBytesPerSec: Double

    // Per-interface history for chart filtering
    let inHistory: [Double]
    let outHistory: [Double]
}

// MARK: - System Metrics

nonisolated struct SystemMetrics: Sendable {
    // Memory
    let totalMemoryBytes: UInt64
    let usedMemoryBytes: UInt64
    let cachedMemoryBytes: UInt64
    let activeMemoryBytes: UInt64
    let wiredMemoryBytes: UInt64
    let compressedMemoryBytes: UInt64
    let freeMemoryBytes: UInt64

    // CPU
    let cpuUserPercent: Double
    let cpuSystemPercent: Double
    let cpuIdlePercent: Double
    let uptimeSeconds: TimeInterval
    let cpuHistory: [Double]
    let memoryHistory: [Double]
    let perCoreUsage: [Double]
    let perCoreHistory: [[Double]]
    let coreLayout: CoreLayout
    let processCount: Int

    // Disk I/O (aggregate across all disks)
    let diskReadBytesPerSec: Double
    let diskWriteBytesPerSec: Double
    let diskReadHistory: [Double]
    let diskWriteHistory: [Double]
    let diskReadOpsPerSec: Double
    let diskWriteOpsPerSec: Double
    let diskReadLatencyMs: Double
    let diskWriteLatencyMs: Double
    let diskTotalBytesRead: UInt64
    let diskTotalBytesWritten: UInt64
    let perDiskIO: [DiskIOStats]
    let volumes: [VolumeInfo]

    // Network (aggregate across all interfaces)
    let netInBytesPerSec: Double
    let netOutBytesPerSec: Double
    let netInHistory: [Double]
    let netOutHistory: [Double]
    let netPacketsInPerSec: Double
    let netPacketsOutPerSec: Double
    let netTotalBytesIn: UInt64
    let netTotalBytesOut: UInt64
    let netErrorsIn: UInt64
    let netErrorsOut: UInt64
    let networkInterfaces: [NetworkInterfaceInfo]

    // Computed
    var totalCPUPercent: Double {
        cpuUserPercent + cpuSystemPercent
    }

    var memoryPressurePercent: Double {
        guard totalMemoryBytes > 0 else { return 0 }
        return Double(usedMemoryBytes) / Double(totalMemoryBytes) * 100
    }

    var totalDiskBytesPerSec: Double {
        diskReadBytesPerSec + diskWriteBytesPerSec
    }

    var totalNetBytesPerSec: Double {
        netInBytesPerSec + netOutBytesPerSec
    }

    var formattedUptime: String {
        let totalMinutes = Int(uptimeSeconds) / 60
        let minutes = totalMinutes % 60
        let hours = (totalMinutes / 60) % 24
        let days = totalMinutes / 60 / 24

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        }
        return "\(hours)h \(minutes)m"
    }
}
