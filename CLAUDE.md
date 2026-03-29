# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

macOS native process monitor (Activity Monitor clone) built with Swift 6 and SwiftUI. Groups child processes under parent `.app` bundles with aggregated CPU, memory, disk I/O, and network metrics.

## Build & Test

Pure Xcode project — no Package.swift or Makefile.

```bash
# Build
xcodebuild -scheme ActivityManager -configuration Debug build

# Run all tests (Swift Testing framework)
xcodebuild -scheme ActivityManager test
```

Tests use Swift Testing (`@Suite`, `@Test`, `#expect`) — not XCTest.

## Architecture

MVVM + actor service layer:

- **Models/** — `Sendable` structs (`ProcessEntry`, `AppGroup`, `SystemMetrics`, etc.)
- **Services/ProcessMonitor** — `actor` that calls libproc/IOKit/SystemConfiguration syscalls
- **ViewModels/ProcessListViewModel** — `@Observable @MainActor`, owns refresh loop and UI state
- **Views/** — SwiftUI views composed from small single-responsibility components

## Key Constraints

- **Swift 6 strict concurrency** — all shared state must be `Sendable` or actor-isolated. Use `nonisolated` for thread-safe constants.
- **App Sandbox disabled** — required for `proc_listallpids` and other libproc syscalls. Do not re-enable.
- **No external dependencies** — only system frameworks (SwiftUI, AppKit, Darwin, IOKit, SystemConfiguration, Observation).
- **macOS 26.0+ deployment target**

## Commit Style

Conventional commits: `fix:`, `feat:`, `refactor:`, `chore:`, `docs:`, `test:`

## Code Style

- Formatted by `swift-format` (Apple's official formatter) — runs automatically via hook after every edit
- Linted by SwiftLint (config in `.swiftlint.yml`)
- `// MARK: -` for section organization
- Minimal comments — code should be self-explanatory
