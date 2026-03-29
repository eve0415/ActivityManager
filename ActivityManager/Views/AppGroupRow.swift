import SwiftUI

struct AppGroupRow: View {
    let group: AppGroup
    let icon: NSImage
    let useBinaryUnits: Bool
    let showThreads: Bool
    var showPID: Bool = false
    var showProcessCount: Bool = false
    var showArchitecture: Bool = false
    var showDiskRead: Bool = false
    var showDiskWrite: Bool = false
    var isExpanded: Bool = false
    var onToggleExpand: (() -> Void)?
    let onQuit: () -> Void
    let onForceQuit: () -> Void
    let onQuitProcess: (ProcessEntry) -> Void
    let onForceQuitProcess: (ProcessEntry) -> Void
    var onGetInfo: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        onToggleExpand?()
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

                let cpu = group.formattedCPU
                StatCell(value: cpu.text, width: 70, color: cpuColor(group.totalCPU), isAvailable: cpu.isAvailable)

                let mem = group.formattedMemory(binary: useBinaryUnits)
                StatCell(value: mem.text, width: 80, isAvailable: mem.isAvailable)

                if showThreads {
                    let threads = formatThreads(group.totalThreads)
                    StatCell(value: threads.text, width: 60, isAvailable: threads.isAvailable)
                }
                if showPID {
                    StatCell(value: "\(group.processes.first?.id.pid ?? 0)", width: 60)
                }
                if showProcessCount {
                    StatCell(value: "\(group.processCount)", width: 40)
                }
                if showArchitecture {
                    StatCell(value: group.processes.first?.architecture ?? "\u{2014}", width: 70)
                }
                if showDiskRead {
                    let dr = group.formattedDiskRead(binary: useBinaryUnits)
                    StatCell(value: dr.text, width: 80, isAvailable: dr.isAvailable)
                }
                if showDiskWrite {
                    let dw = group.formattedDiskWrite(binary: useBinaryUnits)
                    StatCell(value: dw.text, width: 80, isAvailable: dw.isAvailable)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Get Info") { onGetInfo?() }
                Divider()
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

                            let procCPU = process.formattedCPU
                            StatCell(value: procCPU.text, width: 70, color: cpuColor(process.cpuUsage), isAvailable: procCPU.isAvailable)

                            let procMem = process.formattedMemory(binary: useBinaryUnits)
                            StatCell(value: procMem.text, width: 80, isAvailable: procMem.isAvailable)

                            if showThreads {
                                let procThreads = formatThreads(process.threadCount)
                                StatCell(value: procThreads.text, width: 60, isAvailable: procThreads.isAvailable)
                            }
                            if showPID {
                                StatCell(value: "\(process.id.pid)", width: 60)
                            }
                            if showProcessCount {
                                Spacer().frame(width: 40)
                            }
                            if showArchitecture {
                                StatCell(value: process.architecture, width: 70)
                            }
                            if showDiskRead {
                                let dr = process.formattedDiskRead(binary: useBinaryUnits)
                                StatCell(value: dr.text, width: 80, isAvailable: dr.isAvailable)
                            }
                            if showDiskWrite {
                                let dw = process.formattedDiskWrite(binary: useBinaryUnits)
                                StatCell(value: dw.text, width: 80, isAvailable: dw.isAvailable)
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

    private func cpuColor(_ cpu: Double?) -> Color? {
        guard let cpu else { return nil }
        if cpu > 70 { return .red }
        if cpu > 30 { return .orange }
        return nil
    }
}
