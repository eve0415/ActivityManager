import SwiftUI

struct AppGroupRow: View {
    let group: AppGroup
    let icon: NSImage
    let useBinaryUnits: Bool
    let showThreads: Bool
    let onQuit: () -> Void
    let onForceQuit: () -> Void
    let onQuitProcess: (ProcessEntry) -> Void
    let onForceQuitProcess: (ProcessEntry) -> Void

    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .buttonStyle(.plain)

                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 0) {
                    Text(group.displayName)
                        .font(.body)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    if group.processCount > 1 {
                        Text("\(group.processCount) processes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                StatCell(value: group.formattedCPU, width: 70)
                StatCell(
                    value: group.formattedMemory(binary: useBinaryUnits),
                    width: 80
                )
                if showThreads {
                    StatCell(value: "\(group.totalThreads)", width: 60)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Quit \(group.displayName)") { onQuit() }
                Button("Force Quit \(group.displayName)", role: .destructive) { onForceQuit() }
            }

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(group.processes, id: \.id) { process in
                        HStack(spacing: 8) {
                            Spacer()
                                .frame(width: 12)

                            Image(systemName: "arrow.turn.down.right")
                                .font(.caption2)
                                .foregroundStyle(.quaternary)

                            Text(process.name)
                                .font(.callout)
                                .monospaced()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Text("PID \(process.id.pid)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)

                            Spacer()

                            StatCell(value: process.formattedCPU, width: 70)
                            StatCell(
                                value: process.formattedMemory(binary: useBinaryUnits),
                                width: 80
                            )
                            if showThreads {
                                StatCell(value: "\(process.threadCount)", width: 60)
                            }
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("Quit \(process.name) (PID \(process.id.pid))") {
                                onQuitProcess(process)
                            }
                            Button("Force Quit \(process.name)", role: .destructive) {
                                onForceQuitProcess(process)
                            }
                            Divider()
                            Button("Copy PID") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("\(process.id.pid)", forType: .string)
                            }
                            Button("Copy Path") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(process.path, forType: .string)
                            }
                        }
                    }
                }
                .padding(.leading, 28)
                .background(Color.primary.opacity(0.02))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
