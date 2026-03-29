import Foundation
import Darwin

// MARK: - libproc bridging
// nonisolated required because SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor

nonisolated private let PROC_PIDTASKINFO: Int32 = 4
nonisolated private let PROC_PIDARCHINFO_FLAVOR: Int32 = 13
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

    private let maxHistoryCount = 150

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNanos = Double(info.numer) / Double(info.denom)
    }

    // MARK: - Public Interface

    func snapshot() -> [ProcessEntry] {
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

        return entries
    }

    func groupedByApp(_ entries: [ProcessEntry], dockAppPIDs: Set<pid_t> = [], currentUserName: String = "") -> [AppGroup] {
        var groups: [String: (info: BundleInfo?, processes: [ProcessEntry])] = [:]

        for entry in entries {
            let bundleInfo = resolveBundleInfo(for: entry, allEntries: entries)
            let key = bundleInfo?.bundleID ?? entry.path

            if groups[key] != nil {
                groups[key]!.processes.append(entry)
            } else {
                groups[key] = (info: bundleInfo, processes: [entry])
            }
        }

        return groups.map { key, value in
            let sortedProcesses = value.processes.sorted { $0.cpuUsage > $1.cpuUsage }
            let totalCPU = sortedProcesses.reduce(0.0) { $0 + $1.cpuUsage }
            let totalMemory = sortedProcesses.reduce(UInt64(0)) { $0 + $1.memoryBytes }
            let totalThreads = sortedProcesses.reduce(Int32(0)) { $0 + $1.threadCount }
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
                totalThreads: totalThreads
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

        let totalCPU = cpuMetrics.user + cpuMetrics.system
        cpuHistory.append(totalCPU)
        if cpuHistory.count > maxHistoryCount {
            cpuHistory.removeFirst(cpuHistory.count - maxHistoryCount)
        }

        let memPressure: Double
        if memoryMetrics.total > 0 {
            memPressure = Double(memoryMetrics.used) / Double(memoryMetrics.total) * 100
        } else {
            memPressure = 0
        }
        memoryHistory.append(memPressure)
        if memoryHistory.count > maxHistoryCount {
            memoryHistory.removeFirst(memoryHistory.count - maxHistoryCount)
        }

        // Per-core history
        let coreCount = cpuMetrics.perCore.count
        if perCoreHistory.count != coreCount {
            perCoreHistory = [[Double]](repeating: [], count: coreCount)
        }
        for i in 0..<coreCount {
            perCoreHistory[i].append(cpuMetrics.perCore[i])
            if perCoreHistory[i].count > maxHistoryCount {
                perCoreHistory[i].removeFirst(perCoreHistory[i].count - maxHistoryCount)
            }
        }

        let free = memoryMetrics.total - memoryMetrics.used - memoryMetrics.cached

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
            processCount: lastProcessCount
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
        let path = String(cString: pathBuffer)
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
        let cpuUsage: Double
        if hasTaskInfo {
            let currentSnapshot = CPUTimeSnapshot(
                totalUser: taskInfo.pti_total_user,
                totalSystem: taskInfo.pti_total_system,
                timestamp: timestamp
            )

            if let previous = previousSnapshots[identity] {
                let cpuDelta = currentSnapshot.totalTime - previous.totalTime
                let wallDelta = Double(timestamp - previous.timestamp) * timebaseNanos
                if wallDelta > 0 {
                    cpuUsage = (Double(cpuDelta) / wallDelta) * 100.0
                } else {
                    cpuUsage = 0
                }
            } else {
                cpuUsage = 0
            }

            previousSnapshots[identity] = currentSnapshot
        } else {
            cpuUsage = 0
        }

        // Get architecture
        let architecture = getArchitecture(pid: pid)

        // Resolve username
        let userName: String
        if let pw = getpwuid(uid) {
            userName = String(cString: pw.pointee.pw_name)
        } else {
            userName = "\(uid)"
        }

        return ProcessEntry(
            id: identity,
            parentID: parentID,
            name: name,
            path: path,
            cpuUsage: cpuUsage,
            memoryBytes: hasTaskInfo ? taskInfo.pti_resident_size : 0,
            threadCount: hasTaskInfo ? taskInfo.pti_threadnum : 0,
            architecture: architecture,
            userName: userName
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

    private func getArchitecture(pid: pid_t) -> String {
        var archInfo = ProcArchInfo()
        let archSize = Int32(MemoryLayout<ProcArchInfo>.size)
        let result = proc_pidinfo(pid, PROC_PIDARCHINFO_FLAVOR, 0, &archInfo, archSize)
        guard result == archSize else { return "unknown" }

        switch archInfo.p_cputype {
        case 0x0100000C: return "arm64"
        case 0x01000007: return "x86_64"
        default: return "unknown"
        }
    }

    // MARK: - Bundle Grouping (3-Tier)

    private func resolveBundleInfo(for entry: ProcessEntry, allEntries: [ProcessEntry]) -> BundleInfo? {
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
                    let parentPath = String(cString: pathBuffer)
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
                    let displayName = bundle.infoDictionary?["CFBundleDisplayName"] as? String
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
                            let displayName = bundle.infoDictionary?["CFBundleDisplayName"] as? String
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

    private func getMemoryMetrics() -> (total: UInt64, used: UInt64, cached: UInt64,
                                         active: UInt64, wired: UInt64, compressed: UInt64) {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return (0, 0, 0, 0, 0, 0)
        }

        let pageSize = UInt64(getpagesize())
        let total = ProcessInfo.processInfo.physicalMemory
        let active = UInt64(stats.active_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let cached = UInt64(stats.inactive_count) * pageSize
        let used = active + wired + compressed

        return (total, used, cached, active, wired, compressed)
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
            let user = UInt64(info[offset + Int(CPU_STATE_USER)]) + UInt64(info[offset + Int(CPU_STATE_NICE)])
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
}
