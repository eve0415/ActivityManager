import Testing
@testable import ActivityManager

@Suite("Sectioned Sort & Damping")
struct SectionedSortTests {
    @Test @MainActor func perSectionSortingIsIndependent() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .cpu
        vm.sortAscending = false
        await vm.refresh()

        let appCPUs = vm.appSection.map(\.totalCPU)
        for i in 0..<(appCPUs.count - 1) {
            #expect(appCPUs[i] >= appCPUs[i + 1], "App section should be sorted by CPU descending")
        }

        let sysCPUs = vm.systemSection.map(\.totalCPU)
        for i in 0..<(sysCPUs.count - 1) {
            #expect(sysCPUs[i] >= sysCPUs[i + 1], "System section should be sorted by CPU descending")
        }
    }

    @Test @MainActor func nameSortWorksPerSection() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .name
        vm.sortAscending = true
        await vm.refresh()

        let bgNames = vm.backgroundSection.map(\.displayName)
        let sortedBgNames = bgNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        #expect(bgNames == sortedBgNames, "Background section should be sorted by name ascending")
    }

    @Test @MainActor func allGroupsAccountedForInSections() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        let totalInSections = vm.appSection.count + vm.backgroundSection.count + vm.systemSection.count
        #expect(totalInSections == vm.appGroups.count, "Sum of section counts should equal total groups")
    }

    @Test @MainActor func immediateSortResetsDamping() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        vm.sortOrder = .name
        vm.sortAscending = true
        vm.applySortToCurrentData()

        let appNames = vm.appSection.map(\.displayName)
        let sortedNames = appNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        if !appNames.isEmpty {
            #expect(appNames == sortedNames)
        }
    }
}
