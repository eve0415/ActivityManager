import SwiftUI

struct ProcessInspectorView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        Group {
            if let process = viewModel.selectedProcess {
                processDetail(process)
            } else if let group = viewModel.selectedGroup {
                groupDetail(group)
            } else {
                ContentUnavailableView(
                    "No Selection",
                    systemImage: "sidebar.right",
                    description: Text("Select an application or process to view details.")
                )
            }
        }
        .frame(minWidth: 220)
    }

    @ViewBuilder
    private func groupDetail(_ group: AppGroup) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Image(nsImage: viewModel.icon(for: group))
                        .resizable()
                        .frame(width: 64, height: 64)

                    Text(group.displayName)
                        .font(.title3)
                        .fontWeight(.semibold)
                }
                .padding(.top)

                Divider()

                Form {
                    if let bundlePath = group.bundlePath {
                        LabeledContent("Bundle Path", value: bundlePath)
                    }
                    LabeledContent("Bundle ID", value: group.id)
                    LabeledContent("Processes", value: "\(group.processCount)")
                    LabeledContent("CPU", value: group.formattedCPU)
                    LabeledContent("Memory", value: group.formattedMemory(binary: viewModel.useBinaryUnits))
                    LabeledContent("Threads", value: "\(group.totalThreads)")
                }
                .formStyle(.grouped)

                GroupBox("Processes") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(group.processes, id: \.id) { process in
                            HStack {
                                Text(process.name)
                                    .font(.callout)
                                    .monospaced()
                                Spacer()
                                Text("PID \(process.id.pid)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectedProcessID = process.id
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func processDetail(_ process: ProcessEntry) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)

                    Text(process.name)
                        .font(.title3)
                        .fontWeight(.semibold)

                    Text("PID \(process.id.pid)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top)

                Divider()

                Form {
                    LabeledContent("Full Path", value: process.path)
                    LabeledContent("Parent PID", value: "\(process.parentID)")
                    LabeledContent("User", value: process.userName)
                    LabeledContent("Architecture", value: process.architecture)
                    LabeledContent("CPU", value: process.formattedCPU)
                    LabeledContent("Memory", value: process.formattedMemory(binary: viewModel.useBinaryUnits))
                    LabeledContent("Threads", value: "\(process.threadCount)")
                }
                .formStyle(.grouped)

                Button {
                    viewModel.selectedProcessID = nil
                } label: {
                    Label("Back to Group", systemImage: "chevron.left")
                }
                .buttonStyle(.link)
                .padding(.horizontal)
            }
        }
    }
}
