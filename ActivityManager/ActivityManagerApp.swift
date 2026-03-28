import SwiftUI

@main
struct ActivityManagerApp: App {
    @State private var viewModel = ProcessListViewModel()

    var body: some Scene {
        Window("Activity Manager", id: "main") {
            ContentView(viewModel: viewModel)
                .onDisappear {
                    NSApplication.shared.terminate(nil)
                }
        }
        .defaultSize(width: 900, height: 650)

        Settings {
            SettingsView()
        }
    }
}
