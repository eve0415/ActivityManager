import Testing
@testable import ActivityManager

@Suite("Sectioned Sort & Damping")
struct SectionedSortTests {
    @Test @MainActor func perSectionSortingIsIndependent() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .cpu
        vm.sortAscending = false
        await vm.refresh()

        let appCPUs = vm.appSection.map { $0.totalCPU ?? 0 }
        for i in 0..<(appCPUs.count - 1) {
            #expect(appCPUs[i] >= appCPUs[i + 1], "App section should be sorted by CPU descending")
        }

        let sysCPUs = vm.systemSection.map { $0.totalCPU ?? 0 }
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

    @Test @MainActor func diskReadSortWorksPerSection() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .diskRead
        vm.sortAscending = false
        await vm.refresh()

        let bgDiskRead = vm.backgroundSection.map { $0.totalDiskBytesRead ?? 0 }
        for i in 0..<(bgDiskRead.count - 1) {
            #expect(bgDiskRead[i] >= bgDiskRead[i + 1], "Background section should be sorted by disk read descending")
        }
    }

    @Test @MainActor func diskWriteSortWorksPerSection() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .diskWrite
        vm.sortAscending = false
        await vm.refresh()

        let bgDiskWrite = vm.backgroundSection.map { $0.totalDiskBytesWritten ?? 0 }
        for i in 0..<(bgDiskWrite.count - 1) {
            #expect(bgDiskWrite[i] >= bgDiskWrite[i + 1], "Background section should be sorted by disk write descending")
        }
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
