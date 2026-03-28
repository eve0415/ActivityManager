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
        .commands {
            CommandMenu("View") {
                Toggle("Show System Processes", isOn: $viewModel.showSystemProcesses)
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
        }
    }
}
