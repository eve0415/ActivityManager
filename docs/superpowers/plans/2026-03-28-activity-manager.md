# ActivityManager Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a native macOS process monitor that groups child processes under their parent `.app` bundle with expandable drill-down, system metrics sparklines, a detail inspector sidebar, and a full settings suite.

**Architecture:** MVVM with Observation framework. `ProcessMonitor` actor handles all syscalls and grouping logic. `ProcessListViewModel` (`@Observable @MainActor`) drives the UI with damped sort stability and icon caching. Views use native SwiftUI components exclusively (NavigationSplitView, LazyVStack, Charts, Gauge, Form). LazyVStack is used instead of Table because Table doesn't support expandable row groups natively.

**Tech Stack:** Swift 6, SwiftUI, Observation, Swift Charts, ServiceManagement, Darwin/libproc, mach kernel APIs

**Spec:** `docs/superpowers/specs/2026-03-28-activity-manager-design.md`

**Build environment:** macOS only. The dev container (Linux/Swift 6.2) is for editing. All builds and tests require macOS with Xcode 26.3. Commands prefixed with `# macOS only` cannot run in the container.

---

## File Map

### New files to create:

| File | Responsibility |
|---|---|
| `.gitignore` | Xcode/Swift ignore patterns |
| `ActivityManager/Models/ProcessEntry.swift` | Single process data model with composite PID+startTime identity |
| `ActivityManager/Models/AppGroup.swift` | Aggregated app group with computed totals |
| `ActivityManager/Models/SystemMetrics.swift` | System-wide CPU/memory/uptime stats with history |
| `ActivityManager/Models/SortOrder.swift` | Sort order enum and formatting helpers |
| `ActivityManager/Services/ProcessMonitor.swift` | Actor: libproc/sysctl/mach APIs, CPU delta, grouping |
| `ActivityManager/ViewModels/ProcessListViewModel.swift` | @Observable @MainActor, refresh loop, icon cache, filtering |
| `ActivityManager/Views/SystemOverviewBar.swift` | CPU/memory gauges + sparklines + uptime |
| `ActivityManager/Views/AppGroupRow.swift` | Expandable row for app groups in table |
| `ActivityManager/Views/ProcessInspectorView.swift` | Detail sidebar panel |
| `ActivityManager/Views/SettingsView.swift` | Preferences window with General + Columns tabs |
| `ActivityManager/Views/Components/MetricGauge.swift` | Reusable gauge bar component |
| `ActivityManager/Views/Components/StatCell.swift` | Right-aligned monospaced stat column |
| `ActivityManagerTests/ProcessEntryTests.swift` | Model unit tests |
| `ActivityManagerTests/AppGroupTests.swift` | Grouping and aggregation tests |
| `ActivityManagerTests/ProcessMonitorTests.swift` | Integration tests for syscall layer |
| `ActivityManagerTests/ProcessListViewModelTests.swift` | ViewModel logic tests |

### Existing files to modify:

| File | Change |
|---|---|
| `ActivityManager.xcodeproj/project.pbxproj` | Swift 6, disable sandbox |
| `ActivityManager/ActivityManagerApp.swift` | Add @State ViewModel, Settings scene |
| `ActivityManager/ContentView.swift` | Replace boilerplate with NavigationSplitView layout |
| `ActivityManagerTests/ActivityManagerTests.swift` | Remove boilerplate, or leave as-is |

---

## Task 1: Project Configuration

**Files:**
- Create: `.gitignore`
- Modify: `ActivityManager.xcodeproj/project.pbxproj`

- [ ] **Step 1: Create .gitignore**

```gitignore
# Xcode
build/
DerivedData/
*.xcuserdata
*.xcworkspace/xcuserdata/
*.pbxuser
*.mode1v3
*.mode2v3
*.perspectivev3
xcuserdata/

# Swift Package Manager
.build/
Packages/

# macOS
.DS_Store
.AppleDouble
.LSOverride

# CocoaPods
Pods/

# Compiled
*.o
*.dSYM
```

- [ ] **Step 2: Update Xcode project build settings**

In `ActivityManager.xcodeproj/project.pbxproj`, make these changes:

1. Change `SWIFT_VERSION = 5.0` to `SWIFT_VERSION = 6.0` (in both Debug and Release configurations for the main target)
2. Change `ENABLE_APP_SANDBOX = YES` to `ENABLE_APP_SANDBOX = NO` (in both Debug and Release configurations)
3. Remove `ENABLE_USER_SELECTED_FILES = readonly` (no longer needed without sandbox)
4. Remove `REGISTER_APP_GROUPS = YES` (no longer needed without sandbox)

These are in the `buildSettings` dictionaries for the `ActivityManager` target (NOT the test targets).

- [ ] **Step 3: Verify build**

```bash
# macOS only
cd /workspaces/ActivityManager
xcodebuild -scheme ActivityManager -configuration Debug build 2>&1 | tail -5
```

Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 4: Commit**

```bash
git add .gitignore ActivityManager.xcodeproj/project.pbxproj
git commit -m "chore: configure Swift 6, disable App Sandbox, add .gitignore"
```

---

## Task 2: Data Models

**Files:**
- Create: `ActivityManager/Models/ProcessEntry.swift`
- Create: `ActivityManager/Models/AppGroup.swift`
- Create: `ActivityManager/Models/SystemMetrics.swift`
- Create: `ActivityManager/Models/SortOrder.swift`
- Create: `ActivityManagerTests/ProcessEntryTests.swift`
- Create: `ActivityManagerTests/AppGroupTests.swift`

- [ ] **Step 1: Create ProcessEntry model**

Create `ActivityManager/Models/ProcessEntry.swift`:

```swift
import Foundation

struct ProcessEntry: Identifiable, Hashable, Sendable {
    struct Identity: Hashable, Sendable {
        let pid: pid_t
        let startTime: TimeInterval
    }

    let id: Identity
    let parentID: pid_t
    let name: String
    let path: String
    let cpuUsage: Double
    let memoryBytes: UInt64
    let threadCount: Int32
    let architecture: String
    let userName: String

    var memoryMB: Double { Double(memoryBytes) / 1_048_576 }

    var formattedCPU: String {
        if cpuUsage < 0.1 { return "\u{2014}" }
        if cpuUsage >= 100 { return String(format: "%.0f%%", cpuUsage) }
        return String(format: "%.1f%%", cpuUsage)
    }

    var formattedMemory: String {
        formatBytes(memoryBytes, binary: false)
    }

    func formattedMemory(binary: Bool) -> String {
        formatBytes(memoryBytes, binary: binary)
    }
}

func formatBytes(_ bytes: UInt64, binary: Bool) -> String {
    let mb: Double
    let gb: Double
    let mbLabel: String
    let gbLabel: String

    if binary {
        mb = Double(bytes) / 1_048_576
        gb = Double(bytes) / 1_073_741_824
        mbLabel = "MiB"
        gbLabel = "GiB"
    } else {
        mb = Double(bytes) / 1_000_000
        gb = Double(bytes) / 1_000_000_000
        mbLabel = "MB"
        gbLabel = "GB"
    }

    if gb >= 1.0 {
        return String(format: "%.1f %@", gb, gbLabel)
    }
    return String(format: "%.0f %@", mb, mbLabel)
}
```

- [ ] **Step 2: Create AppGroup model**

Create `ActivityManager/Models/AppGroup.swift`:

```swift
import Foundation

struct AppGroup: Identifiable, Sendable {
    let id: String
    let displayName: String
    let bundlePath: String?
    var processes: [ProcessEntry]

    var totalCPU: Double {
        processes.reduce(0) { $0 + $1.cpuUsage }
    }

    var totalMemoryBytes: UInt64 {
        processes.reduce(0) { $0 + $1.memoryBytes }
    }

    var totalMemoryMB: Double {
        Double(totalMemoryBytes) / 1_048_576
    }

    var totalThreads: Int32 {
        processes.reduce(0) { $0 + $1.threadCount }
    }

    var processCount: Int {
        processes.count
    }

    var formattedCPU: String {
        if totalCPU < 0.1 { return "\u{2014}" }
        if totalCPU >= 100 { return String(format: "%.0f%%", totalCPU) }
        return String(format: "%.1f%%", totalCPU)
    }

    var formattedMemory: String {
        formatBytes(totalMemoryBytes, binary: false)
    }

    func formattedMemory(binary: Bool) -> String {
        formatBytes(totalMemoryBytes, binary: binary)
    }
}
```

- [ ] **Step 3: Create SystemMetrics model**

Create `ActivityManager/Models/SystemMetrics.swift`:

```swift
import Foundation

struct SystemMetrics: Sendable {
    let totalMemoryBytes: UInt64
    let usedMemoryBytes: UInt64
    let cachedMemoryBytes: UInt64
    let activeMemoryBytes: UInt64
    let wiredMemoryBytes: UInt64
    let compressedMemoryBytes: UInt64
    let cpuUserPercent: Double
    let cpuSystemPercent: Double
    let cpuIdlePercent: Double
    let uptimeSeconds: TimeInterval
    let cpuHistory: [Double]
    let memoryHistory: [Double]

    var totalCPUPercent: Double {
        cpuUserPercent + cpuSystemPercent
    }

    var memoryPressurePercent: Double {
        guard totalMemoryBytes > 0 else { return 0 }
        return Double(usedMemoryBytes) / Double(totalMemoryBytes) * 100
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
```

- [ ] **Step 4: Create SortOrder enum**

Create `ActivityManager/Models/SortOrder.swift`:

```swift
import Foundation

enum SortOrder: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case memory = "Memory"
    case name = "Name"
    case processes = "Processes"

    var id: String { rawValue }
}
```

- [ ] **Step 5: Write model tests**

Create `ActivityManagerTests/ProcessEntryTests.swift`:

```swift
import Testing
@testable import ActivityManager

@Suite("ProcessEntry")
struct ProcessEntryTests {
    @Test func formattedCPUShowsDashBelowThreshold() {
        let entry = makeEntry(cpu: 0.05)
        #expect(entry.formattedCPU == "\u{2014}")
    }

    @Test func formattedCPUShowsOneDecimalForNormalValues() {
        let entry = makeEntry(cpu: 45.3)
        #expect(entry.formattedCPU == "45.3%")
    }

    @Test func formattedCPUShowsNoDecimalAbove100() {
        let entry = makeEntry(cpu: 234.7)
        #expect(entry.formattedCPU == "235%")
    }

    @Test func memoryMBCalculation() {
        let entry = makeEntry(memoryBytes: 104_857_600) // 100 MiB
        #expect(entry.memoryMB == 100.0)
    }

    @Test func formattedMemoryDecimal() {
        let entry = makeEntry(memoryBytes: 2_500_000_000)
        #expect(entry.formattedMemory(binary: false) == "2.5 GB")
    }

    @Test func formattedMemoryBinary() {
        let entry = makeEntry(memoryBytes: 2_147_483_648)
        #expect(entry.formattedMemory(binary: true) == "2.0 GiB")
    }

    @Test func identityUsesCompositeKey() {
        let a = ProcessEntry.Identity(pid: 123, startTime: 1000)
        let b = ProcessEntry.Identity(pid: 123, startTime: 2000)
        #expect(a != b)
    }

    private func makeEntry(
        pid: pid_t = 1,
        cpu: Double = 0,
        memoryBytes: UInt64 = 0
    ) -> ProcessEntry {
        ProcessEntry(
            id: .init(pid: pid, startTime: 0),
            parentID: 0,
            name: "test",
            path: "/usr/bin/test",
            cpuUsage: cpu,
            memoryBytes: memoryBytes,
            threadCount: 1,
            architecture: "arm64",
            userName: "root"
        )
    }
}
```

Create `ActivityManagerTests/AppGroupTests.swift`:

```swift
import Testing
@testable import ActivityManager

@Suite("AppGroup")
struct AppGroupTests {
    @Test func totalCPUAggregatesAllProcesses() {
        let group = makeGroup(cpuValues: [10.0, 20.0, 30.0])
        #expect(group.totalCPU == 60.0)
    }

    @Test func totalMemoryAggregatesAllProcesses() {
        let group = makeGroup(memoryValues: [100_000, 200_000, 300_000])
        #expect(group.totalMemoryBytes == 600_000)
    }

    @Test func totalThreadsAggregatesAllProcesses() {
        let group = makeGroup(threadValues: [5, 10, 3])
        #expect(group.totalThreads == 18)
    }

    @Test func processCountReturnsCorrectValue() {
        let group = makeGroup(cpuValues: [1.0, 2.0])
        #expect(group.processCount == 2)
    }

    @Test func formattedCPUShowsDashWhenAllZero() {
        let group = makeGroup(cpuValues: [0.0, 0.0])
        #expect(group.formattedCPU == "\u{2014}")
    }

    private func makeGroup(
        cpuValues: [Double] = [0],
        memoryValues: [UInt64]? = nil,
        threadValues: [Int32]? = nil
    ) -> AppGroup {
        let processes = cpuValues.enumerated().map { index, cpu in
            ProcessEntry(
                id: .init(pid: pid_t(index + 1), startTime: 0),
                parentID: 0,
                name: "proc\(index)",
                path: "/usr/bin/proc\(index)",
                cpuUsage: cpu,
                memoryBytes: memoryValues?[index] ?? 0,
                threadCount: threadValues?[index] ?? 1,
                architecture: "arm64",
                userName: "root"
            )
        }
        return AppGroup(
            id: "com.test.app",
            displayName: "Test App",
            bundlePath: "/Applications/Test.app",
            processes: processes
        )
    }
}
```

