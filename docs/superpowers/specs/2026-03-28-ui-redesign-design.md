# ActivityManager UI/UX Redesign — Design Specification

## Context

The current ActivityManager app has a working MVVM architecture with process grouping, but the UI is a prototype: a 2-column NavigationSplitView with a broken inspector, non-functional column headers, dead-wired Settings toggles, and no performance visualization beyond tiny sparklines. Electron apps (Discord, Slack) show split rows due to a bundle resolution bug.

This redesign transforms the app into a tab-based task manager inspired by Windows Task Manager but with native macOS aesthetics — information-dense, system-default styling, and full use of Apple frameworks only.

---

## Design Decisions (from user interview)

| Decision | Choice |
|---|---|
| Layout model | Tab-based (Processes + Performance tabs) |
| Tab style | Segmented control in toolbar |
| Sorting UX | Clickable column headers with sort direction arrow |
| Detail view | Inline expansion + Get Info sheet (double-click or right-click) |
| Performance layout | Sidebar nav + large graph (Windows Task Manager style) |
| Performance scope | CPU + Memory only (Disk/Network greyed out for later) |
| CPU graph detail | Aggregate + per-core toggle (grid grouped by P/E cores) |
| Memory graph | Line graph + horizontal stacked composition bar |
| Summary strip | Compact: "CPU: 22%  Memory: 8.2/16GB  312 Processes" |
| Table implementation | Keep LazyVStack, add selection/hover/keyboard |
| Inspector | Removed entirely (replaced by Get Info sheet) |
| End Task button | None — right-click context menu only |
| Search | .searchable (Cmd+F), Processes tab only |
| System processes toggle | Moved to View menu (Cmd+Shift+S) |
| History buffer | 5 minutes (150 data points at 2s interval) |
| Window chrome | Standard macOS window with toolbar |
| Visual density | Information-dense (~28px rows) |
| Aesthetics | System defaults with precision |
| CPU color coding | < 30% default, 30-70% orange, > 70% red |
| Get Info data | Live-updating (not snapshot) |
| Tab state | Preserved when switching (both views stay alive) |
| Default tab | Processes |
| Sidebar mini-previews | Live sparklines |
| Window size | Keep 700x500 min, 900x650 default |
| Settings | Keep 2 tabs, add Performance section to General |
| App name | Keep "Activity Manager" |

---

## Architecture

### Tab Switching

Replace `NavigationSplitView` with a `ZStack` containing both tab views. The inactive tab uses `opacity(0)` + `allowsHitTesting(false)` to stay alive but hidden. A segmented `Picker` in the toolbar switches between them.

```
Window("Activity Manager")
  └── ContentView
       ├── Toolbar: [Segmented Picker]
       └── ZStack
            ├── ProcessesTabView      (opacity 1 / 0)
            │    ├── CompactSummaryStrip
            │    ├── SortableColumnHeaders
            │    └── ScrollView > LazyVStack > AppGroupRow
            │    └── .sheet(GetInfoSheet)
            └── PerformanceTabView    (opacity 0 / 1)
                 └── NavigationSplitView
                      ├── PerformanceSidebarView
                      └── PerformanceDetailView
       └── .searchable (Cmd+F, Processes tab only)
       └── .commands { View menu }
```

### State Model

Single `ProcessListViewModel` serves both tabs:

```swift
// Tab state
var selectedTab: Tab = .processes

// Processes tab state
var sortOrder: SortOrder = .cpu
var sortAscending: Bool = false    // NEW
var selectedGroupID: String?
var focusedGroupIndex: Int?        // NEW: keyboard nav
var expandedGroupIDs: Set<String>  // NEW: persistent expansion
var getInfoGroupID: String?        // NEW: triggers sheet

// Performance tab state
var selectedPerformanceMetric: PerformanceMetric = .cpu
var showPerCore: Bool = false
```

### File Changes

