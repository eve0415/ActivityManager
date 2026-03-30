// swiftlint:disable force_unwrapping
import Darwin
import Foundation
import IOKit
import SystemConfiguration

// MARK: - libproc bridging
// nonisolated required because SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor

nonisolated private let PROC_PIDTASKINFO: Int32 = 4
nonisolated private let PROC_PIDARCHINFO_FLAVOR: Int32 = 19
nonisolated private let PROC_PIDPATHINFO_MAXSIZE: UInt32 = 4096

nonisolated private struct ProcTaskInfo {
  var pti_virtual_size: UInt64 = 0
  var pti_resident_size: UInt64 = 0
  var pti_total_user: UInt64 = 0
  var pti_total_system: UInt64 = 0
  var pti_threads_user: UInt64 = 0
  var pti_threads_system: UInt64 = 0
  var pti_policy: Int32 = 0
  var pti_faults: Int32 = 0
  var pti_pageins: Int32 = 0
  var pti_cow_faults: Int32 = 0
  var pti_messages_sent: Int32 = 0
  var pti_messages_received: Int32 = 0
  var pti_syscalls_mach: Int32 = 0
  var pti_syscalls_unix: Int32 = 0
  var pti_csw: Int32 = 0
  var pti_threadnum: Int32 = 0
  var pti_numrunning: Int32 = 0
  var pti_priority: Int32 = 0
}

nonisolated private struct ProcArchInfo {
  var p_cputype: Int32 = 0
  var p_cpusubtype: Int32 = 0
}

// MARK: - Supporting types

nonisolated private struct CPUTimeSnapshot: Sendable {
  let totalUser: UInt64
  let totalSystem: UInt64
  let timestamp: UInt64
  var totalTime: UInt64 { totalUser + totalSystem }
}

nonisolated private struct BundleInfo: Sendable {
  let bundleID: String
  let displayName: String
  let bundlePath: String
}

nonisolated private struct DiskSnapshot: Sendable {
  let bytesRead: UInt64
  let bytesWritten: UInt64
  let opsRead: UInt64
  let opsWrite: UInt64
  let latencyRead: UInt64
  let latencyWrite: UInt64
  let timestamp: TimeInterval
}

nonisolated private struct ProcessDiskSnapshot: Sendable {
  let bytesRead: UInt64
  let bytesWritten: UInt64
  let timestamp: UInt64
}

nonisolated private struct NetSnapshot: Sendable {
  let bytesIn: UInt64
  let bytesOut: UInt64
  let packetsIn: UInt64
  let packetsOut: UInt64
  let timestamp: TimeInterval
}

// MARK: - ProcessMonitor Actor