- [ ] **Step 6: Run tests**

```bash
# macOS only
xcodebuild test -scheme ActivityManager -destination 'platform=macOS' 2>&1 | grep -E '(Test Suite|Test Case|passed|failed|SUCCEEDED|FAILED)'
```

Expected: All tests pass.

- [ ] **Step 7: Commit**

```bash
git add ActivityManager/Models/ ActivityManagerTests/ProcessEntryTests.swift ActivityManagerTests/AppGroupTests.swift
git commit -m "feat: add ProcessEntry, AppGroup, SystemMetrics, and SortOrder data models with tests"
```

---

## Task 3: ProcessMonitor — libproc Bridging & Process Enumeration

**Files:**
- Create: `ActivityManager/Services/ProcessMonitor.swift`
- Create: `ActivityManagerTests/ProcessMonitorTests.swift`

This is the largest single file. It handles all low-level syscalls.

- [ ] **Step 1: Create ProcessMonitor with libproc declarations and ProcTaskInfo struct**

Create `ActivityManager/Services/ProcessMonitor.swift`:

```swift
import Foundation
import Darwin

// MARK: - libproc bridging
// Try direct Darwin import first. These should be available on Xcode 26.3.
// If compilation fails, replace with @_silgen_name declarations:
//
// @_silgen_name("proc_listallpids")
// private func _proc_listallpids(_ buffer: UnsafeMutablePointer<pid_t>?, _ bufferSize: Int32) -> Int32
//
// @_silgen_name("proc_pidpath")
// private func _proc_pidpath(_ pid: pid_t, _ buffer: UnsafeMutableRawPointer, _ bufferSize: UInt32) -> Int32
//
// @_silgen_name("proc_pidinfo")
// private func _proc_pidinfo(_ pid: pid_t, _ flavor: Int32, _ arg: UInt64,
//                             _ buffer: UnsafeMutableRawPointer?, _ bufferSize: Int32) -> Int32

private let PROC_PIDTASKINFO: Int32 = 4
private let PROC_PIDARCHINFO_FLAVOR: Int32 = 19
private let PROC_PIDPATHINFO_MAXSIZE: UInt32 = 4096

private struct ProcTaskInfo {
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

private struct ProcArchInfo {
    var p_cputype: Int32 = 0
    var p_cpusubtype: Int32 = 0
}

// MARK: - Supporting types

private struct CPUTimeSnapshot: Sendable {
    let totalUser: UInt64
    let totalSystem: UInt64
    let timestamp: UInt64
    var totalTime: UInt64 { totalUser + totalSystem }
}

private struct BundleInfo: Sendable {
    let bundleID: String
    let displayName: String
    let bundlePath: String
}

// MARK: - ProcessMonitor Actor

actor ProcessMonitor {
    private var previousSnapshots: [pid_t: CPUTimeSnapshot] = [:]
    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64)?
    private var cpuHistory: [Double] = []
    private var memoryHistory: [Double] = []
    private var bundleCache: [String: BundleInfo?] = [:]
    private let timebaseNanos: Double

    private let maxHistoryCount = 30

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

        // Prune stale snapshots
        let currentPIDSet = Set(pids)
        previousSnapshots = previousSnapshots.filter { currentPIDSet.contains($0.key) }

        return entries
    }

    func groupedByApp(_ entries: [ProcessEntry]) -> [AppGroup] {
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
            return AppGroup(
                id: key,
                displayName: value.info?.displayName ?? URL(fileURLWithPath: key).lastPathComponent,
                bundlePath: value.info?.bundlePath,
                processes: sortedProcesses
            )
        }
    }

    func systemMetrics() -> SystemMetrics {
        let memoryMetrics = getMemoryMetrics()
        let cpuMetrics = getCPUMetrics()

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

        return SystemMetrics(
            totalMemoryBytes: memoryMetrics.total,
            usedMemoryBytes: memoryMetrics.used,
            cachedMemoryBytes: memoryMetrics.cached,
            activeMemoryBytes: memoryMetrics.active,
            wiredMemoryBytes: memoryMetrics.wired,
            compressedMemoryBytes: memoryMetrics.compressed,
            cpuUserPercent: cpuMetrics.user,
            cpuSystemPercent: cpuMetrics.system,
            cpuIdlePercent: cpuMetrics.idle,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            cpuHistory: cpuHistory,
            memoryHistory: memoryHistory
        )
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

        // Get task info
        var taskInfo = ProcTaskInfo()
        let taskInfoSize = Int32(MemoryLayout<ProcTaskInfo>.size)
        let taskResult = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize)

        let hasTaskInfo = taskResult == taskInfoSize

        // Calculate CPU
        let cpuUsage: Double
        if hasTaskInfo {
            let currentSnapshot = CPUTimeSnapshot(
                totalUser: taskInfo.pti_total_user,
                totalSystem: taskInfo.pti_total_system,
                timestamp: timestamp
            )

            if let previous = previousSnapshots[pid] {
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

            previousSnapshots[pid] = currentSnapshot
        } else {
            cpuUsage = 0
        }

        // Get PPID, start time, UID via sysctl
        let (parentID, startTime, uid) = getProcessInfo(pid: pid)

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
            id: .init(pid: pid, startTime: startTime),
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

        // CPU_TYPE_ARM64 = 0x0100000C (16777228)
        // CPU_TYPE_X86_64 = 0x01000007 (16777223)
        switch archInfo.p_cputype {
        case 0x0100000C: return "arm64"
        case 0x01000007: return "x86_64"
        default: return "unknown"
        }
    }

    // MARK: - Bundle Grouping (3-Tier)

    private func resolveBundleInfo(for entry: ProcessEntry, allEntries: [ProcessEntry]) -> BundleInfo? {
        // Check cache first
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
                // Parent not in our entries, try to get its path directly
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

        // Tier 3: Check if this is an XPC service by looking for .xpc in path
        if let info = findXPCServiceBundle(entry.path) {
            bundleCache[entry.path] = info
            return info
        }

        // Fallback: no bundle found
        bundleCache[entry.path] = nil
        return nil
    }

    private func findBundleInPath(_ path: String) -> BundleInfo? {
        var url = URL(fileURLWithPath: path)

        while url.path != "/" {
            url = url.deletingLastPathComponent()
            if url.pathExtension == "app" {
                if let bundle = Bundle(url: url) {
                    let displayName = bundle.infoDictionary?["CFBundleDisplayName"] as? String
                        ?? bundle.infoDictionary?["CFBundleName"] as? String
                        ?? url.deletingPathExtension().lastPathComponent
                    let bundleID = bundle.bundleIdentifier ?? url.path
                    return BundleInfo(
                        bundleID: bundleID,
                        displayName: displayName,
                        bundlePath: url.path
                    )
                }
            }
        }
        return nil
    }

    private func findXPCServiceBundle(_ path: String) -> BundleInfo? {
        // Look for .xpc in path, then find the parent .app
        var url = URL(fileURLWithPath: path)
        while url.path != "/" {
            url = url.deletingLastPathComponent()
            if url.pathExtension == "xpc" {
                // Found .xpc, now look for parent .app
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

        let pageSize = UInt64(vm_page_size)
        let total = ProcessInfo.processInfo.physicalMemory
        let active = UInt64(stats.active_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let cached = UInt64(stats.inactive_count) * pageSize
        let used = active + wired + compressed

        return (total, used, cached, active, wired, compressed)
    }

    private func getCPUMetrics() -> (user: Double, system: Double, idle: Double) {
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
            return (0, 0, 100)
        }

        defer {
            let size = vm_size_t(processorInfoCount) * vm_size_t(MemoryLayout<integer_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalIdle: UInt64 = 0

        for i in 0..<Int(processorCount) {
            let offset = Int(CPU_STATE_MAX) * i
            totalUser += UInt64(info[offset + Int(CPU_STATE_USER)]) + UInt64(info[offset + Int(CPU_STATE_NICE)])
            totalSystem += UInt64(info[offset + Int(CPU_STATE_SYSTEM)])
            totalIdle += UInt64(info[offset + Int(CPU_STATE_IDLE)])
        }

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

        previousCPUTicks = (user: totalUser, system: totalSystem, idle: totalIdle)

        return (userPercent, systemPercent, idlePercent)
    }
}
```