**Modify:**
- `ContentView.swift` — Complete rewrite to tab container
- `AppGroupRow.swift` — Selection, hover, keyboard, new columns, CPU color, double-click
- `SystemOverviewBar.swift` — Slim to compact strip (or replace)
- `ProcessListViewModel.swift` — Tab state, sort direction, expansion tracking, keyboard nav, Get Info state
- `ProcessMonitor.swift` — Per-core tracking, extended history, Electron grouping fix
- `SystemMetrics.swift` — Per-core data, free memory, core layout
- `SettingsView.swift` — Performance section in General tab
- `MetricGauge.swift` — Support both compact and large graph modes
- `StatCell.swift` — Color thresholds (normal/warning/critical)
- `ActivityManagerApp.swift` — Add View menu commands

**Create:**
- `ProcessesTabView.swift` — Processes tab content
- `PerformanceTabView.swift` — Performance tab container
- `PerformanceSidebarView.swift` — CPU/Memory sidebar with mini sparklines
- `PerformanceDetailView.swift` — Large graph + stats
- `PerCoreGridView.swift` — Grid of mini per-core CPU graphs
- `GetInfoSheet.swift` — Modal process detail sheet
- `SortableColumnHeader.swift` — Clickable header with sort arrow
- `MemoryCompositionBar.swift` — Horizontal stacked memory bar
- `PerCoreMetrics.swift` — Per-core CPU data model (or inline in SystemMetrics)

**Delete:**
- `ProcessInspectorView.swift` — Replaced by GetInfoSheet

---

## Processes Tab

### Compact Summary Strip

Single-line bar pinned above the process list:

```
CPU: 22%    Memory: 8.2 / 16.0 GB    312 Processes
```

Uses `.ultraThinMaterial` background, `.caption`/`.body` fonts, monospaced digits.

### Sortable Column Headers

Row of `SortableColumnHeader` views. Tapping a header sets sort to that column (descending). Tapping again toggles ascending. Active column shows chevron.up / chevron.down SF Symbol.

Columns:
- Application (always visible, left-aligned)
- CPU (always visible, width 70, right-aligned)
- Memory (always visible, width 80, right-aligned)
- Threads (optional, width 60, default ON)
- PID (optional, width 60, default OFF)
- Process Count (optional, width 40, default OFF)
- Architecture (optional, width 70, default OFF)

All optional columns controlled by existing `@AppStorage` toggles in Settings.

### Process List (LazyVStack)

Existing pattern with enhancements:

- **Selection highlight**: Blue accent background at 10% opacity on selected row
- **Hover effect**: Subtle background change on hover (`.onHover`)
- **Double-click**: Opens Get Info sheet (`viewModel.getInfoGroupID = group.id`)
- **Keyboard navigation**: ↑↓ moves selection, ←→ or Enter for expand/collapse, Cmd+I for Get Info
- **New columns**: PID (lead process), Process Count, Architecture — rendered when settings enabled
- **CPU color**: < 30% default color, 30-70% `.orange`, > 70% `.red`
- **Context menu**: Quit, Force Quit, Get Info (new), Copy PID (for expanded children)

### Get Info Sheet

Modal `.sheet` bound to `viewModel.getInfoGroupID`. Live-updating from ViewModel data.

Content:
- 64x64 app icon
- App display name (`.title3.semibold`)
- Bundle ID (`.caption.secondary`)
- Form with: Bundle Path, Total CPU, Total Memory, Total Threads
- GroupBox listing all child processes with individual CPU/Memory/Threads, PID
- Quit and Force Quit buttons
- Dismisses on Esc, close button, or if process group disappears

---

## Performance Tab

### Layout

`NavigationSplitView` with narrow sidebar (~120px) and detail area.

### Sidebar

Four items:
- **CPU**: Mini sparkline (last 60s subset of 5min history) + current percentage. Tappable.
- **Memory**: Mini sparkline + current percentage. Tappable.
- **Disk**: Label only, greyed out, disabled. "Coming soon" subtitle.
- **Network**: Label only, greyed out, disabled. "Coming soon" subtitle.

Selected item highlighted with system accent color.

### CPU Detail View

- **Header**: "CPU" label + current percentage
- **Large Chart**: Swift Charts `LineMark`, 5 minutes of history, visible time axis (60s marks), Y axis 0-100%
- **Per-Core Toggle**: Button below chart. When ON, chart replaced by `PerCoreGridView`.
- **Stats Grid**: Cores (XP + YE), Total threads, Total processes, User %, System %, Uptime

### Per-Core Grid View

`LazyVGrid` with two sections:
- "Performance Cores" header → grid of mini charts (one per P-core)
- "Efficiency Cores" header → grid of mini charts (one per E-core)

Each mini chart: ~80x50pt, `LineMark` with 150 data points, core label below, current % label.

Core classification from `sysctl hw.perflevel0.logicalcpu` / `hw.perflevel1.logicalcpu`. Intel Macs: single group, all cores.

### Memory Detail View

- **Header**: "Memory" label + "X.X / Y.Y GB"
- **Large Chart**: Memory pressure % over 5 minutes
- **Composition Bar**: Horizontal stacked bar showing Active, Wired, Compressed, Cached, Free segments with color legend
- **Stats Grid**: In Use, Cached, Wired, Compressed, Free, Swap (if applicable)

---

## Data Layer Changes

### ProcessMonitor

1. **History buffer**: `maxHistoryCount` 30 → 150
2. **Per-core tracking**: Store `previousPerCoreTicks: [[UInt64]]?`, compute per-core deltas in existing `host_processor_info` loop
3. **Core classification**: `sysctlbyname("hw.perflevel0.logicalcpu")` / `hw.perflevel1.logicalcpu`, cached once
4. **Per-core history**: `perCoreHistory: [[Double]]` ring buffers, same 150 max
5. **Electron grouping fix**: `findBundleInPath` walks to OUTERMOST `.app` instead of returning on first match. Correctly groups nested helpers like `Discord Helper (GPU).app` inside `Discord.app`.

### SystemMetrics

New fields:
- `perCoreUsage: [Double]` — current per-core CPU %
- `perCoreHistory: [[Double]]` — per-core history buffers
- `performanceCoreCount: Int` — P-cores (or all on Intel)
- `efficiencyCoreCount: Int` — E-cores (0 on Intel)
- `freeMemoryBytes: UInt64` — for composition bar (total - used - cached)

---

## Settings Changes

### General Tab

Add "Performance" section:
- History Duration: 5 min (default). Read-only label for now; configurable picker later.
- Per-Core View: Toggle (default OFF). Controls initial state when opening Performance tab.

### Columns Tab

All four optional columns now actually render in the process list:
- Threads (default ON) — already works
- PID (default OFF) — now renders
- Process Count (default OFF) — now renders
- Architecture (default OFF) — now renders

### View Menu

Add to app commands:
- "Show System Processes" toggle with Cmd+Shift+S keyboard shortcut
- Bound to ViewModel property that syncs with UserDefaults

---

## Verification Plan

1. **Build**: App compiles with zero warnings under Swift 6 strict concurrency
2. **Processes tab**: Process list renders with clickable sortable columns, selection highlighting, keyboard navigation
3. **Grouping**: Discord, Slack, VS Code, Chrome all show as single grouped rows with expandable children
4. **Get Info**: Double-click opens sheet with live-updating stats, Quit/Force Quit work
5. **Performance tab**: CPU and Memory graphs render with 5-minute history, per-core grid shows P/E core grouping
6. **Tab switching**: State (scroll, expansion, selection) preserved when switching between Processes and Performance
7. **Settings**: All four optional columns render when enabled
8. **View menu**: Show System Processes toggle works with keyboard shortcut
9. **Tests**: Existing tests pass, new tests for per-core metrics and grouping fix
10. **Memory**: App stays under 2% CPU at 2s refresh, per-core tracking adds < 25KB
