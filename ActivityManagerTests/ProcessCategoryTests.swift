import Testing
import AppKit
@testable import ActivityManager

@Suite("ProcessCategory Classification")
struct ProcessCategoryTests {
    @Test func currentUserWithoutDockClassifiesAsBackground() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(
            entries,
            dockAppPIDs: [],
            currentUserName: NSUserName()
        )
        let bgGroups = groups.filter { $0.category == .background }
        #expect(!bgGroups.isEmpty, "Current user processes without Dock presence should be background")
    }

    @Test func rootProcessClassifiesAsSystem() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(
            entries,
            dockAppPIDs: [],
            currentUserName: NSUserName()
        )
        let systemGroups = groups.filter { $0.category == .system }
        #expect(!systemGroups.isEmpty, "Root-owned processes should be classified as system")
    }

    @Test func allCategoriesPresent() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let dockPIDs = Set(
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .map(\.processIdentifier)
        )
        let groups = await monitor.groupedByApp(
            entries,
            dockAppPIDs: dockPIDs,
            currentUserName: NSUserName()
        )
        let categories = Set(groups.map(\.category))
        #expect(categories.contains(.system), "Should have system processes")
        #expect(categories.count >= 2, "Should have at least 2 different categories")
    }

    @Test func emptyDockPIDsMeansNoApps() async {
        let monitor = ProcessMonitor()
        let entries = await monitor.snapshot()
        let groups = await monitor.groupedByApp(
            entries,
            dockAppPIDs: [],
            currentUserName: NSUserName()
        )
        let appGroups = groups.filter { $0.category == .app }
        #expect(appGroups.isEmpty, "With no Dock PIDs, nothing should classify as .app")
    }

    @Test func processCategoryDisplayNames() {
        #expect(ProcessCategory.app.displayName == "Apps")
        #expect(ProcessCategory.background.displayName == "Background")
        #expect(ProcessCategory.system.displayName == "System")
    }

    @Test func processCategoryAllCases() {
        #expect(ProcessCategory.allCases.count == 3)
    }
}
