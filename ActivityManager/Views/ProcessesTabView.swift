import SwiftUI

struct ProcessesTabView: View {
    @Bindable var viewModel: ProcessListViewModel

    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false

    @State private var hoveredGroupID: String?

    var body: some View {
        VStack(spacing: 0) {
            summaryStrip
            Divider()
            columnHeaders
            Divider()
            processList
        }
        .sheet(item: sheetBinding) { item in
            GetInfoSheet(groupID: item.id, viewModel: viewModel)
        }
    }

    // MARK: - Summary Strip

    @ViewBuilder
    private var summaryStrip: some View {
        HStack {
            if let metrics = viewModel.systemMetrics {
                Text("CPU: \(String(format: "%.0f", metrics.totalCPUPercent))%")
                    .monospacedDigit()
                Text("Memory: \(formatBytes(metrics.usedMemoryBytes, binary: viewModel.useBinaryUnits)) / \(formatBytes(metrics.totalMemoryBytes, binary: viewModel.useBinaryUnits))")
                    .monospacedDigit()
                Text("\(metrics.processCount) Processes")
                    .monospacedDigit()
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Loading\u{2026}")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    // MARK: - Column Headers

    private var columnHeaders: some View {
        HStack(spacing: 8) {
            SortableColumnHeader(
                title: "Application",
                sortOrder: .name,
                currentSort: $viewModel.sortOrder,
                ascending: $viewModel.sortAscending,
                alignment: .leading
            )
            Spacer()

            SortableColumnHeader(
                title: "CPU",
                sortOrder: .cpu,
                currentSort: $viewModel.sortOrder,
                ascending: $viewModel.sortAscending,
                width: 70
            )

            SortableColumnHeader(
                title: "Memory",
                sortOrder: .memory,
                currentSort: $viewModel.sortOrder,
                ascending: $viewModel.sortAscending,
                width: 80
            )

            if showThreads {
                Text("Threads")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }

            if showPID {
                Text("PID")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }

            if showProcessCount {
                SortableColumnHeader(
                    title: "Processes",
                    sortOrder: .processes,
                    currentSort: $viewModel.sortOrder,
                    ascending: $viewModel.sortAscending,
                    width: 40
                )
            }

            if showArchitecture {
                Text("Arch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 70, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: - Process List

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
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.appGroups) { group in
                        AppGroupRow(
                            group: group,
                            icon: viewModel.icon(for: group),
                            useBinaryUnits: viewModel.useBinaryUnits,
                            showThreads: showThreads,
                            showPID: showPID,
                            showProcessCount: showProcessCount,
                            showArchitecture: showArchitecture,
                            isExpanded: viewModel.expandedGroupIDs.contains(group.id),
                            onToggleExpand: {
                                if viewModel.expandedGroupIDs.contains(group.id) {
                                    viewModel.expandedGroupIDs.remove(group.id)
                                } else {
                                    viewModel.expandedGroupIDs.insert(group.id)
                                }
                            },
                            onQuit: { viewModel.quit(group: group) },
                            onForceQuit: { viewModel.forceQuit(group: group) },
                            onQuitProcess: { viewModel.quit(process: $0) },
                            onForceQuitProcess: { viewModel.forceQuit(process: $0) },
                            onGetInfo: { viewModel.getInfoGroupID = group.id }
                        )
                        .padding(.horizontal, 16)
                        .background(backgroundFor(group))
                        .onHover { hovering in
                            hoveredGroupID = hovering ? group.id : nil
                        }
                        .onTapGesture {
                            viewModel.selectedGroupID = group.id
                        }

                        Divider()
                            .padding(.leading, 44)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func backgroundFor(_ group: AppGroup) -> Color {
        if viewModel.selectedGroupID == group.id {
            return Color.accentColor.opacity(0.1)
        }
        if hoveredGroupID == group.id {
            return Color.primary.opacity(0.04)
        }
        return Color.clear
    }

    private var sheetBinding: Binding<SheetItem?> {
        Binding<SheetItem?>(
            get: { viewModel.getInfoGroupID.map { SheetItem(id: $0) } },
            set: { viewModel.getInfoGroupID = $0?.id }
        )
    }
}

private struct SheetItem: Identifiable {
    let id: String
}
