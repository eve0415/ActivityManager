import SwiftUI
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gear") }
            ColumnsSettingsTab()
                .tabItem { Label("Columns", systemImage: "tablecells") }
        }
        .frame(width: 400, height: 300)
    }
}

struct GeneralSettingsTab: View {
    @AppStorage("refreshInterval") private var refreshInterval: Double = 2.0
    @AppStorage("defaultSortOrder") private var defaultSortOrder: String = "CPU"
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false
    @AppStorage("numberFormat") private var numberFormat: String = "decimal"
    @AppStorage("defaultPerCore") private var defaultPerCore: Bool = false

    var body: some View {
        Form {
            Picker("Refresh Interval", selection: $refreshInterval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("3 seconds").tag(3.0)
                Text("5 seconds").tag(5.0)
                Text("10 seconds").tag(10.0)
            }

            Picker("Default Sort", selection: $defaultSortOrder) {
                ForEach(SortOrder.allCases) { order in
                    Text(order.rawValue).tag(order.rawValue)
                }
            }

            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin },
                set: { newValue in
                    do {
                        if newValue {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                        launchAtLogin = newValue
                    } catch {
                        // Registration failed, don't update the toggle
                    }
                }
            ))

            Picker("Number Format", selection: $numberFormat) {
                Text("Decimal (GB, MB)").tag("decimal")
                Text("Binary (GiB, MiB)").tag("binary")
            }

            Section("Performance") {
                LabeledContent("History Duration", value: "5 minutes")
                Toggle("Show Per-Core CPU by Default", isOn: $defaultPerCore)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

struct ColumnsSettingsTab: View {
    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false
    @AppStorage("showDiskReadColumn") private var showDiskRead: Bool = false
    @AppStorage("showDiskWriteColumn") private var showDiskWrite: Bool = false

    var body: some View {
        Form {
            Section("Always Visible") {
                LabeledContent("CPU", value: "Always shown")
                LabeledContent("Memory", value: "Always shown")
            }

            Section("Optional Columns") {
                Toggle("Threads", isOn: $showThreads)
                Toggle("PID", isOn: $showPID)
                Toggle("Process Count", isOn: $showProcessCount)
                Toggle("Architecture", isOn: $showArchitecture)
                Toggle("Disk Read", isOn: $showDiskRead)
                Toggle("Disk Write", isOn: $showDiskWrite)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
