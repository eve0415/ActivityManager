# ActivityManager — Design Specification

## Context

macOS lacks a process monitor that groups child processes under their parent `.app` bundle the way Windows Task Manager does. Apple's Activity Monitor shows a flat list of 500+ individual processes, making it hard to understand which *application* is consuming resources. This app fills that gap: a native macOS app that aggregates all processes belonging to an application into a single expandable row, showing total CPU, memory, and thread usage per app.

The UI must look and feel like a first-party Apple app — zero custom chrome, all native SwiftUI components.

---

## Target Environment

| Setting | Value |
|---|---|
| macOS deployment target | 26.2 |
| Swift language version | 6 (strict concurrency) |
| Xcode | 26.3 |
| App Sandbox | DISABLED (required for proc_listallpids) |
| Hardened Runtime | ENABLED |
| Bundle ID | net.eve0415.ActivityManager |
| Framework dependencies | SwiftUI, Observation, Charts, ServiceManagement, Darwin/libproc |

---

## Architecture

### Pattern: MVVM + Actor Service Layer

```
ActivityManagerApp (@main, @State ViewModel)
  └─ ContentView (NavigationSplitView)
       ├─ Main Column
       │    ├─ SystemOverviewBar (gauges + sparklines)
       │    └─ Table (app groups, expandable rows)
       └─ Detail Column
            └─ ProcessInspectorView (sidebar)
  └─ Settings scene
       └─ SettingsView (TabView with General + Columns)
```

- **Models**: `Sendable` structs — `ProcessEntry`, `AppGroup`, `SystemMetrics`
- **Service**: `ProcessMonitor` actor — owns all syscalls, CPU delta state, and grouping logic
- **ViewModel**: `ProcessListViewModel` — `@Observable @MainActor`, owns refresh loop, icon cache, filtering/sorting
- **Views**: Pure SwiftUI structs using native components exclusively

### Dependency Injection

```swift
init(monitor: ProcessMonitor = ProcessMonitor())
```

ViewModel receives the monitor via initializer. No protocol abstraction — concrete actor, tests run on macOS only.

### File Structure

```
ActivityManager/
├── ActivityManagerApp.swift
├── Models/
│   ├── ProcessEntry.swift
│   ├── AppGroup.swift
│   └── SystemMetrics.swift
├── Services/
│   └── ProcessMonitor.swift
├── ViewModels/
│   └── ProcessListViewModel.swift
└── Views/
    ├── ContentView.swift
    ├── SystemOverviewBar.swift
    ├── AppGroupRow.swift
    ├── ProcessInspectorView.swift
    ├── SettingsView.swift
    └── Components/
        ├── MetricGauge.swift
        └── StatCell.swift
```

---

## Data Models

All models are `Sendable` structs with no reference types.

### ProcessEntry

```swift
struct ProcessEntry: Identifiable, Hashable, Sendable {
    struct Identity: Hashable, Sendable {
        let pid: pid_t
        let startTime: TimeInterval  // kinfo_proc.kp_proc.p_starttime
    }

    let id: Identity               // composite identity for PID reuse safety
    let parentID: pid_t
    let name: String               // last path component
    let path: String               // full executable path
    let cpuUsage: Double           // per-core percentage (0–N00%)
    let memoryBytes: UInt64        // resident memory (RSS)
    let threadCount: Int32
    let architecture: String       // "arm64" or "x86_64" (PROC_PIDARCHINFO)
    let userName: String           // resolved from UID via getpwuid()

    var memoryMB: Double { Double(memoryBytes) / 1_048_576 }
}
```

### AppGroup

