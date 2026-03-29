# Activity Manager

[![macOS](https://img.shields.io/badge/macOS-26.0%2B-blue?logo=apple)](https://github.com/eve0415/ActivityManager)
[![Swift](https://img.shields.io/badge/Swift-6-orange?logo=swift)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/eve0415/ActivityManager?style=social)](https://github.com/eve0415/ActivityManager/stargazers)
[![GitHub issues](https://img.shields.io/github/issues/eve0415/ActivityManager)](https://github.com/eve0415/ActivityManager/issues)

A modern, open-source process monitor for macOS — like Windows Task Manager, but native.

<!-- TODO: Add screenshots
![Process List](screenshots/process-list.png)
![Performance Tab](screenshots/performance-tab.png)
-->

## Why Activity Manager?

macOS Activity Monitor shows every subprocess as its own row. Open Chrome and you'll see "Google Chrome Helper (Renderer)", "Google Chrome Helper (GPU)", "Google Chrome (Native)" — a dozen scattered entries. Want to know how much memory Chrome is actually using? Good luck adding those up in your head.

Windows Task Manager solved this years ago: one row per app with aggregated CPU and memory, expandable to reveal individual subprocesses. You get the at-a-glance answer ("Chrome is eating 4 GB") without the noise, and you can still drill down when you need the detail.

Nothing on macOS does this. iStat Menus, Stats, iStatistica Pro, htop — they're either menu-bar-only monitors or they still show flat process lists. Nobody has built the grouped, hierarchical view.

So Activity Manager fills that gap. It's a native Swift/SwiftUI app that walks each process's file path up to its parent `.app` bundle and aggregates everything under it. One row per app. Expand to see subprocesses. Real system monitoring, not just a pretty graph.

## Features

### Process Management

- **App-level grouping** — child processes automatically grouped under parent `.app` bundles with aggregated CPU, memory, and disk I/O
- **Expandable rows** — click to see individual subprocesses within each app
- **Three-section view** — processes categorized as Apps, Background, or System
- **Search** — real-time filtering across app and process names
- **Sorting** — six sort options (CPU, memory, name, process count, disk read, disk write) with damping to prevent UI thrashing
- **Process actions** — Quit (SIGTERM) and Force Quit (SIGKILL) for individual processes or entire app groups
- **Configurable columns** — toggle threads, PID, process count, architecture, disk read/write

### System Performance

- **CPU** — total usage with user/system split, per-core grid distinguishing P-cores and E-cores, sparkline history
- **Memory** — pressure gauge with 5-minute history, composition bar (Active / Wired / Compressed / Cached / Free)
- **Disk I/O** — per-disk throughput charts, operations/sec, latency, volume capacity info
- **Network** — per-interface throughput charts, packets/sec, IP and MAC address details

### Preferences

- Refresh interval (1–10 seconds)
- Launch at login
- Decimal (GB/MB) or binary (GiB/MiB) units
- Default sort order
- Per-core CPU view toggle
- Column visibility

## Getting Started

### Prerequisites

- macOS 26.0 or later
- Xcode with Swift 6 toolchain

### Build & Run

```bash
git clone https://github.com/eve0415/ActivityManager.git
cd ActivityManager
open ActivityManager.xcodeproj
```

Build and run with **Cmd+R** in Xcode, or from the terminal:

```bash
xcodebuild -scheme ActivityManager -configuration Debug build
```

### A Note on App Sandbox

Activity Manager reads system process information using `libproc` APIs (`proc_listallpids`, `proc_pidinfo`, etc.), which require the App Sandbox to be disabled. This is necessary for the app to function — there is no sandboxed alternative for process monitoring.

If you run the built app outside of Xcode, macOS Gatekeeper may show a warning because the app is unsigned. To allow it: open **System Settings > Privacy & Security**, scroll to the Security section, and click **Open Anyway** next to the Activity Manager entry.

## Built With

- **Swift 6** with strict concurrency checking — all shared state is `Sendable` or actor-isolated
- **SwiftUI** and **SwiftUI Charts** for the entire interface
- **Actor-based architecture** — `ProcessMonitor` actor wraps all system calls for thread-safe concurrent access
- **Direct system calls** — libproc, IOKit, and SystemConfiguration with no wrapper libraries
- **Zero external dependencies** — only Apple system frameworks

## Development

### Running Tests

```bash
xcodebuild -scheme ActivityManager test
```

Tests use the [Swift Testing](https://developer.apple.com/xcode/swift-testing/) framework (`@Suite`, `@Test`, `#expect`).

### Architecture

MVVM with an actor service layer:

```
ActivityManager/
├── Models/              Sendable data structs (ProcessEntry, AppGroup, SystemMetrics, ...)
├── Services/
│   └── ProcessMonitor   Actor wrapping libproc/IOKit/SystemConfiguration syscalls
├── ViewModels/
│   └── ProcessListViewModel   @Observable @MainActor — refresh loop, filtering, sorting
└── Views/
    ├── Components/      Reusable UI components (gauges, charts, headers)
    ├── ContentView      Tab switcher (Processes / Performance)
    ├── ProcessesTabView Process list with collapsible sections
    ├── PerformanceTabView   CPU, memory, disk, network detail views
    └── SettingsView     Preferences window
```

### Code Style

- Formatted by [swift-format](https://github.com/swiftlang/swift-format) (runs automatically via git hook)
- Linted by [SwiftLint](https://github.com/realm/SwiftLint) (config in `.swiftlint.yml`)
- [Conventional commits](https://www.conventionalcommits.org/): `feat:`, `fix:`, `refactor:`, `chore:`, `test:`, `docs:`

## Contributing

Issues and pull requests are welcome. For larger changes, please [open an issue](https://github.com/eve0415/ActivityManager/issues/new) first to discuss what you'd like to change.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

---

If you find Activity Manager useful, consider giving it a :star:
