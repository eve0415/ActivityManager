import SwiftUI

@main
struct ActivityManagerApp: App {
    @State private var viewModel = ProcessListViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        .defaultSize(width: 900, height: 650)

        Settings {
            SettingsView()
        }
    }
}
