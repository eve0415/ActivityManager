import SwiftUI

struct ProcessSectionHeader: View {
    let category: ProcessCategory
    let groups: [AppGroup]
    let isCollapsed: Bool
    let useBinaryUnits: Bool
    var showDiskRead: Bool = false
    var showDiskWrite: Bool = false
    let onToggle: () -> Void

    private var totalCPU: Double? {
        let measured = groups.compactMap(\.totalCPU)
        return measured.isEmpty ? nil : measured.reduce(0.0, +)
    }

    private var totalMemory: UInt64? {
        let measured = groups.compactMap(\.totalMemoryBytes)
        return measured.isEmpty ? nil : measured.reduce(0, +)
    }

    private var totalDiskRead: UInt64? {
        let measured = groups.compactMap(\.totalDiskBytesRead)
        return measured.isEmpty ? nil : measured.reduce(0, +)
    }

    private var totalDiskWrite: UInt64? {
        let measured = groups.compactMap(\.totalDiskBytesWritten)
        return measured.isEmpty ? nil : measured.reduce(0, +)
    }

    private var groupCount: Int {
        groups.count
    }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))

                Text(category.displayName)
                    .font(.callout)
                    .fontWeight(.semibold)

                Text("(\(groupCount))")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Spacer()

                let cpu = formatCPU(totalCPU)
                StatCell(
                    value: cpu.text,
                    width: 70,
                    color: cpuColor,
                    isAvailable: cpu.isAvailable
                )

                let mem = formatBytes(totalMemory, binary: useBinaryUnits)
                StatCell(
                    value: mem.text,
                    width: 80,
                    isAvailable: mem.isAvailable
                )

                if showDiskRead {
                    let dr = formatBytes(totalDiskRead, binary: useBinaryUnits)
                    StatCell(value: dr.text, width: 80, isAvailable: dr.isAvailable)
                }
                if showDiskWrite {
                    let dw = formatBytes(totalDiskWrite, binary: useBinaryUnits)
                    StatCell(value: dw.text, width: 80, isAvailable: dw.isAvailable)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(0.5))
    }

    private var cpuColor: Color? {
        guard let totalCPU else { return nil }
        if totalCPU > 70 { return .red }
        if totalCPU > 30 { return .orange }
        return nil
    }
}
