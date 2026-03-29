import Testing
@testable import ActivityManager

@Suite("ProcessListViewModel")
struct ProcessListViewModelTests {
    @Test @MainActor func filtersBySearchText() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        let totalBefore = vm.appGroups.count

        vm.searchText = "zzznonexistentzzzz"
        await vm.refresh()

        #expect(vm.appGroups.isEmpty, "Searching for nonexistent string should return no groups")

        vm.searchText = ""
        await vm.refresh()
        #expect(vm.appGroups.count == totalBefore, "Clearing search should restore all groups")
    }

    @Test @MainActor func sortOrderChangesGroupOrder() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .name
        vm.sortAscending = true
        await vm.refresh()

        // Per-section sorting: verify each section is sorted independently
        let bgNames = vm.backgroundSection.map(\.displayName)
        let sortedBgNames = bgNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        #expect(bgNames == sortedBgNames, "Background section should be sorted by name ascending")
    }

    @Test @MainActor func refreshPopulatesSystemMetrics() async {
        let vm = ProcessListViewModel()
        await vm.refresh()

        #expect(vm.systemMetrics != nil, "System metrics should be populated after refresh")
        #expect(vm.systemMetrics!.totalMemoryBytes > 0)
    }

    @Test @MainActor func iconCacheReturnsSameInstance() {
        let vm = ProcessListViewModel()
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

        let icon1 = vm.icon(for: group)
        let icon2 = vm.icon(for: group)
        #expect(icon1 === icon2, "Should return same cached NSImage instance")
    }

    @Test @MainActor func sortDirectionReverses() async {
        let vm = ProcessListViewModel()
        vm.sortOrder = .name
        vm.sortAscending = false
        await vm.refresh()
        let descBg = vm.backgroundSection.map(\.displayName)

        vm.sortAscending = true
        await vm.refresh()
        let ascBg = vm.backgroundSection.map(\.displayName)

        if descBg.count > 1 {
            let expectedAsc = descBg.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            #expect(ascBg == expectedAsc, "Ascending sort should produce alphabetical order within section")
        }
    }

    @Test @MainActor func sectionCollapsePersists() async {
        let vm = ProcessListViewModel()
        vm.sectionSystemCollapsed = false
        #expect(UserDefaults.standard.bool(forKey: "sectionSystemCollapsed") == false)
        vm.sectionSystemCollapsed = true
        #expect(UserDefaults.standard.bool(forKey: "sectionSystemCollapsed") == true)
    }

    @Test @MainActor func categorizedSectionsFilterCorrectly() async {
        let vm = ProcessListViewModel()
        await vm.refresh()
        let apps = vm.appSection
        let bg = vm.backgroundSection
        let sys = vm.systemSection
        let totalSectioned = apps.count + bg.count + sys.count
        #expect(totalSectioned == vm.appGroups.count, "All groups should be in exactly one section")
        for group in apps { #expect(group.category == .app) }
        for group in bg { #expect(group.category == .background) }
        for group in sys { #expect(group.category == .system) }
    }
}
