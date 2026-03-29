import SwiftUI

struct GetInfoSheet: View {
    let groupID: String
    @Bindable var viewModel: ProcessListViewModel

    private var group: AppGroup? {
        viewModel.appGroups.first { $0.id == groupID }
    }

    var body: some View {
        Group {
            if let group {
                sheetContent(for: group)
            } else {
                processGoneView
            }
        }
        .frame(minWidth: 400, idealWidth: 450)
        .onChange(of: group == nil) {
            if group == nil {
                viewModel.getInfoGroupID = nil
            }
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private func sheetContent(for group: AppGroup) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                // App icon
                Image(nsImage: viewModel.icon(for: group))
                    .resizable()
                    .frame(width: 64, height: 64)

                // App name
                Text(group.displayName)
                    .font(.title3.weight(.semibold))

                // Bundle ID
                Text(group.id)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                // Details form
                Form {
                    if let bundlePath = group.bundlePath {
                        LabeledContent("Bundle Path", value: bundlePath)
                    }
                    LabeledContent("Total CPU", value: group.formattedCPU.text)
                    LabeledContent("Total Memory", value: group.formattedMemory(binary: viewModel.useBinaryUnits).text)
                    LabeledContent("Total Threads", value: formatThreads(group.totalThreads).text)
                    LabeledContent("Processes", value: "\(group.processCount)")
                }
                .formStyle(.grouped)

                // Process list
                GroupBox("Processes") {
                    VStack(spacing: 4) {
                        ForEach(group.processes, id: \.id) { process in
                            HStack {
                                Text(process.name)
                                    .font(.callout.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                Text("PID \(process.id.pid)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                let cpu = process.formattedCPU
                                Text(cpu.text)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(cpu.isAvailable ? .primary : .secondary)
                                let mem = process.formattedMemory(binary: viewModel.useBinaryUnits)
                                Text(mem.text)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(mem.isAvailable ? .primary : .secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Action buttons
                HStack {
                    Button("Quit") {
                        viewModel.quit(group: group)
                    }
                    .buttonStyle(.bordered)

                    Button("Force Quit", role: .destructive) {
                        viewModel.forceQuit(group: group)
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("Close") {
                        viewModel.getInfoGroupID = nil
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
                    .frame(height: 8)
            }
            .padding()
        }
    }

    // MARK: - Process Gone

    private var processGoneView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Process no longer running")
                .font(.headline)
            Spacer()
        }
        .padding()
    }
}