- [ ] **Step 2: Write ProcessMonitor integration tests**

Create `ActivityManagerTests/ProcessMonitorTests.swift`:

```swift
import Testing
@testable import ActivityManager

@Suite("ProcessMonitor")
struct ProcessMonitorTests {
    @Test func snapshotReturnsProcesses() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        #expect(!entries.isEmpty, "Should find at least the test runner process")
    }

    @Test func snapshotIncludesCurrentProcess() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let found = entries.contains { $0.id.pid == currentPID }
        #expect(found, "Should include the current process (PID \(currentPID))")
    }

    @Test func cpuDeltaIsZeroOnFirstSample() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let allZeroCPU = entries.allSatisfy { $0.cpuUsage == 0 }
        #expect(allZeroCPU, "First sample should report 0% CPU for all processes")
    }

    @Test func secondSampleHasNonZeroCPU() async {
        let monitor = ProcessMonitor()
        _ = await monitor.snapshot()
        try? await Task.sleep(for: .milliseconds(500))
        let entries = await monitor.snapshot()
        let hasNonZero = entries.contains { $0.cpuUsage > 0 }
        #expect(hasNonZero, "Second sample should have at least one process with non-zero CPU")
    }

    @Test func groupingProducesGroups() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(entries)
        #expect(!groups.isEmpty, "Should produce at least one group")
    }

    @Test func systemMetricsReturnsValidMemory() async {
        let monitor = ProcessMonitor()
        let metrics = await monitor.systemMetrics()
        #expect(metrics.totalMemoryBytes > 0, "Total memory should be > 0")
        #expect(metrics.usedMemoryBytes > 0, "Used memory should be > 0")
        #expect(metrics.usedMemoryBytes <= metrics.totalMemoryBytes, "Used should not exceed total")
    }

    @Test func systemMetricsHistoryGrows() async {
        let monitor = ProcessMonitor()
        _ = await monitor.systemMetrics()
        _ = await monitor.systemMetrics()
        let metrics = await monitor.systemMetrics()
        #expect(metrics.cpuHistory.count == 3)
        #expect(metrics.memoryHistory.count == 3)
    }

    @Test func processEntriesHaveValidPaths() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        for entry in entries.prefix(10) {
            #expect(!entry.path.isEmpty, "Path should not be empty for PID \(entry.id.pid)")
            #expect(!entry.name.isEmpty, "Name should not be empty for PID \(entry.id.pid)")
        }
    }
}
```

- [ ] **Step 3: Run tests**

```bash
# macOS only
xcodebuild test -scheme ActivityManager -destination 'platform=macOS' 2>&1 | grep -E '(Test Suite|Test Case|passed|failed|SUCCEEDED|FAILED)'
```

Expected: All tests pass. Note: `snapshotReturnsProcesses` may fail if App Sandbox is still enabled — this validates our configuration change from Task 1.

- [ ] **Step 4: Commit**

```bash
git add ActivityManager/Services/ProcessMonitor.swift ActivityManagerTests/ProcessMonitorTests.swift
git commit -m "feat: add ProcessMonitor actor with libproc bridging, CPU deltas, grouping, and system metrics"
```

---

## Task 4: ProcessListViewModel

**Files:**
- Create: `ActivityManager/ViewModels/ProcessListViewModel.swift`
- Create: `ActivityManagerTests/ProcessListViewModelTests.swift`

- [ ] **Step 1: Create ProcessListViewModel**

Create `ActivityManager/ViewModels/ProcessListViewModel.swift`:

```swift
import Foundation
import Observation
import AppKit

@Observable
@MainActor
final class ProcessListViewModel {
    // MARK: - Public State

    var appGroups: [AppGroup] = []
    var systemMetrics: SystemMetrics?
    var searchText: String = ""
    var sortOrder: SortOrder = .cpu
    var selectedGroupID: String?
    var selectedProcessID: ProcessEntry.Identity?
    var isInspectorVisible: Bool = false

    // MARK: - Private State

    private let monitor: ProcessMonitor
    private var refreshTask: Task<Void, Never>?
    private var iconCache: [String: NSImage] = [:]
    private var lastGroupValues: [String: (cpu: Double, memory: UInt64)] = [:]
    private var lastSortedOrder: [String] = []

    // MARK: - Settings (read from UserDefaults)

    var refreshInterval: TimeInterval {
        let stored = UserDefaults.standard.double(forKey: "refreshInterval")
        return stored > 0 ? stored : 2.0
    }

    var showSystemProcesses: Bool {
        if UserDefaults.standard.object(forKey: "showSystemProcesses") == nil { return true }
        return UserDefaults.standard.bool(forKey: "showSystemProcesses")
    }

    var useBinaryUnits: Bool {
        UserDefaults.standard.string(forKey: "numberFormat") == "binary"
    }

    // MARK: - Init

    init(monitor: ProcessMonitor = ProcessMonitor()) {
        self.monitor = monitor
    }

    // MARK: - Lifecycle

    func start() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let interval = self?.refreshInterval ?? 2.0
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    // MARK: - Refresh

    func refresh() async {
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(entries)
        let metrics = await monitor.systemMetrics()

        self.appGroups = applyFiltersAndSort(groups)
        self.systemMetrics = metrics
    }

    // MARK: - Filtering & Sorting

    private func applyFiltersAndSort(_ groups: [AppGroup]) -> [AppGroup] {
        var filtered = groups

        // Filter system processes
        if !showSystemProcesses {
            filtered = filtered.filter { $0.bundlePath != nil }
        }

        // Filter by search text
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            filtered = filtered.filter { group in
                group.displayName.lowercased().contains(query) ||
                group.processes.contains { $0.name.lowercased().contains(query) }
            }
        }

        // Sort with stability
        let ideallySorted = sortGroups(filtered)
        return applyDampedSort(ideallySorted)
    }

    private func sortGroups(_ groups: [AppGroup]) -> [AppGroup] {
        switch sortOrder {
        case .cpu:
            return groups.sorted { $0.totalCPU > $1.totalCPU }
        case .memory:
            return groups.sorted { $0.totalMemoryBytes > $1.totalMemoryBytes }
        case .name:
            return groups.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .processes:
            return groups.sorted { $0.processCount > $1.processCount }
        }
    }

    private func applyDampedSort(_ ideallySorted: [AppGroup]) -> [AppGroup] {
        guard !lastSortedOrder.isEmpty else {
            // First sort: use ideal order
            lastSortedOrder = ideallySorted.map(\.id)
            lastGroupValues = Dictionary(uniqueKeysWithValues: ideallySorted.map {
                ($0.id, (cpu: $0.totalCPU, memory: $0.totalMemoryBytes))
            })
            return ideallySorted
        }

        let cpuThreshold = 2.0
        let memoryThreshold: UInt64 = 50 * 1_048_576 // 50 MB

        var shouldResort = false
        for group in ideallySorted {
            if let last = lastGroupValues[group.id] {
                let cpuDelta = abs(group.totalCPU - last.cpu)
                let memDelta = group.totalMemoryBytes > last.memory
                    ? group.totalMemoryBytes - last.memory
                    : last.memory - group.totalMemoryBytes

                if cpuDelta > cpuThreshold || memDelta > memoryThreshold {
                    shouldResort = true
                    break
                }
            } else {
                // New group appeared
                shouldResort = true
                break
            }
        }

        // Check if groups disappeared
        let currentIDs = Set(ideallySorted.map(\.id))
        if lastSortedOrder.contains(where: { !currentIDs.contains($0) }) {
            shouldResort = true
        }

        let result: [AppGroup]
        if shouldResort {
            result = ideallySorted
            lastSortedOrder = ideallySorted.map(\.id)
        } else {
            // Maintain previous order, update data
            var groupMap = Dictionary(uniqueKeysWithValues: ideallySorted.map { ($0.id, $0) })
            var ordered: [AppGroup] = []
            for id in lastSortedOrder {
                if let group = groupMap.removeValue(forKey: id) {
                    ordered.append(group)
                }
            }
            // Append any new groups at the end
            ordered.append(contentsOf: groupMap.values)
            result = ordered
        }

        lastGroupValues = Dictionary(uniqueKeysWithValues: result.map {
            ($0.id, (cpu: $0.totalCPU, memory: $0.totalMemoryBytes))
        })

        return result
    }

    // MARK: - Icon Resolution

    func icon(for group: AppGroup) -> NSImage {
        if let cached = iconCache[group.id] { return cached }

        guard let bundlePath = group.bundlePath else {
            let fallback = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "System Process")!
            iconCache[group.id] = fallback
            return fallback
        }

        let icon = NSWorkspace.shared.icon(forFile: bundlePath)
        iconCache[group.id] = icon
        return icon
    }

    // MARK: - Selection Helpers

    var selectedGroup: AppGroup? {
        guard let id = selectedGroupID else { return nil }
        return appGroups.first { $0.id == id }
    }

    var selectedProcess: ProcessEntry? {
        guard let id = selectedProcessID else { return nil }
        return appGroups.flatMap(\.processes).first { $0.id == id }
    }

    // MARK: - Actions

    func quit(group: AppGroup) {
        for process in group.processes {
            quitProcess(pid: process.id.pid, bundlePath: group.bundlePath)
        }
    }

    func quit(process: ProcessEntry) {
        let group = appGroups.first { $0.processes.contains { $0.id == process.id } }
        quitProcess(pid: process.id.pid, bundlePath: group?.bundlePath)
    }

    func forceQuit(group: AppGroup) {
        for process in group.processes {
            forceQuitProcess(pid: process.id.pid, bundlePath: group.bundlePath)
        }
    }

    func forceQuit(process: ProcessEntry) {
        let group = appGroups.first { $0.processes.contains { $0.id == process.id } }
        forceQuitProcess(pid: process.id.pid, bundlePath: group?.bundlePath)
    }

    private func quitProcess(pid: pid_t, bundlePath: String?) {
        if bundlePath != nil,
           let app = NSRunningApplication(processIdentifier: pid) {
            app.terminate()
        } else {
            kill(pid, SIGTERM)
        }
    }

    private func forceQuitProcess(pid: pid_t, bundlePath: String?) {
        if bundlePath != nil,
           let app = NSRunningApplication(processIdentifier: pid) {
            app.forceTerminate()
        } else {
            kill(pid, SIGKILL)
        }
    }
}
```

- [ ] **Step 2: Write ViewModel tests**

Create `ActivityManagerTests/ProcessListViewModelTests.swift`:

```swift
import Testing
@testable import ActivityManager

@Suite("ProcessListViewModel")
struct ProcessListViewModelTests {
    @Test @MainActor func filtersBySearchText() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        // There should be at least some groups
        let totalBefore = vm.appGroups.count

        vm.searchText = "zzznonexistentzzzz"
        await vm.refresh()

        #expect(vm.appGroups.isEmpty, "Searching for nonexistent string should return no groups")

        vm.searchText = ""
        await vm.refresh()
        #expect(vm.appGroups.count == totalBefore, "Clearing search should restore all groups")
    }

    @Test @MainActor func sortOrderChangesGroupOrder() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .name
        await vm.refresh()

        let names = vm.appGroups.map(\.displayName)
        let sortedNames = names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        #expect(names == sortedNames, "Name sort should produce alphabetical order")
    }

    @Test @MainActor func refreshPopulatesSystemMetrics() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        #expect(vm.systemMetrics != nil, "System metrics should be populated after refresh")
        #expect(vm.systemMetrics!.totalMemoryBytes > 0)
    }

    @Test @MainActor func iconCacheReturnsSameInstance() {
        let vm = ProcessListViewModel()
        let group = AppGroup(
            id: "com.test",
            displayName: "Test",
            bundlePath: nil,
            processes: []
        )

        let icon1 = vm.icon(for: group)
        let icon2 = vm.icon(for: group)
        #expect(icon1 === icon2, "Should return same cached NSImage instance")
    }
}
```

- [ ] **Step 3: Run tests**

```bash
# macOS only
xcodebuild test -scheme ActivityManager -destination 'platform=macOS' 2>&1 | grep -E '(Test Suite|Test Case|passed|failed|SUCCEEDED|FAILED)'
```

Expected: All tests pass.

- [ ] **Step 4: Commit**

```bash
git add ActivityManager/ViewModels/ProcessListViewModel.swift ActivityManagerTests/ProcessListViewModelTests.swift
git commit -m "feat: add ProcessListViewModel with refresh loop, sort stability, icon cache, and quit actions"
```

---

## Task 5: Reusable View Components

**Files:**
- Create: `ActivityManager/Views/Components/MetricGauge.swift`
- Create: `ActivityManager/Views/Components/StatCell.swift`

- [ ] **Step 1: Create MetricGauge component**

Create `ActivityManager/Views/Components/MetricGauge.swift`:

```swift
import SwiftUI
import Charts

struct MetricGauge: View {
    let label: String
    let value: Double
    let maxValue: Double
    let color: Color
    let detailText: String
    let history: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f%%", value))
                    .font(.body)
                    .monospacedDigit()
                    .fontWeight(.medium)
            }

            Gauge(value: value, in: 0...maxValue) {
                EmptyView()
            }
            .gaugeStyle(.linearCapacity)
            .tint(color)

            if !history.isEmpty {
                Chart {
                    ForEach(Array(history.enumerated()), id: \.offset) { index, value in
                        LineMark(
                            x: .value("Time", index),
                            y: .value("Value", value)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color.opacity(0.6))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...100)
                .frame(height: 24)
            }

            Text(detailText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(width: 150)
    }
}
```

- [ ] **Step 2: Create StatCell component**

Create `ActivityManager/Views/Components/StatCell.swift`:

```swift
import SwiftUI

struct StatCell: View {
    let value: String
    let width: CGFloat
    var highlight: Bool = false

    var body: some View {
        Text(value)
            .font(.callout)
            .monospacedDigit()
            .frame(width: width, alignment: .trailing)
            .foregroundStyle(highlight ? .red : .primary)
    }
}
```

- [ ] **Step 3: Commit**

```bash
git add ActivityManager/Views/Components/
git commit -m "feat: add MetricGauge and StatCell reusable view components"
```

---

## Task 6: SystemOverviewBar

**Files:**
- Create: `ActivityManager/Views/SystemOverviewBar.swift`

- [ ] **Step 1: Create SystemOverviewBar**

Create `ActivityManager/Views/SystemOverviewBar.swift`:

```swift
import SwiftUI

struct SystemOverviewBar: View {
    let metrics: SystemMetrics?

    var body: some View {
        HStack(spacing: 16) {
            if let metrics {
                // CPU
                MetricGauge(
                    label: "CPU",
                    value: metrics.totalCPUPercent,
                    maxValue: 100,
                    color: .blue,
                    detailText: String(
                        format: "User %.0f%% \u{00B7} Sys %.0f%%",
                        metrics.cpuUserPercent,
                        metrics.cpuSystemPercent
                    ),
                    history: metrics.cpuHistory
                )

                Divider()
                    .frame(height: 50)

                // Memory
                MetricGauge(
                    label: "Memory",
                    value: metrics.memoryPressurePercent,
                    maxValue: 100,
                    color: memoryColor,
                    detailText: memoryDetailText,
                    history: metrics.memoryHistory
                )

                Divider()
                    .frame(height: 50)

                // Uptime
                VStack(alignment: .leading, spacing: 4) {
                    Text("Uptime")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(metrics.formattedUptime)
                        .font(.body)
                        .monospacedDigit()
                        .fontWeight(.medium)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Loading...")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var memoryColor: Color {
        guard let metrics else { return .green }
        let pressure = metrics.memoryPressurePercent
        if pressure > 85 { return .red }
        if pressure > 65 { return .orange }
        return .green
    }

    private var memoryDetailText: String {
        guard let metrics else { return "" }
        let usedGB = Double(metrics.usedMemoryBytes) / 1_000_000_000
        let totalGB = Double(metrics.totalMemoryBytes) / 1_000_000_000
        let cachedGB = Double(metrics.cachedMemoryBytes) / 1_000_000_000
        return String(format: "%.1f / %.1f GB \u{00B7} Cached: %.1f GB", usedGB, totalGB, cachedGB)
    }
}
```

- [ ] **Step 2: Commit**

```bash
git add ActivityManager/Views/SystemOverviewBar.swift
git commit -m "feat: add SystemOverviewBar with CPU/memory gauges, sparklines, and uptime"
```

---

## Task 7: AppGroupRow

**Files:**
- Create: `ActivityManager/Views/AppGroupRow.swift`

- [ ] **Step 1: Create AppGroupRow**

Create `ActivityManager/Views/AppGroupRow.swift`:

```swift
import SwiftUI

struct AppGroupRow: View {
    let group: AppGroup
    let icon: NSImage
    let useBinaryUnits: Bool
    let onQuit: () -> Void
    let onForceQuit: () -> Void
    let onQuitProcess: (ProcessEntry) -> Void
    let onForceQuitProcess: (ProcessEntry) -> Void

    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            // Summary row
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .buttonStyle(.plain)

                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 0) {
                    Text(group.displayName)
                        .font(.body)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    if group.processCount > 1 {
                        Text("\(group.processCount) processes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                StatCell(value: group.formattedCPU, width: 70)
                StatCell(
                    value: group.formattedMemory(binary: useBinaryUnits),
                    width: 80
                )
                StatCell(value: "\(group.totalThreads)", width: 60)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Quit \(group.displayName)") { onQuit() }
                Button("Force Quit \(group.displayName)", role: .destructive) { onForceQuit() }
            }

            // Expanded child processes
            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(group.processes, id: \.id) { process in
                        HStack(spacing: 8) {
                            Spacer()
                                .frame(width: 12)

                            Image(systemName: "arrow.turn.down.right")
                                .font(.caption2)
                                .foregroundStyle(.quaternary)

                            Text(process.name)
                                .font(.callout)
                                .monospaced()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Text("PID \(process.id.pid)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)

                            Spacer()

                            StatCell(value: process.formattedCPU, width: 70)
                            StatCell(
                                value: process.formattedMemory(binary: useBinaryUnits),
                                width: 80
                            )
                            StatCell(value: "\(process.threadCount)", width: 60)
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("Quit \(process.name) (PID \(process.id.pid))") {
                                onQuitProcess(process)
                            }
                            Button("Force Quit \(process.name)", role: .destructive) {
                                onForceQuitProcess(process)
                            }
                            Divider()
                            Button("Copy PID") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("\(process.id.pid)", forType: .string)
                            }
                            Button("Copy Path") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(process.path, forType: .string)
                            }
                        }
                    }
                }
                .padding(.leading, 28)
                .background(Color.primary.opacity(0.02))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
```

- [ ] **Step 2: Commit**

```bash
git add ActivityManager/Views/AppGroupRow.swift
git commit -m "feat: add AppGroupRow with expand/collapse, context menus, and child process rows"
```

---

## Task 8: ProcessInspectorView

**Files:**
- Create: `ActivityManager/Views/ProcessInspectorView.swift`

- [ ] **Step 1: Create ProcessInspectorView**

Create `ActivityManager/Views/ProcessInspectorView.swift`:

```swift
import SwiftUI

struct ProcessInspectorView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        Group {
            if let process = viewModel.selectedProcess {
                processDetail(process)
            } else if let group = viewModel.selectedGroup {
                groupDetail(group)
            } else {
                ContentUnavailableView(
                    "No Selection",
                    systemImage: "sidebar.right",
                    description: Text("Select an application or process to view details.")
                )
            }
        }
        .frame(minWidth: 220)
    }

    @ViewBuilder
    private func groupDetail(_ group: AppGroup) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                // Icon and name
                VStack(spacing: 8) {
                    Image(nsImage: viewModel.icon(for: group))
                        .resizable()
                        .frame(width: 64, height: 64)

                    Text(group.displayName)
                        .font(.title3)
                        .fontWeight(.semibold)
                }
                .padding(.top)

                Divider()

                // Info
                Form {
                    if let bundlePath = group.bundlePath {
                        LabeledContent("Bundle Path", value: bundlePath)
                    }
                    LabeledContent("Bundle ID", value: group.id)
                    LabeledContent("Processes", value: "\(group.processCount)")
                    LabeledContent("CPU", value: group.formattedCPU)
                    LabeledContent("Memory", value: group.formattedMemory(binary: viewModel.useBinaryUnits))
                    LabeledContent("Threads", value: "\(group.totalThreads)")
                }
                .formStyle(.grouped)

                // Process list
                GroupBox("Processes") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(group.processes, id: \.id) { process in
                            HStack {
                                Text(process.name)
                                    .font(.callout)
                                    .monospaced()
                                Spacer()
                                Text("PID \(process.id.pid)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectedProcessID = process.id
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func processDetail(_ process: ProcessEntry) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                // Header
                VStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)

                    Text(process.name)
                        .font(.title3)
                        .fontWeight(.semibold)

                    Text("PID \(process.id.pid)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top)

                Divider()

                // Info
                Form {
                    LabeledContent("Full Path", value: process.path)
                    LabeledContent("Parent PID", value: "\(process.parentID)")
                    LabeledContent("User", value: process.userName)
                    LabeledContent("Architecture", value: process.architecture)
                    LabeledContent("CPU", value: process.formattedCPU)
                    LabeledContent("Memory", value: process.formattedMemory(binary: viewModel.useBinaryUnits))
                    LabeledContent("Threads", value: "\(process.threadCount)")
                }
                .formStyle(.grouped)

                // Back button
                Button {
                    viewModel.selectedProcessID = nil
                } label: {
                    Label("Back to Group", systemImage: "chevron.left")
                }
                .buttonStyle(.link)
                .padding(.horizontal)
            }
        }
    }
}
```

- [ ] **Step 2: Commit**

```bash
git add ActivityManager/Views/ProcessInspectorView.swift
git commit -m "feat: add ProcessInspectorView sidebar with group and process detail views"
```

---

## Task 9: SettingsView

**Files:**
- Create: `ActivityManager/Views/SettingsView.swift`

- [ ] **Step 1: Create SettingsView**

Create `ActivityManager/Views/SettingsView.swift`:

```swift
import SwiftUI
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gear") }
            ColumnsSettingsTab()
                .tabItem { Label("Columns", systemImage: "tablecells") }
        }
        .frame(width: 400, height: 300)
    }
}

struct GeneralSettingsTab: View {
    @AppStorage("refreshInterval") private var refreshInterval: Double = 2.0
    @AppStorage("defaultSortOrder") private var defaultSortOrder: String = "CPU"
    @AppStorage("showSystemProcesses") private var showSystemProcesses: Bool = true
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false
    @AppStorage("numberFormat") private var numberFormat: String = "decimal"

    var body: some View {
        Form {
            Picker("Refresh Interval", selection: $refreshInterval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("3 seconds").tag(3.0)
                Text("5 seconds").tag(5.0)
                Text("10 seconds").tag(10.0)
            }

            Picker("Default Sort", selection: $defaultSortOrder) {
                ForEach(SortOrder.allCases) { order in
                    Text(order.rawValue).tag(order.rawValue)
                }
            }

            Toggle("Show System Processes", isOn: $showSystemProcesses)

            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin },
                set: { newValue in
                    do {
                        if newValue {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                        launchAtLogin = newValue
                    } catch {
                        // Registration failed, don't update the toggle
                    }
                }
            ))

            Picker("Number Format", selection: $numberFormat) {
                Text("Decimal (GB, MB)").tag("decimal")
                Text("Binary (GiB, MiB)").tag("binary")
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

struct ColumnsSettingsTab: View {
    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false

    var body: some View {
        Form {
            Section("Always Visible") {
                LabeledContent("CPU", value: "Always shown")
                LabeledContent("Memory", value: "Always shown")
            }

            Section("Optional Columns") {
                Toggle("Threads", isOn: $showThreads)
                Toggle("PID", isOn: $showPID)
                Toggle("Process Count", isOn: $showProcessCount)
                Toggle("Architecture", isOn: $showArchitecture)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
```

- [ ] **Step 2: Commit**

```bash
git add ActivityManager/Views/SettingsView.swift
git commit -m "feat: add SettingsView with General and Columns preferences tabs"
```

---

## Task 10: ContentView & App Entry Point

**Files:**
- Modify: `ActivityManager/ContentView.swift`
- Modify: `ActivityManager/ActivityManagerApp.swift`

- [ ] **Step 1: Replace ContentView with NavigationSplitView layout**

Replace the entire contents of `ActivityManager/ContentView.swift`:

```swift
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: ProcessListViewModel

    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                SystemOverviewBar(metrics: viewModel.systemMetrics)
                Divider()
                processList
            }
            .navigationSplitViewColumnWidth(min: 500, ideal: 600)
        } detail: {
            if viewModel.isInspectorVisible {
                ProcessInspectorView(viewModel: viewModel)
            } else {
                ContentUnavailableView(
                    "Inspector Hidden",
                    systemImage: "sidebar.right",
                    description: Text("Click the inspector button in the toolbar to show details.")
                )
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Filter applications\u{2026}")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Sort", selection: $viewModel.sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 250)

                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh")

                Toggle(isOn: $viewModel.isInspectorVisible) {
                    Image(systemName: "sidebar.right")
                }
                .help("Toggle Inspector")
            }
        }
        .task { viewModel.start() }
        .frame(minWidth: 700, minHeight: 500)
    }

    @ViewBuilder
    private var processList: some View {
        if viewModel.appGroups.isEmpty && !viewModel.searchText.isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if viewModel.appGroups.isEmpty {
            ContentUnavailableView(
                "No Processes",
                systemImage: "cpu",
                description: Text("Unable to enumerate processes.")
            )
        } else {
            // Column headers
            HStack(spacing: 8) {
                Text("Application")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("CPU")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 70, alignment: .trailing)
                Text("Memory")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
                if showThreads {
                    Text("Threads")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.appGroups) { group in
                        AppGroupRow(
                            group: group,
                            icon: viewModel.icon(for: group),
                            useBinaryUnits: viewModel.useBinaryUnits,
                            onQuit: { viewModel.quit(group: group) },
                            onForceQuit: { viewModel.forceQuit(group: group) },
                            onQuitProcess: { viewModel.quit(process: $0) },
                            onForceQuitProcess: { viewModel.forceQuit(process: $0) }
                        )
                        .padding(.horizontal, 16)
                        .onTapGesture {
                            viewModel.selectedGroupID = group.id
                            viewModel.selectedProcessID = nil
                        }

                        Divider()
                            .padding(.leading, 44)
                    }
                }
            }
        }
    }
}
```

- [ ] **Step 2: Update ActivityManagerApp.swift**

Replace the entire contents of `ActivityManager/ActivityManagerApp.swift`:

```swift
import SwiftUI

@main
struct ActivityManagerApp: App {
    @State private var viewModel = ProcessListViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        .defaultSize(width: 900, height: 650)

        Settings {
            SettingsView()
        }
    }
}
```

- [ ] **Step 3: Build and verify**

```bash
# macOS only
xcodebuild -scheme ActivityManager -configuration Debug build 2>&1 | tail -5
```

Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 4: Run all tests**

```bash
# macOS only
xcodebuild test -scheme ActivityManager -destination 'platform=macOS' 2>&1 | grep -E '(Test Suite|Test Case|passed|failed|SUCCEEDED|FAILED)'
```

Expected: All tests pass.

- [ ] **Step 5: Commit**

```bash
git add ActivityManager/ContentView.swift ActivityManager/ActivityManagerApp.swift
git commit -m "feat: wire up ContentView with NavigationSplitView, process list, toolbar, and Settings scene"
```

---

## Task 11: Final Integration & Polish

**Files:**
- Potentially modify any files from previous tasks if issues are found

- [ ] **Step 1: Verify full build with no warnings**

```bash
# macOS only
xcodebuild -scheme ActivityManager -configuration Debug build 2>&1 | grep -E '(warning:|error:|BUILD)'
```

Expected: `** BUILD SUCCEEDED **` with no Swift 6 concurrency warnings.

- [ ] **Step 2: Run full test suite**

```bash
# macOS only
xcodebuild test -scheme ActivityManager -destination 'platform=macOS' 2>&1 | grep -E '(Test Suite|Test Case|passed|failed|SUCCEEDED|FAILED)'
```

Expected: All tests pass.

- [ ] **Step 3: Manual smoke test checklist**

Run the app via Xcode (Cmd+R) and verify:

1. System overview bar shows CPU and memory gauges with sparklines updating every 2s
2. Process list populates with app groups (Chrome, Xcode, Finder, etc.)
3. Expanding a group shows child processes
4. Search filters both app names and child process names
5. Sort picker changes ordering
6. Inspector sidebar toggles on/off
7. Selecting a group shows group detail in sidebar
8. Context menu shows Quit/Force Quit options
9. Preferences window opens via Cmd+,
10. Settings persist across app restarts
11. First load shows dashes for CPU, real values appear after 2s
12. App consumes < 2% CPU at idle (check via Activity Monitor)

- [ ] **Step 4: Fix any issues found during smoke test**

Address any Swift 6 concurrency warnings, layout issues, or runtime errors discovered during testing.

- [ ] **Step 5: Final commit**

```bash
git add -A
git commit -m "feat: ActivityManager v1.0 — complete process monitor with app grouping, inspector, and settings"
```

---

## Verification Checklist

After all tasks are complete, verify end-to-end:

- [ ] App builds with zero warnings in Swift 6 strict concurrency mode
- [ ] All unit tests pass
- [ ] All integration tests pass
- [ ] Process list groups Chrome/Electron helper processes under their parent app
- [ ] System overview bar shows accurate CPU/memory matching Activity Monitor within 5%
- [ ] Sort stability prevents constant row jumping
- [ ] Inspector sidebar shows group and process details
- [ ] Settings window persists preferences
- [ ] Launch at Login toggle works
- [ ] Context menu Quit uses NSRunningApplication for GUI apps
- [ ] App quits when window is closed
- [ ] Window size/position remembered between launches
