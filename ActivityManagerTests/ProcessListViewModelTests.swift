import Testing

@testable import ActivityManager

@Suite("ProcessListViewModel")
struct ProcessListViewModelTests {
  @Test @MainActor func filtersBySearchText() async {
    let viewModel = ProcessListViewModel()
    await viewModel.refresh()

    let totalBefore = viewModel.appGroups.count

    viewModel.searchText = "zzznonexistentzzzz"
    await viewModel.refresh()

    #expect(viewModel.appGroups.isEmpty, "Searching for nonexistent string should return no groups")

    viewModel.searchText = ""
    await viewModel.refresh()
    #expect(viewModel.appGroups.count == totalBefore, "Clearing search should restore all groups")
  }

  @Test @MainActor func sortOrderChangesGroupOrder() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .name
    viewModel.sortAscending = true
    await viewModel.refresh()

    // Per-section sorting: verify each section is sorted independently
    let bgNames = viewModel.backgroundSection.map(\.displayName)
    let sortedBgNames = bgNames.sorted {
      $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
    }
    #expect(bgNames == sortedBgNames, "Background section should be sorted by name ascending")
  }

  @Test @MainActor func refreshPopulatesSystemMetrics() async throws {
    let viewModel = ProcessListViewModel()
    await viewModel.refresh()

    let metrics = try #require(
      viewModel.systemMetrics, "System metrics should be populated after refresh")
    #expect(metrics.totalMemoryBytes > 0)
  }

  @Test @MainActor func iconCacheReturnsSameInstance() {
    let viewModel = ProcessListViewModel()
    let group = AppGroup(
      id: "com.test",
      displayName: "Test",
      bundlePath: nil,
      category: .system,
      processes: [],
      totalCPU: 0,
      totalMemoryBytes: 0,
      totalThreads: 0,
      totalDiskBytesRead: nil,
      totalDiskBytesWritten: nil
    )

    let icon1 = viewModel.icon(for: group)
    let icon2 = viewModel.icon(for: group)
    #expect(icon1 === icon2, "Should return same cached NSImage instance")
  }

  @Test @MainActor func sortDirectionReverses() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .name
    viewModel.sortAscending = false
    await viewModel.refresh()
    let descBg = viewModel.backgroundSection.map(\.displayName)

    viewModel.sortAscending = true
    await viewModel.refresh()
    let ascBg = viewModel.backgroundSection.map(\.displayName)

    if descBg.count > 1 {
      let expectedAsc = descBg.sorted {
        $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
      }
      #expect(
        ascBg == expectedAsc, "Ascending sort should produce alphabetical order within section")
    }
  }

  @Test @MainActor func sectionCollapsePersists() async {
    let viewModel = ProcessListViewModel()
    viewModel.sectionSystemCollapsed = false
    #expect(UserDefaults.standard.bool(forKey: "sectionSystemCollapsed") == false)
    viewModel.sectionSystemCollapsed = true
    #expect(UserDefaults.standard.bool(forKey: "sectionSystemCollapsed") == true)
  }

  @Test @MainActor func categorizedSectionsFilterCorrectly() async {
    let viewModel = ProcessListViewModel()
    await viewModel.refresh()
    let apps = viewModel.appSection
    let background = viewModel.backgroundSection
    let system = viewModel.systemSection
    let totalSectioned = apps.count + background.count + system.count
    #expect(
      totalSectioned == viewModel.appGroups.count, "All groups should be in exactly one section")
    for group in apps { #expect(group.category == .app) }
    for group in background { #expect(group.category == .background) }
    for group in system { #expect(group.category == .system) }
  }
}
