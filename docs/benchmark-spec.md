# Benchmark Feature Specification

## Overview

Add a synthetic workload benchmarking suite to ActivityManager that measures CPU, Memory, Disk I/O, and Network performance, producing composite and per-subsystem scores normalized against a fixed hardware baseline (M1 MacBook Air = 1000).

## UI Design

### Placement
- New **"Benchmark"** tab — third tab alongside Processes and Performance
- Segmented picker in toolbar: `[Processes] [Performance] [Benchmark]`

### States

#### Idle State (Pre-Run)
- **Hardware summary**: Chip name, core layout (P+E), total RAM, disk model, macOS version
- **Subsystem toggles**: Checkboxes for CPU, Memory, Disk, Network (all enabled by default)
- **"Run Benchmark" button**: Prominent, centered
- **Estimated duration**: Dynamic based on selected subsystems (~5.2 min for all)

#### Running State
- **Progress bar**: Overall completion percentage
- **Test checklist**: Shows each test with status:
  - Checkmark + score for completed tests
  - Arrow + "running..." for active test
  - Circle for pending tests
- **Live metric chart**: Shows the active subsystem's real-time metric (e.g., CPU usage chart during CPU tests). Reuses existing chart components (MetricGauge, ThroughputChart).
- **Elapsed time counter**
- **Cancel button**: Stops benchmark, transitions to results with partial data

#### Results State
- **Composite score**: Large headline number (sum of subsystem scores)
- **Hardware context**: Chip, cores, RAM, macOS version (from idle state info)
- **Per-subsystem scores**: 4 cards/rows, one per subsystem
  - Expandable breakdown showing individual test scores
  - Score bars showing relative performance
- **Thermal warning**: Icon/badge on tests affected by throttling
- **"Run Again" button** to restart

### Results Breakdown (Expandable)
```
Overall Score: 8,530

▼ CPU                          2,150
  ├ Matrix Multiply (SC)         580
  ├ Prime Sieve (SC)             520
  ├ LZ Compression (SC)          540
  ├ Array Sort (SC)              510
  ├ Matrix Multiply (All-Core)   ...
  ├ Prime Sieve (All-Core)       ...
  ├ LZ Compression (All-Core)    ...
  ├ Array Sort (All-Core)        ...
  ├ Matrix Multiply (P-Core)     ...
  ├ ... (P-Core variants)
  ├ ... (E-Core variants)
  └ SIMD Vector Ops              ...

▶ Memory                       1,980
▶ Disk I/O                     2,800
▶ Network                      1,600
```

## Test Inventory

### CPU Tests (17 tests)

#### Single-Core (4 tests)
Each runs on one thread, no core affinity:
1. **Matrix Multiply** — Dense matrix multiplication (Double precision). Exercises FP pipeline and cache hierarchy.
2. **Prime Sieve** — Sieve of Eratosthenes. Integer/branch-heavy workload.
3. **LZ Compression** — Compress/decompress synthetic data block. Mixed integer + memory access.
4. **Array Sort** — Sort large random arrays. Tests comparison throughput and cache efficiency.

#### Multi-Core — All Cores (4 tests)
Same 4 algorithms, spawning `totalCores` threads (P + E combined):
5. Matrix Multiply (All-Core)
6. Prime Sieve (All-Core)
7. LZ Compression (All-Core)
8. Array Sort (All-Core)

#### Multi-Core — P-Cores Only (4 tests)
Same 4 algorithms, spawning `performanceCores` threads with `.userInteractive` QoS:
9. Matrix Multiply (P-Core)
10. Prime Sieve (P-Core)
11. LZ Compression (P-Core)
12. Array Sort (P-Core)

#### Multi-Core — E-Cores Only (4 tests)
Same 4 algorithms, spawning `efficiencyCores` threads with `.background` QoS:
13. Matrix Multiply (E-Core)
14. Prime Sieve (E-Core)
15. LZ Compression (E-Core)
16. Array Sort (E-Core)

#### SIMD (1 test)
17. **Accelerate SIMD** — vDSP_mmul / cblas_dgemm via Accelerate framework. Single-threaded. Measures vector unit throughput.

### Memory Tests (3 tests)
18. **Sequential Bandwidth** — Read/write large contiguous arrays (memcpy/memset or Accelerate). Measures GB/s.
19. **Random Access Latency** — Pointer-chase through randomized linked list exceeding L3 cache. Measures nanoseconds.
20. **Allocation Pressure** — Rapid malloc/free of varying-size blocks. Measures allocations/sec.

### Disk I/O Tests (3 tests)
Test file size: **1 GB**, created in `NSTemporaryDirectory()`, auto-cleaned after test.

21. **Sequential Read/Write** — Large contiguous file I/O with `F_NOCACHE` (bypass OS buffer cache). Measures GB/s throughput.
22. **Random 4K IOPS** — Random 4KB reads/writes across the test file. OS cache allowed. Measures IOPS.
23. **Mixed Workload** — 70% sequential / 30% random access. OS cache allowed. Measures combined throughput.