```swift
struct AppGroup: Identifiable, Sendable {
    let id: String                 // bundle ID or executable path
    let displayName: String
    let bundlePath: String?        // for icon resolution in ViewModel
    var processes: [ProcessEntry]

    var totalCPU: Double { processes.reduce(0) { $0 + $1.cpuUsage } }
    var totalMemoryBytes: UInt64 { processes.reduce(0) { $0 + $1.memoryBytes } }
    var totalMemoryMB: Double { Double(totalMemoryBytes) / 1_048_576 }
    var totalThreads: Int32 { processes.reduce(0) { $0 + $1.threadCount } }
    var processCount: Int { processes.count }
}
```

No `iconData` field — icons are resolved and cached in the ViewModel on `@MainActor`.

### SystemMetrics

```swift
struct SystemMetrics: Sendable {
    let totalMemoryBytes: UInt64
    let usedMemoryBytes: UInt64        // active + wired + compressed
    let cachedMemoryBytes: UInt64      // inactive pages
    let activeMemoryBytes: UInt64
    let wiredMemoryBytes: UInt64
    let compressedMemoryBytes: UInt64
    let cpuUserPercent: Double
    let cpuSystemPercent: Double
    let cpuIdlePercent: Double
    let uptimeSeconds: TimeInterval
    let cpuHistory: [Double]           // last 30 readings (60s at 2s)
    let memoryHistory: [Double]        // last 30 readings (60s at 2s)

    var memoryPressurePercent: Double {
        guard totalMemoryBytes > 0 else { return 0 }
        return Double(usedMemoryBytes) / Double(totalMemoryBytes) * 100
    }
}
```

Memory definition: **Used = (active + wired + compressed) x pageSize** — matches Activity Monitor. Cached (inactive) displayed separately.

---

## Core Service: ProcessMonitor (Actor)

### libproc Bridging

Try direct `import Darwin` first. If `proc_listallpids`, `proc_pidpath`, `proc_pidinfo` are not available via the Darwin module on Xcode 26.3, fall back to `@_silgen_name` declarations at file scope.

### ProcTaskInfo Struct

Manually defined to match C `proc_taskinfo` memory layout exactly:

```
pti_virtual_size: UInt64, pti_resident_size: UInt64,
pti_total_user: UInt64, pti_total_system: UInt64,
pti_threads_user: UInt64, pti_threads_system: UInt64,
pti_policy: Int32, pti_faults: Int32, pti_pageins: Int32,
pti_cow_faults: Int32, pti_messages_sent: Int32,
pti_messages_received: Int32, pti_syscalls_mach: Int32,
pti_syscalls_unix: Int32, pti_csw: Int32,
pti_threadnum: Int32, pti_numrunning: Int32, pti_priority: Int32
```

All fields default to `0`. `PROC_PIDTASKINFO` flavor constant is `4`.

### Actor State

```swift
actor ProcessMonitor {
    private var previousSnapshots: [pid_t: CPUTimeSnapshot] = [:]
    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64)?
    private var cpuHistory: [Double] = []        // ring buffer, max 30
    private var memoryHistory: [Double] = []     // ring buffer, max 30
    private var bundleCache: [String: BundleInfo] = [:]  // executable path -> bundle info
    private let timebaseNanos: Double            // from mach_timebase_info, computed once in init
}

private struct BundleInfo: Sendable {
    let bundleID: String           // e.g., "com.google.Chrome"
    let displayName: String        // e.g., "Google Chrome"
    let bundlePath: String         // e.g., "/Applications/Google Chrome.app"
}

private struct CPUTimeSnapshot: Sendable {
    let totalUser: UInt64
    let totalSystem: UInt64
    let timestamp: UInt64          // mach_absolute_time()
    var totalTime: UInt64 { totalUser + totalSystem }
}
```

### Process Enumeration

1. `proc_listallpids(nil, 0)` to get count
2. Allocate `[pid_t]` buffer at 2x count
3. `proc_listallpids(&buffer, bufferSize)` to fill
4. For each PID, call `processEntry(for:)` — skip on failure (process died or permission denied)

### Per-Process Info

