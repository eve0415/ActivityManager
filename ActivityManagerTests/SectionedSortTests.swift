import Testing

@testable import ActivityManager

@Suite("Sectioned Sort & Damping")
struct SectionedSortTests {
  @Test @MainActor func perSectionSortingIsIndependent() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .cpu
    viewModel.sortAscending = false
    await viewModel.refresh()

    let appCPUs = viewModel.appSection.map { $0.totalCPU ?? 0 }
    for i in 0..<(appCPUs.count - 1) {
      #expect(appCPUs[i] >= appCPUs[i + 1], "App section should be sorted by CPU descending")
    }

    let sysCPUs = viewModel.systemSection.map { $0.totalCPU ?? 0 }
    for i in 0..<(sysCPUs.count - 1) {
      #expect(sysCPUs[i] >= sysCPUs[i + 1], "System section should be sorted by CPU descending")
    }
  }

  @Test @MainActor func nameSortWorksPerSection() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .name
    viewModel.sortAscending = true
    await viewModel.refresh()

    let bgNames = viewModel.backgroundSection.map(\.displayName)
    let sortedBgNames = bgNames.sorted {
      $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
    }
    #expect(bgNames == sortedBgNames, "Background section should be sorted by name ascending")
  }

  @Test @MainActor func allGroupsAccountedForInSections() async {
    let viewModel = ProcessListViewModel()
    await viewModel.refresh()

    let totalInSections =
      viewModel.appSection.count + viewModel.backgroundSection.count + viewModel.systemSection.count
    #expect(
      totalInSections == viewModel.appGroups.count,
      "Sum of section counts should equal total groups")
  }

  @Test @MainActor func diskReadSortWorksPerSection() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .diskRead
    viewModel.sortAscending = false
    await viewModel.refresh()

    let bgDiskRead = viewModel.backgroundSection.map { $0.totalDiskReadRate ?? 0 }
    for i in 0..<(bgDiskRead.count - 1) {
      #expect(
        bgDiskRead[i] >= bgDiskRead[i + 1],
        "Background section should be sorted by disk read rate descending")
    }
  }

  @Test @MainActor func diskWriteSortWorksPerSection() async {
    let viewModel = ProcessListViewModel()
    viewModel.sortOrder = .diskWrite
    viewModel.sortAscending = false
    await viewModel.refresh()

    let bgDiskWrite = viewModel.backgroundSection.map { $0.totalDiskWriteRate ?? 0 }
    for i in 0..<(bgDiskWrite.count - 1) {
      #expect(
        bgDiskWrite[i] >= bgDiskWrite[i + 1],
        "Background section should be sorted by disk write rate descending")
    }
  }

  @Test @MainActor func immediateSortResetsDamping() async {
    let viewModel = ProcessListViewModel()
    await viewModel.refresh()

    viewModel.sortOrder = .name
    viewModel.sortAscending = true
    viewModel.applySortToCurrentData()

    let appNames = viewModel.appSection.map(\.displayName)
    let sortedNames = appNames.sorted {
      $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
    }
    if !appNames.isEmpty {
      #expect(appNames == sortedNames)
    }
  }
}
