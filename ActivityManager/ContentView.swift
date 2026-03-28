import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        ZStack {
            ProcessesTabView(viewModel: viewModel)
                .opacity(viewModel.selectedTab == .processes ? 1 : 0)
                .allowsHitTesting(viewModel.selectedTab == .processes)

            PerformanceTabView(viewModel: viewModel)
                .opacity(viewModel.selectedTab == .performance ? 1 : 0)
                .allowsHitTesting(viewModel.selectedTab == .performance)
        }
        .searchable(
            text: $viewModel.searchText,
            prompt: "Filter applications\u{2026}"
        )
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $viewModel.selectedTab) {
                    Text("Processes").tag(Tab.processes)
                    Text("Performance").tag(Tab.performance)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
        }
        .task { viewModel.start() }
        .frame(minWidth: 700, minHeight: 500)
    }
}