For each PID:
1. `proc_pidpath` -> full path, name = last component
2. `proc_pidinfo(PROC_PIDTASKINFO)` -> memory, CPU time, threads
3. `sysctl [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]` -> PPID, start time, UID
4. `getpwuid(uid)` -> username
5. `proc_pidinfo(PROC_PIDARCHINFO)` -> architecture (arm64/x86_64)

If `proc_pidinfo` fails (EPERM, process exited): create a partial ProcessEntry with name/PID, zero for CPU/memory/threads. These show as dashes in the UI.

### CPU Percentage (Delta-Based)

```
cpuTimeDelta = current.totalTime - previous.totalTime
wallTimeDelta = (currentTimestamp - previousTimestamp) * timebaseNanos
cpuPercent = (cpuTimeDelta / wallTimeDelta) * 100
```

First sample returns 0% (no previous data). Stale entries pruned from `previousSnapshots` after each snapshot.

### App Bundle Grouping (3-Tier)

For each ProcessEntry:

**Tier 1 — Path-based**: Walk up `URL(fileURLWithPath: entry.path)` checking `pathExtension == "app"`. If found, use `Bundle(url:)` to get bundle ID and display name.

**Tier 2 — PPID chain**: If no `.app` in path, walk parent PIDs (up to 5 levels via sysctl). For each parent, check if its path is inside a `.app` bundle.

**Tier 3 — Launchd service mapping**: Check if the process's label maps to a known bundle via XPC service lookup (reading the bundle's `XPCServices` directory or `Contents/XPCServices/*.xpc/Contents/Info.plist`).

**Fallback**: Group under "System Processes" category.

Bundle info (bundle ID, display name, bundle path) is cached in `bundleCache` since bundles don't change at runtime.

Sort: processes within groups by CPU descending. Groups by total CPU descending (default).

### System-Wide Metrics

**Memory**: `host_statistics64(mach_host_self(), HOST_VM_INFO64)` -> `vm_statistics64_data_t`
- Used = (active_count + wire_count + compressor_page_count) x vm_page_size
- Cached = inactive_count x vm_page_size
- Total from `ProcessInfo.processInfo.physicalMemory`

**CPU**: `host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO)`:
- Sum per-core ticks for USER, SYSTEM, IDLE, NICE
- Compute delta from `previousCPUTicks`
- **Deallocate** `processor_info_array_t` with `vm_deallocate` after use

**Uptime**: `ProcessInfo.processInfo.systemUptime`

**History**: Append current CPU/memory percentage to ring buffers (max 30 entries).

### Public Interface

```swift
actor ProcessMonitor {
    func snapshot() -> [ProcessEntry]
    func groupedByApp(_ entries: [ProcessEntry]) -> [AppGroup]
    func systemMetrics() -> SystemMetrics
}
```

---

## ViewModel: ProcessListViewModel

```swift
@Observable
@MainActor
final class ProcessListViewModel {
    var appGroups: [AppGroup] = []
    var systemMetrics: SystemMetrics?
    var searchText: String = ""
    var sortOrder: SortOrder = .cpu
    var selectedGroupID: String?
    var selectedProcessID: ProcessEntry.Identity?
    var isInspectorVisible: Bool = false
    var isLoading: Bool = false

    private let monitor: ProcessMonitor
    private var refreshTask: Task<Void, Never>?
    private var iconCache: [String: NSImage] = [:]    // bundlePath -> NSImage
    private var lastPositions: [String: Int] = [:]     // group ID -> last sort position
}
```

### SortOrder

```swift
enum SortOrder: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case memory = "Memory"
    case name = "Name"
    case processes = "Processes"
    var id: String { rawValue }
}
```

### Refresh Loop

```swift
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
```

`refreshInterval` is read from `@AppStorage`.

### Sort Stability

Only re-sort a row if:
- CPU changed by more than 2% since last position assignment
- Memory changed by more than 50MB since last position assignment

Track `lastPositions` dictionary mapping group ID to its last sorted index. On each refresh, compute the "ideal" sorted position. Only move if the delta exceeds the threshold.