actor ProcessMonitor {
  private var previousSnapshots: [ProcessEntry.Identity: CPUTimeSnapshot] = [:]
  private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64)?
  private var previousPerCoreTicks: [[UInt64]]?
  private var cpuHistory: [Double] = []
  private var memoryHistory: [Double] = []
  private var perCoreHistory: [[Double]] = []
  private var bundleCache: [String: BundleInfo?] = [:]
  private let timebaseNanos: Double
  private var cachedCoreLayout: CoreLayout?
  private var lastProcessCount: Int = 0

  // Per-process disk I/O rate state
  private var previousProcessDisk: [ProcessEntry.Identity: ProcessDiskSnapshot] = [:]
  private var cachedDiskIOResult: DiskIOResult?
  private var lastSystemDiskRate: Double = 0

  // System disk I/O state
  private var previousDiskStats: [String: DiskSnapshot] = [:]
  private var diskReadHistory: [Double] = []
  private var diskWriteHistory: [Double] = []
  private var perDiskReadHistory: [String: [Double]] = [:]
  private var perDiskWriteHistory: [String: [Double]] = [:]

  // Network state
  private var previousNetStats: [String: NetSnapshot] = [:]
  private var netInHistory: [Double] = []
  private var netOutHistory: [Double] = []
  private var perInterfaceInHistory: [String: [Double]] = [:]
  private var perInterfaceOutHistory: [String: [Double]] = [:]
  private var cachedFriendlyNames: [String: String]?

  private let maxHistoryCount: Int

  init(maxHistoryCount: Int = 150) {
    self.maxHistoryCount = maxHistoryCount
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    self.timebaseNanos = Double(info.numer) / Double(info.denom)
  }

  // MARK: - Public Interface

  func snapshot() -> [ProcessEntry] {
    // Fetch system disk rate first (same-cycle accuracy for Disk % denominator)
    let diskIO = getDiskIOMetrics()
    cachedDiskIOResult = diskIO
    lastSystemDiskRate = diskIO.aggregateReadBytesPerSec + diskIO.aggregateWriteBytesPerSec

    let pids = listAllPIDs()
    var entries: [ProcessEntry] = []
    let currentTimestamp = mach_absolute_time()

    for pid in pids {
      if let entry = processEntry(for: pid, timestamp: currentTimestamp) {
        entries.append(entry)
      }
    }

    // Prune stale snapshots using composite identity (handles PID reuse)
    let currentIdentities = Set(entries.map(\.id))
    previousSnapshots = previousSnapshots.filter { currentIdentities.contains($0.key) }
    previousProcessDisk = previousProcessDisk.filter { currentIdentities.contains($0.key) }

    return entries
  }

  func currentSystemDiskRate() -> Double { lastSystemDiskRate }

  func groupedByApp(
    _ entries: [ProcessEntry], dockAppPIDs: Set<pid_t> = [], currentUserName: String = ""
  ) -> [AppGroup] {
    var groups: [String: (info: BundleInfo?, processes: [ProcessEntry])] = [:]

    for entry in entries {
      let bundleInfo = resolveBundleInfo(for: entry, allEntries: entries)
      let key = bundleInfo?.bundleID ?? entry.path

      if groups[key] != nil {
        groups[key]?.processes.append(entry)
      } else {
        groups[key] = (info: bundleInfo, processes: [entry])
      }
    }

    return groups.map { key, value in
      let sortedProcesses = value.processes.sorted { ($0.cpuUsage ?? 0) > ($1.cpuUsage ?? 0) }
      let measuredCPUs = sortedProcesses.compactMap(\.cpuUsage)
      let totalCPU: Double? = measuredCPUs.isEmpty ? nil : measuredCPUs.reduce(0.0, +)
      let measuredMemory = sortedProcesses.compactMap(\.memoryBytes)
      let totalMemory: UInt64? = measuredMemory.isEmpty ? nil : measuredMemory.reduce(0, +)
      let measuredThreads = sortedProcesses.compactMap(\.threadCount)
      let totalThreads: Int32? = measuredThreads.isEmpty ? nil : measuredThreads.reduce(0, +)
      let measuredDiskRead = sortedProcesses.compactMap(\.diskReadRate)
      let totalDiskReadRate: Double? =
        measuredDiskRead.isEmpty ? nil : measuredDiskRead.reduce(0.0, +)
      let measuredDiskWrite = sortedProcesses.compactMap(\.diskWriteRate)
      let totalDiskWriteRate: Double? =
        measuredDiskWrite.isEmpty ? nil : measuredDiskWrite.reduce(0.0, +)
      let category = classifyGroup(
        bundlePath: value.info?.bundlePath,
        processes: sortedProcesses,
        dockAppPIDs: dockAppPIDs,
        currentUserName: currentUserName
      )
      return AppGroup(
        id: key,
        displayName: value.info?.displayName ?? URL(fileURLWithPath: key).lastPathComponent,
        bundlePath: value.info?.bundlePath,
        category: category,
        processes: sortedProcesses,
        totalCPU: totalCPU,
        totalMemoryBytes: totalMemory,
        totalThreads: totalThreads,
        totalDiskReadRate: totalDiskReadRate,
        totalDiskWriteRate: totalDiskWriteRate
      )
    }
  }

  private func classifyGroup(
    bundlePath: String?,
    processes: [ProcessEntry],
    dockAppPIDs: Set<pid_t>,
    currentUserName: String
  ) -> ProcessCategory {
    // App: has bundle AND at least one process is a Dock app
    if bundlePath != nil {
      let hasDockProcess = processes.contains { dockAppPIDs.contains($0.id.pid) }
      if hasDockProcess {
        return .app
      }
    }

    // Background: owned by current user but not a Dock app
    let isCurrentUser = processes.contains { $0.userName == currentUserName }
    if isCurrentUser {
      return .background
    }

    // System: everything else
    return .system
  }

  func systemMetrics() -> SystemMetrics {
    let memoryMetrics = getMemoryMetrics()
    let cpuMetrics = getCPUMetrics()
    let layout = queryCoreLayout(processorCount: cpuMetrics.perCore.count)
    let diskIO = cachedDiskIOResult ?? getDiskIOMetrics()
    cachedDiskIOResult = nil
    let volumeInfo = getVolumeInfo()
    let networkMetrics = getNetworkMetrics()

    // CPU history
    let totalCPU = cpuMetrics.user + cpuMetrics.system
    cpuHistory.append(totalCPU)
    let cpuExcess = cpuHistory.count - maxHistoryCount
    if cpuExcess > 0 {
      cpuHistory.removeFirst(cpuExcess)
    }

    // Memory history
    let memPressure: Double
    if memoryMetrics.total > 0 {
      memPressure = Double(memoryMetrics.used) / Double(memoryMetrics.total) * 100
    } else {
      memPressure = 0
    }
    memoryHistory.append(memPressure)
    let memExcess = memoryHistory.count - maxHistoryCount
    if memExcess > 0 {
      memoryHistory.removeFirst(memExcess)
    }

    // Per-core history
    let coreCount = cpuMetrics.perCore.count
    if perCoreHistory.count != coreCount {
      perCoreHistory = [[Double]](repeating: [], count: coreCount)
    }
    for i in 0..<coreCount {
      var coreHist = perCoreHistory[i]
      coreHist.append(cpuMetrics.perCore[i])
      let coreExcess = coreHist.count - maxHistoryCount
      if coreExcess > 0 {
        coreHist.removeFirst(coreExcess)
      }
      perCoreHistory[i] = coreHist
    }

    // Disk I/O history
    diskReadHistory.append(diskIO.aggregateReadBytesPerSec)
    let diskReadExcess = diskReadHistory.count - maxHistoryCount
    if diskReadExcess > 0 {
      diskReadHistory.removeFirst(diskReadExcess)
    }
    diskWriteHistory.append(diskIO.aggregateWriteBytesPerSec)
    let diskWriteExcess = diskWriteHistory.count - maxHistoryCount
    if diskWriteExcess > 0 {
      diskWriteHistory.removeFirst(diskWriteExcess)
    }

    // Per-disk history
    for disk in diskIO.perDisk {
      var readHist = perDiskReadHistory[disk.id, default: []]
      readHist.append(disk.readBytesPerSec)
      let readExcess = readHist.count - maxHistoryCount
      if readExcess > 0 {
        readHist.removeFirst(readExcess)
      }
      perDiskReadHistory[disk.id] = readHist

      var writeHist = perDiskWriteHistory[disk.id, default: []]
      writeHist.append(disk.writeBytesPerSec)
      let writeExcess = writeHist.count - maxHistoryCount
      if writeExcess > 0 {
        writeHist.removeFirst(writeExcess)
      }
      perDiskWriteHistory[disk.id] = writeHist
    }

    // Network history
    netInHistory.append(networkMetrics.aggregateInBytesPerSec)
    let netInExcess = netInHistory.count - maxHistoryCount
    if netInExcess > 0 {
      netInHistory.removeFirst(netInExcess)
    }
    netOutHistory.append(networkMetrics.aggregateOutBytesPerSec)
    let netOutExcess = netOutHistory.count - maxHistoryCount
    if netOutExcess > 0 {
      netOutHistory.removeFirst(netOutExcess)
    }

    // Per-interface history
    for iface in networkMetrics.interfaces {
      var inHist = perInterfaceInHistory[iface.id, default: []]
      inHist.append(iface.inBytesPerSec)
      let inExcess = inHist.count - maxHistoryCount
      if inExcess > 0 {
        inHist.removeFirst(inExcess)
      }
      perInterfaceInHistory[iface.id] = inHist

      var outHist = perInterfaceOutHistory[iface.id, default: []]
      outHist.append(iface.outBytesPerSec)
      let outExcess = outHist.count - maxHistoryCount
      if outExcess > 0 {
        outHist.removeFirst(outExcess)
      }
      perInterfaceOutHistory[iface.id] = outHist
    }

    let free = memoryMetrics.total - memoryMetrics.used - memoryMetrics.cached

    // Build per-disk stats with history
    let perDiskStats = diskIO.perDisk.map { disk in
      DiskIOStats(
        id: disk.id,
        name: disk.name,
        readBytesPerSec: disk.readBytesPerSec,
        writeBytesPerSec: disk.writeBytesPerSec,
        readOpsPerSec: disk.readOpsPerSec,
        writeOpsPerSec: disk.writeOpsPerSec,
        readLatencyMs: disk.readLatencyMs,
        writeLatencyMs: disk.writeLatencyMs,
        totalBytesRead: disk.totalBytesRead,
        totalBytesWritten: disk.totalBytesWritten,
        readHistory: perDiskReadHistory[disk.id] ?? [],
        writeHistory: perDiskWriteHistory[disk.id] ?? []
      )
    }

    return SystemMetrics(
      totalMemoryBytes: memoryMetrics.total,
      usedMemoryBytes: memoryMetrics.used,
      cachedMemoryBytes: memoryMetrics.cached,
      activeMemoryBytes: memoryMetrics.active,
      wiredMemoryBytes: memoryMetrics.wired,
      compressedMemoryBytes: memoryMetrics.compressed,
      freeMemoryBytes: free,
      cpuUserPercent: cpuMetrics.user,
      cpuSystemPercent: cpuMetrics.system,
      cpuIdlePercent: cpuMetrics.idle,
      uptimeSeconds: ProcessInfo.processInfo.systemUptime,
      cpuHistory: cpuHistory,
      memoryHistory: memoryHistory,
      perCoreUsage: cpuMetrics.perCore,
      perCoreHistory: perCoreHistory,
      coreLayout: layout,
      processCount: lastProcessCount,
      diskReadBytesPerSec: diskIO.aggregateReadBytesPerSec,
      diskWriteBytesPerSec: diskIO.aggregateWriteBytesPerSec,
      diskReadHistory: diskReadHistory,
      diskWriteHistory: diskWriteHistory,
      diskReadOpsPerSec: diskIO.aggregateReadOpsPerSec,
      diskWriteOpsPerSec: diskIO.aggregateWriteOpsPerSec,
      diskReadLatencyMs: diskIO.aggregateReadLatencyMs,
      diskWriteLatencyMs: diskIO.aggregateWriteLatencyMs,
      diskTotalBytesRead: diskIO.aggregateTotalBytesRead,
      diskTotalBytesWritten: diskIO.aggregateTotalBytesWritten,
      perDiskIO: perDiskStats,
      volumes: volumeInfo,
      netInBytesPerSec: networkMetrics.aggregateInBytesPerSec,
      netOutBytesPerSec: networkMetrics.aggregateOutBytesPerSec,
      netInHistory: netInHistory,
      netOutHistory: netOutHistory,
      netPacketsInPerSec: networkMetrics.aggregatePacketsInPerSec,
      netPacketsOutPerSec: networkMetrics.aggregatePacketsOutPerSec,
      netTotalBytesIn: networkMetrics.aggregateTotalBytesIn,
      netTotalBytesOut: networkMetrics.aggregateTotalBytesOut,
      netErrorsIn: networkMetrics.aggregateErrorsIn,
      netErrorsOut: networkMetrics.aggregateErrorsOut,
      networkInterfaces: networkMetrics.interfaces
    )
  }

  func updateProcessCount(_ count: Int) {
    lastProcessCount = count
  }

  // MARK: - Process Enumeration

  private func listAllPIDs() -> [pid_t] {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return [] }

    let bufferSize = Int(count) * 2
    var buffer = [pid_t](repeating: 0, count: bufferSize)
    let actualCount = proc_listallpids(&buffer, Int32(bufferSize * MemoryLayout<pid_t>.size))
    guard actualCount > 0 else { return [] }

    return Array(buffer.prefix(Int(actualCount)))
  }

  private func processEntry(for pid: pid_t, timestamp: UInt64) -> ProcessEntry? {
    // Get path
    var pathBuffer = [CChar](repeating: 0, count: Int(PROC_PIDPATHINFO_MAXSIZE))
    let pathLength = proc_pidpath(pid, &pathBuffer, PROC_PIDPATHINFO_MAXSIZE)
    guard pathLength > 0 else { return nil }
    let path = pathBuffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    let name = URL(fileURLWithPath: path).lastPathComponent

    // Get PPID, start time, UID via sysctl (needed early for composite identity)
    let (parentID, startTime, uid) = getProcessInfo(pid: pid)
    let identity = ProcessEntry.Identity(pid: pid, startTime: startTime)

    // Get task info
    var taskInfo = ProcTaskInfo()
    let taskInfoSize = Int32(MemoryLayout<ProcTaskInfo>.size)
    let taskResult = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize)

    let hasTaskInfo = taskResult == taskInfoSize

    // Calculate CPU using composite identity key (handles PID reuse)
    // nil = no data (first sample, syscall failure, clock anomaly)
    // 0.0 = genuinely idle
    let cpuUsage: Double?
    let memoryBytes: UInt64?
    let threadCount: Int32?

    if hasTaskInfo {
      let currentSnapshot = CPUTimeSnapshot(
        totalUser: taskInfo.pti_total_user,
        totalSystem: taskInfo.pti_total_system,
        timestamp: timestamp
      )

      if let previous = previousSnapshots[identity] {
        let cpuDelta = currentSnapshot.totalTime - previous.totalTime
        let wallDelta = Double(timestamp - previous.timestamp) * timebaseNanos
        cpuUsage = wallDelta > 0 ? (Double(cpuDelta) / wallDelta) * 100.0 : nil
      } else {
        cpuUsage = nil  // first sample: no delta available
      }

      previousSnapshots[identity] = currentSnapshot
      memoryBytes = taskInfo.pti_resident_size
      threadCount = taskInfo.pti_threadnum
    } else {
      cpuUsage = nil  // syscall failed
      memoryBytes = nil
      threadCount = nil
    }

    // Get architecture
    let architecture = getArchitecture(pid: pid, uid: uid)

    // Resolve username
    let userName: String
    if let passwd = getpwuid(uid) {
      userName = String(cString: passwd.pointee.pw_name)
    } else {
      userName = "\(uid)"
    }

    // Get per-process disk I/O rate via delta
    let (diskBytesRead, diskBytesWritten) = getProcessDiskIO(pid: pid)
    let diskReadRate: Double?
    let diskWriteRate: Double?

    if let bytesRead = diskBytesRead, let bytesWritten = diskBytesWritten {
      let currentDiskSnapshot = ProcessDiskSnapshot(
        bytesRead: bytesRead, bytesWritten: bytesWritten, timestamp: timestamp)

      if let previous = previousProcessDisk[identity] {
        let wallDelta = Double(timestamp - previous.timestamp) * timebaseNanos
        if wallDelta > 0 {
          let elapsedSec = wallDelta / 1_000_000_000
          let readDelta = bytesRead >= previous.bytesRead ? bytesRead - previous.bytesRead : 0
          let writeDelta =
            bytesWritten >= previous.bytesWritten ? bytesWritten - previous.bytesWritten : 0
          diskReadRate = Double(readDelta) / elapsedSec
          diskWriteRate = Double(writeDelta) / elapsedSec
        } else {
          diskReadRate = nil
          diskWriteRate = nil
        }
      } else {
        diskReadRate = nil  // first sample: no delta available
        diskWriteRate = nil
      }

      previousProcessDisk[identity] = currentDiskSnapshot
    } else {
      diskReadRate = nil  // syscall failed
      diskWriteRate = nil
    }

    return ProcessEntry(
      id: identity,
      parentID: parentID,
      name: name,
      path: path,
      cpuUsage: cpuUsage,
      memoryBytes: memoryBytes,
      threadCount: threadCount,
      architecture: architecture,
      userName: userName,
      diskReadRate: diskReadRate,
      diskWriteRate: diskWriteRate
    )
  }

  private func getProcessInfo(pid: pid_t) -> (ppid: pid_t, startTime: TimeInterval, uid: uid_t) {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.size

    let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
    guard result == 0 else { return (0, 0, 0) }

    let ppid = info.kp_eproc.e_ppid
    let startSec = info.kp_proc.p_starttime.tv_sec
    let startUsec = info.kp_proc.p_starttime.tv_usec
    let startTime = TimeInterval(startSec) + TimeInterval(startUsec) / 1_000_000
    let uid = info.kp_eproc.e_ucred.cr_uid

    return (ppid, startTime, uid)
  }

  private func getArchitecture(pid: pid_t, uid: uid_t) -> String {
    var archInfo = ProcArchInfo()
    let archSize = Int32(MemoryLayout<ProcArchInfo>.size)
    let result = proc_pidinfo(pid, PROC_PIDARCHINFO_FLAVOR, 0, &archInfo, archSize)
    guard result == archSize else {
      return (pid == 0 || uid == 0) ? "System" : "\u{2014}"
    }

    switch archInfo.p_cputype {
    case 0x0100_000C: return "Apple"
    case 0x0100_0007: return "Intel"
    default: return "\u{2014}"
    }
  }

  private func getProcessDiskIO(pid: pid_t) -> (read: UInt64?, written: UInt64?) {
    var rusage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &rusage) { ptr in
      ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
        proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
      }
    }
    guard result == 0 else { return (nil, nil) }
    return (rusage.ri_diskio_bytesread, rusage.ri_diskio_byteswritten)
  }

  // MARK: - Bundle Grouping (3-Tier)

  private func resolveBundleInfo(for entry: ProcessEntry, allEntries: [ProcessEntry]) -> BundleInfo?
  {
    if let cached = bundleCache[entry.path] {
      return cached
    }

    // Tier 1: Walk up path looking for .app bundle
    if let info = findBundleInPath(entry.path) {
      bundleCache[entry.path] = info
      return info
    }

    // Tier 2: Walk PPID chain (up to 5 levels)
    var currentPID = entry.parentID
    for _ in 0..<5 {
      guard currentPID > 0 else { break }
      if let parent = allEntries.first(where: { $0.id.pid == currentPID }) {
        if let info = findBundleInPath(parent.path) {
          bundleCache[entry.path] = info
          return info
        }
        currentPID = parent.parentID
      } else {
        var pathBuffer = [CChar](repeating: 0, count: Int(PROC_PIDPATHINFO_MAXSIZE))
        let pathLength = proc_pidpath(currentPID, &pathBuffer, PROC_PIDPATHINFO_MAXSIZE)
        if pathLength > 0 {
          let parentPath = pathBuffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
          if let info = findBundleInPath(parentPath) {
            bundleCache[entry.path] = info
            return info
          }
        }
        let (ppid, _, _) = getProcessInfo(pid: currentPID)
        currentPID = ppid
      }
    }

    // Tier 3: Check if this is an XPC service
    if let info = findXPCServiceBundle(entry.path) {
      bundleCache[entry.path] = info
      return info
    }

    bundleCache[entry.path] = nil
    return nil
  }

  private func findBundleInPath(_ path: String) -> BundleInfo? {
    var url = URL(fileURLWithPath: path)
    var bestMatch: BundleInfo?

    // Walk to outermost .app — handles Electron helpers nested like:
    // Discord.app/Contents/Frameworks/Discord Helper (GPU).app/Contents/MacOS/...
    while url.path != "/" {
      url = url.deletingLastPathComponent()
      if url.pathExtension == "app" {
        if let bundle = Bundle(url: url) {
          let displayName =
            bundle.infoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.infoDictionary?["CFBundleName"] as? String
            ?? url.deletingPathExtension().lastPathComponent
          let bundleID = bundle.bundleIdentifier ?? url.path
          bestMatch = BundleInfo(
            bundleID: bundleID,
            displayName: displayName,
            bundlePath: url.path
          )
        }
      }
    }
    return bestMatch
  }

  private func findXPCServiceBundle(_ path: String) -> BundleInfo? {
    var url = URL(fileURLWithPath: path)
    while url.path != "/" {
      url = url.deletingLastPathComponent()
      if url.pathExtension == "xpc" {
        var appUrl = url
        while appUrl.path != "/" {
          appUrl = appUrl.deletingLastPathComponent()
          if appUrl.pathExtension == "app" {
            if let bundle = Bundle(url: appUrl) {
              let displayName =
                bundle.infoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle.infoDictionary?["CFBundleName"] as? String
                ?? appUrl.deletingPathExtension().lastPathComponent
              let bundleID = bundle.bundleIdentifier ?? appUrl.path
              return BundleInfo(
                bundleID: bundleID,
                displayName: displayName,
                bundlePath: appUrl.path
              )
            }
          }
        }
      }
    }
    return nil
  }

  // MARK: - System Metrics

  private struct MemoryMetrics {
    let total: UInt64
    let used: UInt64
    let cached: UInt64
    let active: UInt64
    let wired: UInt64
    let compressed: UInt64

    static let zero = MemoryMetrics(
      total: 0, used: 0, cached: 0, active: 0, wired: 0, compressed: 0)
  }

  private func getMemoryMetrics() -> MemoryMetrics {
    var stats = vm_statistics64_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

    let result = withUnsafeMutablePointer(to: &stats) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
        host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
      }
    }

    guard result == KERN_SUCCESS else {
      return .zero
    }

    let pageSize = UInt64(getpagesize())
    let total = ProcessInfo.processInfo.physicalMemory
    let active = UInt64(stats.active_count) * pageSize
    let wired = UInt64(stats.wire_count) * pageSize
    let compressed = UInt64(stats.compressor_page_count) * pageSize
    let cached = UInt64(stats.inactive_count) * pageSize
    let used = active + wired + compressed

    return MemoryMetrics(
      total: total, used: used, cached: cached,
      active: active, wired: wired, compressed: compressed)
  }

  private func getCPUMetrics() -> (user: Double, system: Double, idle: Double, perCore: [Double]) {
    var processorCount: natural_t = 0
    var processorInfo: processor_info_array_t?
    var processorInfoCount: mach_msg_type_number_t = 0

    let result = host_processor_info(
      mach_host_self(),
      PROCESSOR_CPU_LOAD_INFO,
      &processorCount,
      &processorInfo,
      &processorInfoCount
    )

    guard result == KERN_SUCCESS, let info = processorInfo else {
      return (0, 0, 100, [])
    }

    defer {
      let size = vm_size_t(processorInfoCount) * vm_size_t(MemoryLayout<integer_t>.size)
      vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
    }

    var totalUser: UInt64 = 0
    var totalSystem: UInt64 = 0
    var totalIdle: UInt64 = 0

    // Capture per-core ticks: [user+nice, system, idle] per core
    var currentPerCoreTicks = [[UInt64]](repeating: [0, 0, 0], count: Int(processorCount))

    for i in 0..<Int(processorCount) {
      let offset = Int(CPU_STATE_MAX) * i
      let user =
        UInt64(info[offset + Int(CPU_STATE_USER)]) + UInt64(info[offset + Int(CPU_STATE_NICE)])
      let system = UInt64(info[offset + Int(CPU_STATE_SYSTEM)])
      let idle = UInt64(info[offset + Int(CPU_STATE_IDLE)])

      totalUser += user
      totalSystem += system
      totalIdle += idle

      currentPerCoreTicks[i] = [user, system, idle]
    }

    // Aggregate CPU percentages
    let userPercent: Double
    let systemPercent: Double
    let idlePercent: Double

    if let previous = previousCPUTicks {
      let deltaUser = totalUser - previous.user
      let deltaSystem = totalSystem - previous.system
      let deltaIdle = totalIdle - previous.idle
      let deltaTotal = Double(deltaUser + deltaSystem + deltaIdle)

      if deltaTotal > 0 {
        userPercent = Double(deltaUser) / deltaTotal * 100
        systemPercent = Double(deltaSystem) / deltaTotal * 100
        idlePercent = Double(deltaIdle) / deltaTotal * 100
      } else {
        userPercent = 0
        systemPercent = 0
        idlePercent = 100
      }
    } else {
      userPercent = 0
      systemPercent = 0
      idlePercent = 100
    }

    // Per-core CPU percentages
    var perCore = [Double](repeating: 0, count: Int(processorCount))
    if let previousPerCore = previousPerCoreTicks, previousPerCore.count == Int(processorCount) {
      for i in 0..<Int(processorCount) {
        let deltaUser = currentPerCoreTicks[i][0] - previousPerCore[i][0]
        let deltaSystem = currentPerCoreTicks[i][1] - previousPerCore[i][1]
        let deltaIdle = currentPerCoreTicks[i][2] - previousPerCore[i][2]
        let deltaTotal = Double(deltaUser + deltaSystem + deltaIdle)
        if deltaTotal > 0 {
          perCore[i] = Double(deltaUser + deltaSystem) / deltaTotal * 100
        }
      }
    }

    previousCPUTicks = (user: totalUser, system: totalSystem, idle: totalIdle)
    previousPerCoreTicks = currentPerCoreTicks

    return (userPercent, systemPercent, idlePercent, perCore)
  }

  private func queryCoreLayout(processorCount: Int) -> CoreLayout {
    if let cached = cachedCoreLayout { return cached }

    var perfCount: Int32 = 0
    var effCount: Int32 = 0
    var size = MemoryLayout<Int32>.size

    let perfResult = sysctlbyname("hw.perflevel0.logicalcpu", &perfCount, &size, nil, 0)
    size = MemoryLayout<Int32>.size
    let effResult = sysctlbyname("hw.perflevel1.logicalcpu", &effCount, &size, nil, 0)

    let layout: CoreLayout
    if perfResult == 0 && effResult == 0 {
      layout = CoreLayout(performanceCores: Int(perfCount), efficiencyCores: Int(effCount))
    } else {
      // Intel or unknown — treat all as performance cores
      layout = CoreLayout(performanceCores: processorCount, efficiencyCores: 0)
    }

    cachedCoreLayout = layout
    return layout
  }

  // MARK: - Disk I/O via IOKit

  private struct DiskIOResult {
    struct PerDisk {
      let id: String
      let name: String
      let readBytesPerSec: Double
      let writeBytesPerSec: Double
      let readOpsPerSec: Double
      let writeOpsPerSec: Double
      let readLatencyMs: Double
      let writeLatencyMs: Double
      let totalBytesRead: UInt64
      let totalBytesWritten: UInt64
    }
    let perDisk: [PerDisk]
    let aggregateReadBytesPerSec: Double
    let aggregateWriteBytesPerSec: Double
    let aggregateReadOpsPerSec: Double
    let aggregateWriteOpsPerSec: Double
    let aggregateReadLatencyMs: Double
    let aggregateWriteLatencyMs: Double
    let aggregateTotalBytesRead: UInt64
    let aggregateTotalBytesWritten: UInt64
  }

  private func getDiskIOMetrics() -> DiskIOResult {
    var iterator: io_iterator_t = 0
    let matching = IOServiceMatching("IOBlockStorageDriver")
    let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
    guard result == KERN_SUCCESS else {
      return DiskIOResult(
        perDisk: [], aggregateReadBytesPerSec: 0, aggregateWriteBytesPerSec: 0,
        aggregateReadOpsPerSec: 0, aggregateWriteOpsPerSec: 0,
        aggregateReadLatencyMs: 0, aggregateWriteLatencyMs: 0,
        aggregateTotalBytesRead: 0, aggregateTotalBytesWritten: 0)
    }
    defer { IOObjectRelease(iterator) }

    var perDisk: [DiskIOResult.PerDisk] = []
    var aggReadBytes: UInt64 = 0
    var aggWriteBytes: UInt64 = 0
    var aggReadOps: UInt64 = 0
    var aggWriteOps: UInt64 = 0
    var aggReadLatency: UInt64 = 0
    var aggWriteLatency: UInt64 = 0

    var service = IOIteratorNext(iterator)
    while service != 0 {
      defer {
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
      }

      guard
        let stats = IORegistryEntryCreateCFProperty(
          service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
          as? [String: Any]
      else { continue }

      let bytesRead = stats["Bytes (Read)"] as? UInt64 ?? 0
      let bytesWritten = stats["Bytes (Write)"] as? UInt64 ?? 0
      let opsRead = stats["Operations (Read)"] as? UInt64 ?? 0
      let opsWrite = stats["Operations (Write)"] as? UInt64 ?? 0
      let latencyRead = stats["Latency Time (Read)"] as? UInt64 ?? 0
      let latencyWrite = stats["Latency Time (Write)"] as? UInt64 ?? 0

      // Get disk name from parent IOMedia
      let diskName = getDiskName(for: service)
      let diskID = getDiskBSDName(for: service) ?? "disk\(perDisk.count)"

      let now = ProcessInfo.processInfo.systemUptime
      let currentSnapshot = DiskSnapshot(
        bytesRead: bytesRead, bytesWritten: bytesWritten,
        opsRead: opsRead, opsWrite: opsWrite,
        latencyRead: latencyRead, latencyWrite: latencyWrite,
        timestamp: now
      )

      var readRate: Double = 0
      var writeRate: Double = 0
      var readOpsRate: Double = 0
      var writeOpsRate: Double = 0
      var readLatMs: Double = 0
      var writeLatMs: Double = 0

      if let previous = previousDiskStats[diskID] {
        let elapsed = now - previous.timestamp
        guard elapsed > 0 else {
          previousDiskStats[diskID] = currentSnapshot
          continue
        }

        let dBytesRead = bytesRead >= previous.bytesRead ? bytesRead - previous.bytesRead : 0
        let dBytesWritten =
          bytesWritten >= previous.bytesWritten ? bytesWritten - previous.bytesWritten : 0
        let dOpsRead = opsRead >= previous.opsRead ? opsRead - previous.opsRead : 0
        let dOpsWrite = opsWrite >= previous.opsWrite ? opsWrite - previous.opsWrite : 0
        let dLatRead = latencyRead >= previous.latencyRead ? latencyRead - previous.latencyRead : 0
        let dLatWrite =
          latencyWrite >= previous.latencyWrite ? latencyWrite - previous.latencyWrite : 0

        // Divide by elapsed seconds for true per-second rates
        readRate = Double(dBytesRead) / elapsed
        writeRate = Double(dBytesWritten) / elapsed
        readOpsRate = Double(dOpsRead) / elapsed
        writeOpsRate = Double(dOpsWrite) / elapsed
        // IOKit latency is in nanoseconds; average per operation
        readLatMs = dOpsRead > 0 ? Double(dLatRead) / Double(dOpsRead) / 1_000_000 : 0
        writeLatMs = dOpsWrite > 0 ? Double(dLatWrite) / Double(dOpsWrite) / 1_000_000 : 0
      }

      previousDiskStats[diskID] = currentSnapshot

      aggReadBytes += bytesRead
      aggWriteBytes += bytesWritten
      aggReadOps += opsRead
      aggWriteOps += opsWrite
      aggReadLatency += latencyRead
      aggWriteLatency += latencyWrite

      perDisk.append(
        DiskIOResult.PerDisk(
          id: diskID, name: diskName,
          readBytesPerSec: readRate, writeBytesPerSec: writeRate,
          readOpsPerSec: readOpsRate, writeOpsPerSec: writeOpsRate,
          readLatencyMs: readLatMs, writeLatencyMs: writeLatMs,
          totalBytesRead: bytesRead, totalBytesWritten: bytesWritten
        ))
    }

    let aggReadRate = perDisk.reduce(0.0) { $0 + $1.readBytesPerSec }
    let aggWriteRate = perDisk.reduce(0.0) { $0 + $1.writeBytesPerSec }
    let aggReadOpsRate = perDisk.reduce(0.0) { $0 + $1.readOpsPerSec }
    let aggWriteOpsRate = perDisk.reduce(0.0) { $0 + $1.writeOpsPerSec }
    let totalOpsRead = perDisk.reduce(0.0) { $0 + $1.readOpsPerSec }
    let totalOpsWrite = perDisk.reduce(0.0) { $0 + $1.writeOpsPerSec }
    let avgReadLat =
      totalOpsRead > 0
      ? perDisk.reduce(0.0) { $0 + $1.readLatencyMs * $1.readOpsPerSec } / totalOpsRead : 0
    let avgWriteLat =
      totalOpsWrite > 0
      ? perDisk.reduce(0.0) { $0 + $1.writeLatencyMs * $1.writeOpsPerSec } / totalOpsWrite : 0

    return DiskIOResult(
      perDisk: perDisk,
      aggregateReadBytesPerSec: aggReadRate, aggregateWriteBytesPerSec: aggWriteRate,
      aggregateReadOpsPerSec: aggReadOpsRate, aggregateWriteOpsPerSec: aggWriteOpsRate,
      aggregateReadLatencyMs: avgReadLat, aggregateWriteLatencyMs: avgWriteLat,
      aggregateTotalBytesRead: aggReadBytes, aggregateTotalBytesWritten: aggWriteBytes
    )
  }

  private func getDiskName(for service: io_object_t) -> String {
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
      // Try the parent's Product Name
      if let name = IORegistryEntryCreateCFProperty(
        parent, "Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
      {
        return name
      }
    }
    return "Disk"
  }

  private func getDiskBSDName(for service: io_object_t) -> String? {
    var parent: io_object_t = 0
    if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
      defer { IOObjectRelease(parent) }
      if let name = IORegistryEntryCreateCFProperty(
        parent, "BSD Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
      {
        return name
      }
    }
    return nil
  }

  // MARK: - Disk Space via statfs

  private func getVolumeInfo() -> [VolumeInfo] {
    var buf: UnsafeMutablePointer<statfs>?
    let count = getmntinfo(&buf, MNT_NOWAIT)
    guard count > 0, let mounts = buf else { return [] }

    let hiddenPrefixes = [
      "/System/Volumes/Preboot",
      "/System/Volumes/Recovery",
      "/System/Volumes/VM",
      "/System/Volumes/Update",
      "/System/Volumes/xarts",
      "/System/Volumes/iSCPreboot",
      "/private/var/vm",
      "/dev",
    ]

    let allowedFSTypes: Set<String> = [
      "apfs", "hfs", "msdos", "exfat", "ntfs", "smbfs", "nfs", "ext4",
    ]

    var volumes: [VolumeInfo] = []
    for idx in 0..<Int(count) {
      let entry = mounts[idx]
      let mountPoint = withUnsafePointer(to: entry.f_mntonname) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
      }
      let fsType = withUnsafePointer(to: entry.f_fstypename) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
      }
      let deviceName = withUnsafePointer(to: entry.f_mntfromname) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
      }

      // Skip hidden system volumes
      if hiddenPrefixes.contains(where: { mountPoint.hasPrefix($0) }) { continue }
      if !allowedFSTypes.contains(fsType) { continue }
      if entry.f_blocks == 0 { continue }

      let blockSize = UInt64(entry.f_bsize)
      let totalBytes = UInt64(entry.f_blocks) * blockSize
      let availableBytes = UInt64(entry.f_bavail) * blockSize
      let usedBytes = totalBytes - (UInt64(entry.f_bfree) * blockSize)

      // Extract volume name from mount point
      let name: String
      if mountPoint == "/" {
        name = "Macintosh HD"
      } else {
        name = URL(fileURLWithPath: mountPoint).lastPathComponent
      }

      // Extract BSD device name for linking (e.g., "/dev/disk3s5" -> "disk3")
      let bsdName: String?
      if deviceName.hasPrefix("/dev/") {
        let devComponent = String(deviceName.dropFirst(5))  // "disk3s5"
        // Extract root disk (strip slice): "disk3s5" -> "disk3"
        if let range = devComponent.range(of: "s\\d+$", options: .regularExpression) {
          bsdName = String(devComponent[devComponent.startIndex..<range.lowerBound])
        } else {
          bsdName = devComponent
        }
      } else {
        bsdName = nil
      }

      volumes.append(
        VolumeInfo(
          id: mountPoint,
          name: name,
          mountPoint: mountPoint,
          totalBytes: totalBytes,
          usedBytes: usedBytes,
          availableBytes: availableBytes,
          diskBSDName: bsdName
        ))
    }

    return volumes
  }

  // MARK: - Network Stats via sysctl

  private struct NetworkResult {
    let interfaces: [NetworkInterfaceInfo]
    let aggregateInBytesPerSec: Double
    let aggregateOutBytesPerSec: Double
    let aggregatePacketsInPerSec: Double
    let aggregatePacketsOutPerSec: Double
    let aggregateTotalBytesIn: UInt64
    let aggregateTotalBytesOut: UInt64
    let aggregateErrorsIn: UInt64
    let aggregateErrorsOut: UInt64
  }

  private func getNetworkMetrics() -> NetworkResult {
    let rawStats = getRawNetworkStats()
    let addresses = getInterfaceAddresses()
    let friendlyNames = getFriendlyInterfaceNames()

    var interfaces: [NetworkInterfaceInfo] = []
    var perIfacePacketRates: [String: (pktIn: Double, pktOut: Double)] = [:]

    for (name, stats) in rawStats {
      // Filter: only interfaces with non-zero traffic
      guard stats.bytesIn + stats.bytesOut > 0 else { continue }

      let now = ProcessInfo.processInfo.systemUptime
      let current = NetSnapshot(
        bytesIn: stats.bytesIn, bytesOut: stats.bytesOut,
        packetsIn: stats.packetsIn, packetsOut: stats.packetsOut,
        timestamp: now
      )

      var inRate: Double = 0
      var outRate: Double = 0
      var pktInRate: Double = 0
      var pktOutRate: Double = 0

      if let previous = previousNetStats[name] {
        let elapsed = now - previous.timestamp
        if elapsed > 0 {
          let dIn = stats.bytesIn >= previous.bytesIn ? stats.bytesIn - previous.bytesIn : 0
          let dOut = stats.bytesOut >= previous.bytesOut ? stats.bytesOut - previous.bytesOut : 0
          let dPktIn =
            stats.packetsIn >= previous.packetsIn ? stats.packetsIn - previous.packetsIn : 0
          let dPktOut =
            stats.packetsOut >= previous.packetsOut ? stats.packetsOut - previous.packetsOut : 0
          inRate = Double(dIn) / elapsed
          outRate = Double(dOut) / elapsed
          pktInRate = Double(dPktIn) / elapsed
          pktOutRate = Double(dPktOut) / elapsed
        }
      }

      previousNetStats[name] = current
      perIfacePacketRates[name] = (pktIn: pktInRate, pktOut: pktOutRate)

      let displayName = friendlyNames[name] ?? inferInterfaceType(name)
      let ifType = inferInterfaceType(name)
      let addr = addresses[name]

      interfaces.append(
        NetworkInterfaceInfo(
          id: name,
          displayName: displayName,
          interfaceType: ifType,
          ipv4Address: addr?.ipv4,
          ipv6Address: addr?.ipv6,
          macAddress: addr?.mac,
          subnetMask: addr?.subnet,
          bytesIn: stats.bytesIn,
          bytesOut: stats.bytesOut,
          packetsIn: stats.packetsIn,
          packetsOut: stats.packetsOut,
          errorsIn: stats.errorsIn,
          errorsOut: stats.errorsOut,
          inBytesPerSec: inRate,
          outBytesPerSec: outRate,
          inHistory: perInterfaceInHistory[name] ?? [],
          outHistory: perInterfaceOutHistory[name] ?? []
        ))
    }

    // Sort by total traffic descending
    interfaces.sort { ($0.bytesIn + $0.bytesOut) > ($1.bytesIn + $1.bytesOut) }

    // Aggregate from per-interface rates already computed above
    let aggIn = interfaces.reduce(0.0) { $0 + $1.inBytesPerSec }
    let aggOut = interfaces.reduce(0.0) { $0 + $1.outBytesPerSec }
    let aggPktInRate = perIfacePacketRates.values.reduce(0.0) { $0 + $1.pktIn }
    let aggPktOutRate = perIfacePacketRates.values.reduce(0.0) { $0 + $1.pktOut }
    let aggTotalIn = interfaces.reduce(UInt64(0)) { $0 + $1.bytesIn }
    let aggTotalOut = interfaces.reduce(UInt64(0)) { $0 + $1.bytesOut }
    let aggErrorsIn = interfaces.reduce(UInt64(0)) { $0 + $1.errorsIn }
    let aggErrorsOut = interfaces.reduce(UInt64(0)) { $0 + $1.errorsOut }

    return NetworkResult(
      interfaces: interfaces,
      aggregateInBytesPerSec: aggIn,
      aggregateOutBytesPerSec: aggOut,
      aggregatePacketsInPerSec: aggPktInRate,
      aggregatePacketsOutPerSec: aggPktOutRate,
      aggregateTotalBytesIn: aggTotalIn,
      aggregateTotalBytesOut: aggTotalOut,
      aggregateErrorsIn: aggErrorsIn,
      aggregateErrorsOut: aggErrorsOut
    )
  }

  private struct RawNetStats {
    let bytesIn: UInt64
    let bytesOut: UInt64
    let packetsIn: UInt64
    let packetsOut: UInt64
    let errorsIn: UInt64
    let errorsOut: UInt64
  }

  private func getRawNetworkStats() -> [String: RawNetStats] {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    var len: Int = 0

    guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return [:] }

    var buf = [UInt8](repeating: 0, count: len)
    guard sysctl(&mib, UInt32(mib.count), &buf, &len, nil, 0) == 0 else { return [:] }

    var result: [String: RawNetStats] = [:]
    var offset = 0

    while offset < len {
      let msgPtr = buf.withUnsafeBufferPointer { bufPtr in
        (bufPtr.baseAddress! + offset).withMemoryRebound(to: if_msghdr.self, capacity: 1) {
          $0.pointee
        }
      }

      if Int32(msgPtr.ifm_type) == RTM_IFINFO2 {
        let msg2 = buf.withUnsafeBufferPointer { bufPtr in
          (bufPtr.baseAddress! + offset).withMemoryRebound(to: if_msghdr2.self, capacity: 1) {
            $0.pointee
          }
        }

        // Get interface name
        var ifName = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        if_indextoname(UInt32(msg2.ifm_index), &ifName)
        let name = ifName.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }

        if !name.isEmpty {
          result[name] = RawNetStats(
            bytesIn: UInt64(msg2.ifm_data.ifi_ibytes),
            bytesOut: UInt64(msg2.ifm_data.ifi_obytes),
            packetsIn: UInt64(msg2.ifm_data.ifi_ipackets),
            packetsOut: UInt64(msg2.ifm_data.ifi_opackets),
            errorsIn: UInt64(msg2.ifm_data.ifi_ierrors),
            errorsOut: UInt64(msg2.ifm_data.ifi_oerrors)
          )
        }
      }

      let msgLen = Int(msgPtr.ifm_msglen)
      guard msgLen > 0 else { break }
      offset += msgLen
    }

    return result
  }

  // MARK: - Interface Metadata

  private struct InterfaceAddresses {
    let ipv4: String?
    let ipv6: String?
    let mac: String?
    let subnet: String?
  }

  private func getInterfaceAddresses() -> [String: InterfaceAddresses] {
    var addrs: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&addrs) == 0, let firstAddr = addrs else { return [:] }
    defer { freeifaddrs(addrs) }

    var ipv4Map: [String: String] = [:]
    var ipv6Map: [String: String] = [:]
    var macMap: [String: String] = [:]
    var subnetMap: [String: String] = [:]

    var current: UnsafeMutablePointer<ifaddrs>? = firstAddr
    while let addr = current {
      let name = String(cString: addr.pointee.ifa_name)
      let family = addr.pointee.ifa_addr.pointee.sa_family

      if family == UInt8(AF_INET) {
        // IPv4
        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(
          addr.pointee.ifa_addr, socklen_t(MemoryLayout<sockaddr_in>.size),
          &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0
        {
          ipv4Map[name] = hostname.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        }
        // Subnet mask
        if let netmask = addr.pointee.ifa_netmask {
          var maskHost = [CChar](repeating: 0, count: Int(NI_MAXHOST))
          if getnameinfo(
            netmask, socklen_t(MemoryLayout<sockaddr_in>.size),
            &maskHost, socklen_t(maskHost.count), nil, 0, NI_NUMERICHOST) == 0
          {
            subnetMap[name] = maskHost.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
          }
        }
      } else if family == UInt8(AF_INET6) {
        // IPv6
        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(
          addr.pointee.ifa_addr, socklen_t(MemoryLayout<sockaddr_in6>.size),
          &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0
        {
          let ipv6Str = hostname.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
          // Prefer global over link-local
          if let existing = ipv6Map[name], !existing.hasPrefix("fe80") {
            // keep existing global
          } else {
            ipv6Map[name] = ipv6Str
          }
        }
      } else if family == UInt8(AF_LINK) {
        // MAC address from sockaddr_dl
        let sdl = addr.pointee.ifa_addr.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) {
          $0.pointee
        }
        let nlen = Int(sdl.sdl_nlen)
        let alen = Int(sdl.sdl_alen)
        if alen == 6 {
          var sdlCopy = sdl
          let macBytes = withUnsafePointer(to: &sdlCopy.sdl_data) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: nlen + alen) { dataPtr in
              (0..<alen).map { dataPtr[nlen + $0] }
            }
          }
          let macStr = macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
          if macStr != "00:00:00:00:00:00" {
            macMap[name] = macStr
          }
        }
      }

      current = addr.pointee.ifa_next
    }

    var result: [String: InterfaceAddresses] = [:]
    let allNames = Set(Array(ipv4Map.keys) + Array(ipv6Map.keys) + Array(macMap.keys))
    for name in allNames {
      result[name] = InterfaceAddresses(
        ipv4: ipv4Map[name],
        ipv6: ipv6Map[name],
        mac: macMap[name],
        subnet: subnetMap[name]
      )
    }
    return result
  }

  private func getFriendlyInterfaceNames() -> [String: String] {
    if let cached = cachedFriendlyNames { return cached }

    var names: [String: String] = [:]

    if let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
      for iface in interfaces {
        if let bsdName = SCNetworkInterfaceGetBSDName(iface) as String?,
          let displayName = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?
        {
          names[bsdName] = displayName
        }
      }
    }

    cachedFriendlyNames = names
    return names
  }

  private func inferInterfaceType(_ name: String) -> String {
    if name.hasPrefix("en") { return "Ethernet" }
    if name.hasPrefix("utun") { return "VPN" }
    if name.hasPrefix("ipsec") { return "VPN" }
    if name.hasPrefix("bridge") { return "Bridge" }
    if name == "awdl0" { return "AirDrop" }
    if name == "llw0" { return "Low Latency WLAN" }
    if name == "lo0" { return "Loopback" }
    if name.hasPrefix("ap") { return "Access Point" }
    if name.hasPrefix("gif") { return "Tunnel" }
    if name.hasPrefix("stf") { return "6to4" }
    return name
  }
}
