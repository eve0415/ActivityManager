import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: ProcessListViewModel
    @State private var isSearchPresented = true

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
            isPresented: $isSearchPresented,
            prompt: "Filter applications\u{2026}"
        )
        .onChange(of: viewModel.selectedTab) { _, newTab in
            isSearchPresented = newTab == .processes
        }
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
