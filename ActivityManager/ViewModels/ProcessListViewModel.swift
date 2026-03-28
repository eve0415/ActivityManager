import Foundation
import Observation
import AppKit

nonisolated enum Tab: String, Sendable {
    case processes
    case performance
}

nonisolated enum PerformanceMetric: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case memory = "Memory"
    var id: String { rawValue }
}

@Observable
@MainActor
final class ProcessListViewModel {
    // MARK: - Public State

    var appGroups: [AppGroup] = []
    var systemMetrics: SystemMetrics?
    var searchText: String = ""
    var sortOrder: SortOrder = .cpu
    var sortAscending: Bool = false
    var selectedGroupID: String?
    var expandedGroupIDs: Set<String> = []
    var focusedGroupIndex: Int?
    var getInfoGroupID: String?
    var selectedTab: Tab = .processes
    var selectedPerformanceMetric: PerformanceMetric = .cpu
    var showPerCore: Bool = false
    var showSystemProcesses: Bool {
        didSet { UserDefaults.standard.set(showSystemProcesses, forKey: "showSystemProcesses") }
    }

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

    var useBinaryUnits: Bool {
        UserDefaults.standard.string(forKey: "numberFormat") == "binary"
    }

    // MARK: - Init

    init(monitor: ProcessMonitor = ProcessMonitor()) {
        self.monitor = monitor

        // Read default sort order from settings
        if let stored = UserDefaults.standard.string(forKey: "defaultSortOrder"),
           let order = SortOrder(rawValue: stored) {
            self.sortOrder = order
        }

        // Read show system processes from settings
        if UserDefaults.standard.object(forKey: "showSystemProcesses") == nil {
            self.showSystemProcesses = true
        } else {
            self.showSystemProcesses = UserDefaults.standard.bool(forKey: "showSystemProcesses")
        }

        // Read default per-core preference
        self.showPerCore = UserDefaults.standard.bool(forKey: "defaultPerCore")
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
        // Sync preferences that may change via Settings window
        syncPreferences()

        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(entries)
        await monitor.updateProcessCount(entries.count)
        let metrics = await monitor.systemMetrics()

        self.appGroups = applyFiltersAndSort(groups)
        self.systemMetrics = metrics
    }

    private func syncPreferences() {
        let storedShowSystem = UserDefaults.standard.object(forKey: "showSystemProcesses") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "showSystemProcesses")
        if showSystemProcesses != storedShowSystem {
            showSystemProcesses = storedShowSystem
        }
    }

    // MARK: - Filtering & Sorting

    private func applyFiltersAndSort(_ groups: [AppGroup]) -> [AppGroup] {
        var filtered = groups

        if !showSystemProcesses {
            filtered = filtered.filter { $0.bundlePath != nil }
        }

        if !searchText.isEmpty {
            let query = searchText.lowercased()
            filtered = filtered.filter { group in
                group.displayName.lowercased().contains(query) ||
                group.processes.contains { $0.name.lowercased().contains(query) }
            }
        }

        let ideallySorted = sortGroups(filtered)
        return applyDampedSort(ideallySorted)
    }

    private func sortGroups(_ groups: [AppGroup]) -> [AppGroup] {
        let asc = sortAscending
        switch sortOrder {
        case .cpu:
            return groups.sorted { asc ? $0.totalCPU < $1.totalCPU : $0.totalCPU > $1.totalCPU }
        case .memory:
            return groups.sorted { asc ? $0.totalMemoryBytes < $1.totalMemoryBytes : $0.totalMemoryBytes > $1.totalMemoryBytes }
        case .name:
            let order: ComparisonResult = asc ? .orderedAscending : .orderedDescending
            return groups.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == order }
        case .processes:
            return groups.sorted { asc ? $0.processCount < $1.processCount : $0.processCount > $1.processCount }
        }
    }

    private func applyDampedSort(_ ideallySorted: [AppGroup]) -> [AppGroup] {
        guard !lastSortedOrder.isEmpty else {
            lastSortedOrder = ideallySorted.map(\.id)
            lastGroupValues = Dictionary(uniqueKeysWithValues: ideallySorted.map {
                ($0.id, (cpu: $0.totalCPU, memory: $0.totalMemoryBytes))
            })
            return ideallySorted
        }

        let cpuThreshold = 2.0
        let memoryThreshold: UInt64 = 50 * 1_048_576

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
                shouldResort = true
                break
            }
        }

        let currentIDs = Set(ideallySorted.map(\.id))
        if lastSortedOrder.contains(where: { !currentIDs.contains($0) }) {
            shouldResort = true
        }

        let result: [AppGroup]
        if shouldResort {
            result = ideallySorted
            lastSortedOrder = ideallySorted.map(\.id)
        } else {
            var groupMap = Dictionary(uniqueKeysWithValues: ideallySorted.map { ($0.id, $0) })
            var ordered: [AppGroup] = []
            for id in lastSortedOrder {
                if let group = groupMap.removeValue(forKey: id) {
                    ordered.append(group)
                }
            }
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