### Network Tests (3 tests)
All tests use **loopback (127.0.0.1)** — no external network required.

24. **TCP Throughput** — Establish TCP connection, push maximum data. Measures GB/s.
25. **UDP Throughput** — Send UDP datagrams at maximum rate. Measures GB/s / packets per second.
26. **Connection Latency** — Repeated TCP connect + round-trip on loopback. Measures microseconds.

## Test Execution

### Per-Test Lifecycle
1. **Warmup phase**: 2 seconds — run workload, discard results
2. **Scoring phase**: 10 seconds — run workload, measure throughput/ops/latency
3. **Cleanup**: Release resources (memory buffers, file handles, sockets)
4. **Score computation**: Normalize raw result against M1 Air baseline

### Execution Model
- **In-process async tasks** using Swift concurrency
- Monitoring refresh loop continues during benchmark (feeds live charts)
- Each test runs as a detached `Task` with appropriate QoS
- Cancellation via cooperative `Task.isCancelled` checks

### Multi-Core Thread Management
- **All-Core**: `DispatchQueue.concurrentPerform(iterations: totalCores)` or Task groups
- **P-Core**: Threads with `QualityOfService.userInteractive` (biases toward P-cores)
- **E-Core**: Threads with `QualityOfService.background` (biases toward E-cores)
- Note: QoS-based core affinity is best-effort; macOS scheduler may still migrate threads

### Thermal Monitoring
- Monitor thermal state during benchmark via `ProcessInfo.processInfo.thermalState` or IOKit
- If throttling detected (`.serious` or `.critical`), flag affected test results
- Display warning icon next to affected scores in results view
- No cooldown pauses between tests — run continuously

## Scoring System

### Baseline
- **Reference machine**: M1 MacBook Air (base model) = 1000 per subsystem
- Baseline raw values must be hardcoded from actual M1 Air measurements
- Score formula: `score = (measured_raw / baseline_raw) * 1000`

### Aggregation
- **Within subsystem**: Geometric mean of individual test scores
  - `subsystemScore = geometricMean(test1Score, test2Score, ...)`
- **Composite**: Sum of subsystem scores (equal weight)
  - `composite = cpuScore + memoryScore + diskScore + networkScore`

### Score Interpretation
- 1000 = equivalent to M1 MacBook Air
- 2000 = twice as fast
- 500 = half as fast

## Data Persistence

**Ephemeral** — results are displayed after the run and discarded when the app closes. No local storage, no export.

## Architecture

### New Files

#### Models
- `BenchmarkResult.swift` — Result structs:
  - `BenchmarkResult` (composite score, subsystem results, hardware info, timestamp, thermal warnings)
  - `BenchmarkSubsystem` enum (cpu, memory, disk, network)
  - `SubsystemResult` (score, individual test results)
  - `BenchmarkTestResult` (name, score, raw value, unit, thermal flag, duration)
  - `HardwareInfo` (chip, cores, RAM, disk model, macOS version)
  - `BenchmarkTestConfig` (which subsystems are enabled)

#### Services
- `BenchmarkEngine.swift` — Actor:
  - Owns all workload implementations
  - Hardware detection (chip name, disk model via sysctl/IOKit)
  - Thermal state monitoring
  - Progress reporting via AsyncStream or callback
  - Cancellation support
  - Score computation with hardcoded M1 Air baselines

#### ViewModels
- `BenchmarkViewModel.swift` — `@Observable @MainActor`:
  - Benchmark state machine (idle → running → results)
  - Subsystem toggle state
  - Progress tracking (current test, completion %)
  - Results storage (ephemeral)
  - Live metric pass-through from ProcessMonitor

#### Views
- `BenchmarkTabView.swift` — Top-level tab container, switches between idle/running/results
- `BenchmarkIdleView.swift` — Hardware summary + subsystem toggles + run button
- `BenchmarkRunningView.swift` — Progress, test checklist, live chart, cancel button
- `BenchmarkResultsView.swift` — Composite score, expandable subsystem breakdown, hardware context

### Integration Points
- `ContentView.swift` — Add `.benchmark` case to `Tab` enum, add to segmented picker
- `ProcessListViewModel.swift` — Add `Tab.benchmark` case
- `BenchmarkEngine` reads `CoreLayout` info (can use same sysctl approach as ProcessMonitor)
- Live charts during benchmark reuse existing `MetricGauge` and `ThroughputChart` components

## Constraints
- **Swift 6 strict concurrency**: All benchmark types must be `Sendable`
- **No external dependencies**: Only system frameworks (Accelerate, Foundation, Darwin, Network)
- **App Sandbox disabled**: Required for some low-level disk operations
- **macOS 26.0+ deployment target**
