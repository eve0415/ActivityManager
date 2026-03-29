import SwiftUI

struct ProcessesTabView: View {
    @Bindable var viewModel: ProcessListViewModel

    @AppStorage("showThreadsColumn") private var showThreads: Bool = true
    @AppStorage("showPIDColumn") private var showPID: Bool = false
    @AppStorage("showProcessCountColumn") private var showProcessCount: Bool = false
    @AppStorage("showArchitectureColumn") private var showArchitecture: Bool = false
    @AppStorage("showDiskReadColumn") private var showDiskRead: Bool = false
    @AppStorage("showDiskWriteColumn") private var showDiskWrite: Bool = false

    @State private var hoveredGroupID: String?
    @FocusState private var isListFocused: Bool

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
                alignment: .leading,
                onSortChanged: { viewModel.applySortToCurrentData() }
            )
            Spacer()

            SortableColumnHeader(
                title: "CPU",
                sortOrder: .cpu,
                currentSort: $viewModel.sortOrder,
                ascending: $viewModel.sortAscending,
                width: 70,
                onSortChanged: { viewModel.applySortToCurrentData() }
            )

            SortableColumnHeader(
                title: "Memory",
                sortOrder: .memory,
                currentSort: $viewModel.sortOrder,
                ascending: $viewModel.sortAscending,
                width: 80,
                onSortChanged: { viewModel.applySortToCurrentData() }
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
                    width: 40,
                    onSortChanged: { viewModel.applySortToCurrentData() }
                )
            }

            if showArchitecture {
                Text("Arch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 70, alignment: .trailing)
            }

            if showDiskRead {
                SortableColumnHeader(
                    title: "Disk Read",
                    sortOrder: .diskRead,
                    currentSort: $viewModel.sortOrder,
                    ascending: $viewModel.sortAscending,
                    width: 80,
                    onSortChanged: { viewModel.applySortToCurrentData() }
                )
            }

            if showDiskWrite {
                SortableColumnHeader(
                    title: "Disk Write",
                    sortOrder: .diskWrite,
                    currentSort: $viewModel.sortOrder,
                    ascending: $viewModel.sortAscending,
                    width: 80,
                    onSortChanged: { viewModel.applySortToCurrentData() }
                )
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
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        processSection(
                            category: .app,
                            groups: viewModel.appSection,
                            isCollapsed: viewModel.sectionAppsCollapsed,
                            onToggle: { withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.sectionAppsCollapsed.toggle()
                            }}
                        )

                        processSection(
                            category: .background,
                            groups: viewModel.backgroundSection,
                            isCollapsed: viewModel.sectionBackgroundCollapsed,
                            onToggle: { withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.sectionBackgroundCollapsed.toggle()
                            }}
                        )

                        processSection(
                            category: .system,
                            groups: viewModel.systemSection,
                            isCollapsed: viewModel.sectionSystemCollapsed,
                            onToggle: { withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.sectionSystemCollapsed.toggle()
                            }}
                        )
                    }
                }
                .focusable()
                .focused($isListFocused)
                .onKeyPress(.upArrow) {
                    moveFocus(by: -1, proxy: proxy)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    moveFocus(by: 1, proxy: proxy)
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    toggleExpansion(collapse: true)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    toggleExpansion(collapse: false)
                    return .handled
                }
                .onKeyPress(.return) {
                    if let id = viewModel.selectedGroupID {
                        viewModel.getInfoGroupID = id
                    }
                    return .handled
                }
            }
        }
    }

    @ViewBuilder
    private func processSection(
        category: ProcessCategory,
        groups: [AppGroup],
        isCollapsed: Bool,
        onToggle: @escaping () -> Void
    ) -> some View {
        // Hide empty sections during search
        if !groups.isEmpty || viewModel.searchText.isEmpty {
            ProcessSectionHeader(
                category: category,
                groups: groups,
                isCollapsed: isCollapsed,
                useBinaryUnits: viewModel.useBinaryUnits,
                showDiskRead: showDiskRead,
                showDiskWrite: showDiskWrite,
                onToggle: onToggle
            )
            Divider()

            if !isCollapsed {
                ForEach(groups) { group in
                    AppGroupRow(
                        group: group,
                        icon: viewModel.icon(for: group),
                        useBinaryUnits: viewModel.useBinaryUnits,
                        showThreads: showThreads,
                        showPID: showPID,
                        showProcessCount: showProcessCount,
                        showArchitecture: showArchitecture,
                        showDiskRead: showDiskRead,
                        showDiskWrite: showDiskWrite,
                        isExpanded: viewModel.expandedGroupIDs.contains(group.id),
                        onToggleExpand: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                if viewModel.expandedGroupIDs.contains(group.id) {
                                    viewModel.expandedGroupIDs.remove(group.id)
                                } else {
                                    viewModel.expandedGroupIDs.insert(group.id)
                                }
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
                    .id(group.id)
                    .onHover { hovering in
                        hoveredGroupID = hovering ? group.id : nil
                    }
                    .onTapGesture(count: 1) {
                        viewModel.selectedGroupID = group.id
                        viewModel.focusedGroupIndex = flatIndex(for: group)
                        isListFocused = true
                    }

                    Divider()
                        .padding(.leading, 44)
                }
            }
        }
    }

    // MARK: - Helpers

    private func flatIndex(for group: AppGroup) -> Int {
        visibleGroups.firstIndex(where: { $0.id == group.id }) ?? 0
    }

    private var visibleGroups: [AppGroup] {
        var groups: [AppGroup] = []
        if !viewModel.sectionAppsCollapsed {
            groups.append(contentsOf: viewModel.appSection)
        }
        if !viewModel.sectionBackgroundCollapsed {
            groups.append(contentsOf: viewModel.backgroundSection)
        }
        if !viewModel.sectionSystemCollapsed {
            groups.append(contentsOf: viewModel.systemSection)
        }
        return groups
    }

    private func backgroundFor(_ group: AppGroup) -> Color {
        if viewModel.selectedGroupID == group.id {
            return Color.accentColor.opacity(0.1)
        }
        if hoveredGroupID == group.id {
            return Color.primary.opacity(0.04)
        }
        return Color.clear
    }

    private func moveFocus(by delta: Int, proxy: ScrollViewProxy) {
        let groups = visibleGroups
        guard !groups.isEmpty else { return }

        let currentIndex = viewModel.focusedGroupIndex ?? -1
        let newIndex = max(0, min(groups.count - 1, currentIndex + delta))
        viewModel.focusedGroupIndex = newIndex
        viewModel.selectedGroupID = groups[newIndex].id
        withAnimation {
            proxy.scrollTo(groups[newIndex].id, anchor: .center)
        }
    }

    private func toggleExpansion(collapse: Bool) {
        guard let id = viewModel.selectedGroupID else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            if collapse {
                viewModel.expandedGroupIDs.remove(id)
            } else {
                viewModel.expandedGroupIDs.insert(id)
            }
        }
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
