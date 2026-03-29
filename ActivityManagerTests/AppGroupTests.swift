import Testing
@testable import ActivityManager

@Suite("AppGroup")
struct AppGroupTests {
    @Test func totalCPUAggregatesAllProcesses() {
        let group = makeGroup(cpuValues: [10.0, 20.0, 30.0])
        #expect(group.totalCPU == 60.0)
    }

    @Test func totalMemoryAggregatesAllProcesses() {
        let group = makeGroup(memoryValues: [100_000, 200_000, 300_000])
        #expect(group.totalMemoryBytes == 600_000)
    }

    @Test func totalThreadsAggregatesAllProcesses() {
        let group = makeGroup(threadValues: [5, 10, 3])
        #expect(group.totalThreads == 18)
    }

    @Test func processCountReturnsCorrectValue() {
        let group = makeGroup(cpuValues: [1.0, 2.0])
        #expect(group.processCount == 2)
    }

    @Test func formattedCPUShowsDashWhenAllZero() {
        let group = makeGroup(cpuValues: [0.0, 0.0])
        #expect(group.formattedCPU == "\u{2014}")
    }

    @Test func categoryIsPreserved() {
        let group = makeGroup(cpuValues: [1.0], category: .system)
        #expect(group.category == .system)
    }

    @Test func defaultCategoryIsApp() {
        let group = makeGroup(cpuValues: [1.0])
        #expect(group.category == .app)
    }

    private func makeGroup(
        cpuValues: [Double] = [0],
        memoryValues: [UInt64]? = nil,
        threadValues: [Int32]? = nil,
        category: ProcessCategory = .app
    ) -> AppGroup {
        let processes = cpuValues.enumerated().map { index, cpu in
            ProcessEntry(
                id: .init(pid: pid_t(index + 1), startTime: 0),
                parentID: 0,
                name: "proc\(index)",
                path: "/usr/bin/proc\(index)",
                cpuUsage: cpu,
                memoryBytes: memoryValues?[index] ?? 0,
                threadCount: threadValues?[index] ?? 1,
                architecture: "arm64",
                userName: "root"
            )
        }
        let totalCPU = processes.reduce(0.0) { $0 + $1.cpuUsage }
        let totalMemory = processes.reduce(UInt64(0)) { $0 + $1.memoryBytes }
        let totalThreads = processes.reduce(Int32(0)) { $0 + $1.threadCount }
        return AppGroup(
            id: "com.test.app",
            displayName: "Test App",
            bundlePath: "/Applications/Test.app",
            category: category,
            processes: processes,
            totalCPU: totalCPU,
            totalMemoryBytes: totalMemory,
            totalThreads: totalThreads
        )
    }
}