### Icon Resolution

```swift
@MainActor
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
```

Icons resolved lazily, cached permanently (they don't change at runtime).

### Quit Actions

**GUI apps** (has bundlePath): `NSRunningApplication(processIdentifier: pid)?.terminate()` for quit, `.forceTerminate()` for force quit.

**Daemon/system processes**: `kill(pid, SIGTERM)` for quit, `kill(pid, SIGKILL)` for force quit.

On failure (EPERM): show alert "Could not quit [name]. You may not have permission."

### Filtering & Sorting

- Search: case-insensitive match on `displayName` OR any child process `name`
- Sort by selected `SortOrder` with damped stability
- System processes respect the "Show system processes" preference toggle

---

## Views

### ContentView

```swift
NavigationSplitView {
    VStack(spacing: 0) {
        SystemOverviewBar(metrics: viewModel.systemMetrics)
        Divider()
        Table(of: AppGroup.self, selection: $viewModel.selectedGroupID,
              sortOrder: $viewModel.tableSortOrder) {
            // columns...
        } rows: {
            // AppGroup rows with disclosure
        }
    }
    .searchable(text: $viewModel.searchText, prompt: "Filter applications...")
    .toolbar { /* sort picker, inspector toggle, refresh button */ }
} detail: {
    if viewModel.isInspectorVisible {
        ProcessInspectorView(viewModel: viewModel)
    }
}
.task { viewModel.start() }
.frame(minWidth: 700, minHeight: 500)
```

Single window. Remembers size/position via SwiftUI state restoration. Quit on window close.

### SystemOverviewBar

Compact strip with `.ultraThinMaterial` background:

- **CPU**: SwiftUI `Gauge` (circular or linear) + percentage label + Swift Charts sparkline (60s history)
- **Memory**: `Gauge` + "Used X.X GB / Total Y.Y GB" + "Cached: Z.Z GB" + sparkline
- **Uptime**: Formatted as "Xd Xh Xm" or "Xh Xm"

Sparklines use Swift Charts `Chart { LineMark }` with `.interpolationMethod(.monotone)`. Minimal axis labels, small height (~30pt).

Memory gauge color: green (< 65%), orange (65-85%), red (> 85%).

### AppGroupRow

Inside Table:
- Disclosure triangle for expand/collapse
- App icon (20x20) from ViewModel icon cache, fallback SF Symbol `gearshape`
- Display name (`.body.weight(.medium)`, line limit 1)
- Process count subtitle if > 1 (`.caption2`, `.secondary`)
- Stat columns: CPU, Memory, Threads — right-aligned, `.monospacedDigit`

Expanded children:
- Indented with system-standard indent
- Process name (`.callout`, `.monospaced`)
- PID label (`.caption2`, `.tertiary`)
- Same stat columns

Context menus:
- App group: "Quit [name]", "Force Quit [name]" (role: `.destructive`)
- Child process: "Quit [name] (PID)", "Force Quit", "Copy PID", "Copy Path"

Copy actions use `NSPasteboard.general`.

### ProcessInspectorView

Toggleable sidebar. Shows based on selection:

**When app group selected**: App icon (64x64), display name, bundle ID, bundle path, total processes, aggregated CPU/memory/threads, list of child process names.

**When child process selected**: Process name, full path, PID, parent PID + parent name, user, architecture, start time, CPU%, memory, threads.

Uses `Form` with `LabeledContent` for clean label/value pairs.

### SettingsView

```swift
Settings {
    TabView {
        GeneralSettingsTab()
            .tabItem { Label("General", systemImage: "gear") }
        ColumnsSettingsTab()
            .tabItem { Label("Columns", systemImage: "tablecells") }
    }
}
```

**General tab**: Refresh interval (`Picker` with 1s/2s/3s/5s/10s), default sort order (`Picker`), show system processes (`Toggle`), launch at login (`Toggle` via SMAppService), number format (`Picker`: GB/GiB).

**Columns tab**: `Toggle` per optional column — Threads (default ON), PID (OFF), Process Count (OFF), Architecture (OFF). CPU and Memory always visible, not toggleable.

All settings via `@AppStorage`.

---

## Formatting Rules

| Metric | Format |
|---|---|
| CPU < 0.1% | "—" |
| CPU 0.1–99.9% | "%.1f%%" |
| CPU >= 100% | "%.0f%%" |
| Memory >= 1024 MB | "%.1f GB" (or GiB per setting) |
| Memory < 1024 MB | "%.0f MB" (or MiB per setting) |
| Uptime > 24h | "Xd Xh Xm" |
| Uptime <= 24h | "Xh Xm" |

---

## Cold Start Behavior

First refresh cycle (0-2 seconds after launch):
- Process list appears immediately
- CPU columns show "—" (dashes) for all processes
- Memory and thread columns show real values
- System overview CPU gauge shows 0% with "—" label
- After second sample (2s), all CPU values populate

---

## Error Handling

| Scenario | Behavior |
|---|---|
| Process exits between enumerate and query | Skip silently |
| proc_pidinfo returns EPERM | Show row with name/PID, dashes for stats |
| Kill fails (EPERM) | Show alert: "Could not quit [name]. You may not have permission." |
| Empty search results | Standard "No Results" placeholder |
| No processes found (shouldn't happen) | Show "Unable to enumerate processes" message |

---

## Settings Persistence

All settings stored in `UserDefaults` via `@AppStorage`:

| Key | Type | Default |
|---|---|---|
| `refreshInterval` | Double | 2.0 |
| `defaultSortOrder` | String | "CPU" |
| `showSystemProcesses` | Bool | true |
| `launchAtLogin` | Bool | false |
| `numberFormat` | String | "decimal" |
| `showThreadsColumn` | Bool | true |
| `showPIDColumn` | Bool | false |
| `showProcessCountColumn` | Bool | false |
| `showArchitectureColumn` | Bool | false |

---

## Swift 6 Concurrency Rules

- All model types are `Sendable` structs (implicit conformance via value-type stored properties)
- `ProcessMonitor` is an `actor` — serializes access to mutable state
- `ProcessListViewModel` is `@MainActor` — all UI state mutations on main thread
- `NSImage` never crosses actor boundaries — resolved on `@MainActor` from `bundlePath`
- `SortOrder` enum explicitly marked `Sendable`
- No `@unchecked Sendable`, no `nonisolated(unsafe)`
- `mach_timebase_info` ratio stored as `let` on actor instance

---

## Testing Strategy

All tests run on macOS only (no Linux testing). Use Swift Testing framework.

**Unit tests (ProcessMonitor)**:
- `snapshot()` returns non-empty array
- CPU delta is 0% on first sample
- Grouping combines processes from same .app bundle
- System metrics returns valid memory (> 0, < physical total)
- Bundle cache is populated after grouping

**Unit tests (ViewModel)**:
- Filtering by search text works on display name and child process names
- Sort order produces correct ordering
- Sort stability prevents unnecessary row movement
- Icon cache returns consistent results

**Integration tests**:
- End-to-end: start ViewModel, wait for 2 refreshes, verify non-zero CPU values
- Quit action on a test process (spawn a subprocess, verify it terminates)

**Manual verification**:
- Process count roughly matches Activity Monitor
- Chrome/Electron apps group their helper processes correctly
- Memory values match Activity Monitor within 5%
- App consumes < 2% CPU at 2s refresh interval

---

## Scope Exclusions (V2+)

- Network I/O metrics
- Disk I/O metrics
- GPU metrics
- Startup items tab
- Menu bar extra / status bar icon
- Keyboard shortcuts for quit/force quit actions
- Open files / ports list in inspector
- Per-process sparkline graphs
- Historical data persistence
