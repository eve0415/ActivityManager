import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: ProcessListViewModel

    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                SystemOverviewBar(metrics: viewModel.systemMetrics)
                Divider()
                processList
            }
            .navigationSplitViewColumnWidth(min: 500, ideal: 600)
        } detail: {
            if viewModel.isInspectorVisible {
                ProcessInspectorView(viewModel: viewModel)
            } else {
                ContentUnavailableView(
                    "Inspector Hidden",
                    systemImage: "sidebar.right",
                    description: Text("Click the inspector button in the toolbar to show details.")
                )
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Filter applications\u{2026}")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Sort", selection: $viewModel.sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 250)

                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh")

                Toggle(isOn: $viewModel.isInspectorVisible) {
                    Image(systemName: "sidebar.right")
                }
                .help("Toggle Inspector")
            }
        }
        .task { viewModel.start() }
        .frame(minWidth: 700, minHeight: 500)
    }

    @ViewBuilder
    private var processList: some View {
        if viewModel.appGroups.isEmpty && !viewModel.searchText.isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if viewModel.appGroups.isEmpty {
            ContentUnavailableView(
                "No Processes",
                systemImage: "cpu",
                description: Text("Unable to enumerate processes.")
            )
        } else {
            HStack(spacing: 8) {
                Text("Application")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("CPU")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 70, alignment: .trailing)
                Text("Memory")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
                if showThreads {
                    Text("Threads")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.appGroups) { group in
                        AppGroupRow(
                            group: group,
                            icon: viewModel.icon(for: group),
                            useBinaryUnits: viewModel.useBinaryUnits,
                            showThreads: showThreads,
                            onQuit: { viewModel.quit(group: group) },
                            onForceQuit: { viewModel.forceQuit(group: group) },
                            onQuitProcess: { viewModel.quit(process: $0) },
                            onForceQuitProcess: { viewModel.forceQuit(process: $0) }
                        )
                        .padding(.horizontal, 16)
                        .onTapGesture {
                            viewModel.selectedGroupID = group.id
                            viewModel.selectedProcessID = nil
                        }

                        Divider()
                            .padding(.leading, 44)
                    }
                }
            }
        }
    }
}
