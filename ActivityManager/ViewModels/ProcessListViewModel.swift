import AppKit
import Foundation
import Observation

nonisolated enum Tab: String, Sendable {
  case processes
  case performance
  case benchmark
}

nonisolated enum PerformanceMetric: String, CaseIterable, Identifiable, Sendable {
  case cpu = "CPU"
  case memory = "Memory"
  case disk = "Disk"
  case network = "Network"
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

  // Disk/Network detail selection state
  var selectedDiskIDs: Set<String> = []
  var selectedInterfaceIDs: Set<String> = []

  // Section collapse state (persisted)
  var sectionAppsCollapsed: Bool {
    didSet { UserDefaults.standard.set(sectionAppsCollapsed, forKey: "sectionAppsCollapsed") }
  }
  var sectionBackgroundCollapsed: Bool {
    didSet {
      UserDefaults.standard.set(sectionBackgroundCollapsed, forKey: "sectionBackgroundCollapsed")
    }
  }
  var sectionSystemCollapsed: Bool {
    didSet { UserDefaults.standard.set(sectionSystemCollapsed, forKey: "sectionSystemCollapsed") }
  }

  // Categorized groups (derived from appGroups)
  var appSection: [AppGroup] { appGroups.filter { $0.category == .app } }
  var backgroundSection: [AppGroup] { appGroups.filter { $0.category == .background } }
  var systemSection: [AppGroup] { appGroups.filter { $0.category == .system } }

  // MARK: - Private State

  private let monitor: ProcessMonitor
  private var refreshTask: Task<Void, Never>?
  private var iconCache: [String: NSImage] = [:]
  private var iconLoadingTasks: Set<String> = []

  // Per-section damping state
  private var dampingState:
    [ProcessCategory: (
      lastValues: [String: (cpu: Double, memory: UInt64, diskRate: Double, diskPercent: Double)],
      lastOrder: [String]
    )] = [:]

  // MARK: - Settings (read from UserDefaults)

  var refreshInterval: TimeInterval {
    let stored = UserDefaults.standard.double(forKey: "refreshInterval")
    return stored > 0 ? stored : 2.0
  }

  var useBinaryUnits: Bool {
    UserDefaults.standard.string(forKey: "numberFormat") == "binary"
  }

  var showDiskReadColumn: Bool {
    UserDefaults.standard.bool(forKey: "showDiskReadColumn")
  }

  var showDiskWriteColumn: Bool {
    UserDefaults.standard.bool(forKey: "showDiskWriteColumn")
  }

  // MARK: - Init

  init(monitor: ProcessMonitor = ProcessMonitor()) {
    self.monitor = monitor

    // Read default sort order from settings
    if let stored = UserDefaults.standard.string(forKey: "defaultSortOrder"),
      let order = SortOrder(rawValue: stored)
    {
      self.sortOrder = order
    }

    // Read default per-core preference
    self.showPerCore = UserDefaults.standard.bool(forKey: "defaultPerCore")

    self.sectionAppsCollapsed = UserDefaults.standard.bool(forKey: "sectionAppsCollapsed")
    self.sectionBackgroundCollapsed = UserDefaults.standard.bool(
      forKey: "sectionBackgroundCollapsed")
    if UserDefaults.standard.object(forKey: "sectionSystemCollapsed") == nil {
      self.sectionSystemCollapsed = true
    } else {
      self.sectionSystemCollapsed = UserDefaults.standard.bool(forKey: "sectionSystemCollapsed")
    }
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

    let dockPIDs = Set(
      NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular }
        .map(\.processIdentifier)
    )

    var groups = await monitor.groupedByApp(
      entries, dockAppPIDs: dockPIDs, currentUserName: NSUserName())
    let systemDiskRate = await monitor.currentSystemDiskRate()
    await monitor.updateProcessCount(entries.count)
    let metrics = await monitor.systemMetrics()

    // Enrich groups and processes with Disk %
    for i in groups.indices {
      for j in groups[i].processes.indices {
        let readRate = groups[i].processes[j].diskReadRate ?? 0
        let writeRate = groups[i].processes[j].diskWriteRate ?? 0
        let total = readRate + writeRate
        if groups[i].processes[j].diskReadRate != nil {
          groups[i].processes[j].diskPercent =
            systemDiskRate > 0 ? (total / systemDiskRate) * 100 : 0
        }
      }
      let measuredPercents = groups[i].processes.compactMap(\.diskPercent)
      groups[i].totalDiskPercent =
        measuredPercents.isEmpty ? nil : measuredPercents.reduce(0.0, +)
    }

    self.appGroups = applyFiltersAndSort(groups)
    self.systemMetrics = metrics
  }

  // MARK: - Filtering & Sorting

  private func applyFiltersAndSort(_ groups: [AppGroup]) -> [AppGroup] {
    var filtered = groups

    if !searchText.isEmpty {
      let query = searchText.lowercased()
      filtered = filtered.filter { group in
        group.displayName.lowercased().contains(query)
          || group.processes.contains { $0.name.lowercased().contains(query) }
      }
    }

    var result: [AppGroup] = []
    for category in ProcessCategory.allCases {
      let sectionGroups = filtered.filter { $0.category == category }
      let sorted = sortGroups(sectionGroups)
      let damped = applyDampedSort(sorted, category: category)
      result.append(contentsOf: damped)
    }

    return result
  }

  private func sortGroups(_ groups: [AppGroup]) -> [AppGroup] {
    let asc = sortAscending
    switch sortOrder {
    case .cpu:
      return groups.sorted {
        asc ? ($0.totalCPU ?? 0) < ($1.totalCPU ?? 0) : ($0.totalCPU ?? 0) > ($1.totalCPU ?? 0)
      }
    case .memory:
      return groups.sorted {
        asc
          ? ($0.totalMemoryBytes ?? 0) < ($1.totalMemoryBytes ?? 0)
          : ($0.totalMemoryBytes ?? 0) > ($1.totalMemoryBytes ?? 0)
      }
    case .name:
      let order: ComparisonResult = asc ? .orderedAscending : .orderedDescending
      return groups.sorted {
        $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == order
      }
    case .processes:
      return groups.sorted {
        asc ? $0.processCount < $1.processCount : $0.processCount > $1.processCount
      }
    case .diskPercent:
      return groups.sorted {
        asc
          ? ($0.totalDiskPercent ?? 0) < ($1.totalDiskPercent ?? 0)
          : ($0.totalDiskPercent ?? 0) > ($1.totalDiskPercent ?? 0)
      }
    case .diskRead:
      return groups.sorted {
        asc
          ? ($0.totalDiskReadRate ?? 0) < ($1.totalDiskReadRate ?? 0)
          : ($0.totalDiskReadRate ?? 0) > ($1.totalDiskReadRate ?? 0)
      }
    case .diskWrite:
      return groups.sorted {
        asc
          ? ($0.totalDiskWriteRate ?? 0) < ($1.totalDiskWriteRate ?? 0)
          : ($0.totalDiskWriteRate ?? 0) > ($1.totalDiskWriteRate ?? 0)
      }
    }
  }

  // MARK: - Immediate Sort

  func applySortToCurrentData() {
    dampingState = [:]
    self.appGroups = applyFiltersAndSort(appGroups)
  }

  private func applyDampedSort(_ ideallySorted: [AppGroup], category: ProcessCategory) -> [AppGroup]
  {
    let state = dampingState[category]

    guard let lastOrder = state?.lastOrder, !lastOrder.isEmpty else {
      dampingState[category] = (
        lastValues: Dictionary(
          uniqueKeysWithValues: ideallySorted.map {
            (
              $0.id,
              (
                cpu: $0.totalCPU ?? 0, memory: $0.totalMemoryBytes ?? 0,
                diskRate: ($0.totalDiskReadRate ?? 0) + ($0.totalDiskWriteRate ?? 0),
                diskPercent: $0.totalDiskPercent ?? 0
              )
            )
          }),
        lastOrder: ideallySorted.map(\.id)
      )
      return ideallySorted
    }

    let lastValues = state?.lastValues ?? [:]
    let cpuThreshold = 2.0
    let memoryThreshold: UInt64 = 50 * 1_048_576
    let diskRateThreshold = 100.0 * 1024  // 100 KB/s
    let diskPercentThreshold = 2.0

    var shouldResort = false
    for group in ideallySorted {
      if let last = lastValues[group.id] {
        let cpuDelta = abs((group.totalCPU ?? 0) - last.cpu)
        let currentMem = group.totalMemoryBytes ?? 0
        let memDelta =
          currentMem > last.memory
          ? currentMem - last.memory
          : last.memory - currentMem
        let currentDiskRate = (group.totalDiskReadRate ?? 0) + (group.totalDiskWriteRate ?? 0)
        let diskRateDelta = abs(currentDiskRate - last.diskRate)
        let diskPercentDelta = abs((group.totalDiskPercent ?? 0) - last.diskPercent)
        if cpuDelta > cpuThreshold || memDelta > memoryThreshold
          || diskRateDelta > diskRateThreshold || diskPercentDelta > diskPercentThreshold
        {
          shouldResort = true
          break
        }
      } else {
        shouldResort = true
        break
      }
    }

    let currentIDs = Set(ideallySorted.map(\.id))
    if lastOrder.contains(where: { !currentIDs.contains($0) }) {
      shouldResort = true
    }

    let result: [AppGroup]
    if shouldResort {
      result = ideallySorted
    } else {
      var groupMap = Dictionary(uniqueKeysWithValues: ideallySorted.map { ($0.id, $0) })
      var ordered: [AppGroup] = []
      for id in lastOrder {
        if let group = groupMap.removeValue(forKey: id) {
          ordered.append(group)
        }
      }
      ordered.append(contentsOf: groupMap.values)
      result = ordered
    }

    dampingState[category] = (
      lastValues: Dictionary(
        uniqueKeysWithValues: result.map {
          (
            $0.id,
            (
              cpu: $0.totalCPU ?? 0, memory: $0.totalMemoryBytes ?? 0,
              diskRate: ($0.totalDiskReadRate ?? 0) + ($0.totalDiskWriteRate ?? 0),
              diskPercent: $0.totalDiskPercent ?? 0
            )
          )
        }),
      lastOrder: result.map(\.id)
    )

    return result
  }

  // MARK: - Icon Resolution

  func icon(for group: AppGroup) -> NSImage {
    if let cached = iconCache[group.id] { return cached }

    // Return placeholder immediately
    let symbolName = group.bundlePath == nil ? "gearshape" : "app.dashed"
    let description = group.bundlePath == nil ? "System Process" : "Application"
    let placeholder =
      NSImage(
        systemSymbolName: symbolName, accessibilityDescription: description)
      ?? NSImage()

    // Skip if already loading
    guard !iconLoadingTasks.contains(group.id) else { return placeholder }

    guard let bundlePath = group.bundlePath else {
      iconCache[group.id] = placeholder
      return placeholder
    }

    // Load icon asynchronously
    iconLoadingTasks.insert(group.id)
    let groupID = group.id
    Task {
      let icon = await Task.detached(priority: .utility) {
        NSWorkspace.shared.icon(forFile: bundlePath)
      }.value
      self.iconCache[groupID] = icon
      self.iconLoadingTasks.remove(groupID)
    }

    return placeholder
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
      let app = NSRunningApplication(processIdentifier: pid)
    {
      app.terminate()
    } else {
      kill(pid, SIGTERM)
    }
  }

  private func forceQuitProcess(pid: pid_t, bundlePath: String?) {
    if bundlePath != nil,
      let app = NSRunningApplication(processIdentifier: pid)
    {
      app.forceTerminate()
    } else {
      kill(pid, SIGKILL)
    }
  }
}
