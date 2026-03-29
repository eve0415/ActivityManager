import SwiftUI

struct ProcessSectionHeader: View {
    let category: ProcessCategory
    let groups: [AppGroup]
    let isCollapsed: Bool
    let useBinaryUnits: Bool
    let onToggle: () -> Void

    private var totalCPU: Double {
        groups.reduce(0.0) { $0 + $1.totalCPU }
    }

    private var totalMemory: UInt64 {
        groups.reduce(UInt64(0)) { $0 + $1.totalMemoryBytes }
    }

    private var processCount: Int {
        groups.reduce(0) { $0 + $1.processCount }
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

                Text("(\(processCount))")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Spacer()

                StatCell(
                    value: formattedCPU,
                    width: 70,
                    color: cpuColor
                )

                StatCell(
                    value: formatBytes(totalMemory, binary: useBinaryUnits),
                    width: 80
                )
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(0.5))
    }

    private var formattedCPU: String {
        if totalCPU < 0.1 { return "\u{2014}" }
        if totalCPU >= 100 { return String(format: "%.0f%%", totalCPU) }
        return String(format: "%.1f%%", totalCPU)
    }

    private var cpuColor: Color? {
        if totalCPU > 70 { return .red }
        if totalCPU > 30 { return .orange }
        return nil
    }
}
