import SwiftUI

struct NetworkDetailView: View {
    let metrics: SystemMetrics
    @Binding var selectedInterfaceIDs: Set<String>
    let binary: Bool

    private var displayInHistory: [Double] {
        if selectedInterfaceIDs.isEmpty { return metrics.netInHistory }
        let selected = metrics.networkInterfaces.filter { selectedInterfaceIDs.contains($0.id) }
        guard let first = selected.first else { return metrics.netInHistory }
        let count = first.inHistory.count
        return (0..<count).map { i in
            selected.reduce(0.0) { $0 + ($1.inHistory.indices.contains(i) ? $1.inHistory[i] : 0) }
        }
    }

    private var displayOutHistory: [Double] {
        if selectedInterfaceIDs.isEmpty { return metrics.netOutHistory }
        let selected = metrics.networkInterfaces.filter { selectedInterfaceIDs.contains($0.id) }
        guard let first = selected.first else { return metrics.netOutHistory }
        let count = first.outHistory.count
        return (0..<count).map { i in
            selected.reduce(0.0) { $0 + ($1.outHistory.indices.contains(i) ? $1.outHistory[i] : 0) }
        }
    }

    private var displayInRate: Double {
        if selectedInterfaceIDs.isEmpty { return metrics.netInBytesPerSec }
        return metrics.networkInterfaces.filter { selectedInterfaceIDs.contains($0.id) }.reduce(0) { $0 + $1.inBytesPerSec }
    }

    private var displayOutRate: Double {
        if selectedInterfaceIDs.isEmpty { return metrics.netOutBytesPerSec }
        return metrics.networkInterfaces.filter { selectedInterfaceIDs.contains($0.id) }.reduce(0) { $0 + $1.outBytesPerSec }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Network")
                .font(.title)
                .fontWeight(.semibold)
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.caption)
                    .foregroundStyle(.purple)
                Text(formatThroughput(displayInRate, binary: binary))
                Image(systemName: "arrow.up")
                    .font(.caption)
                    .foregroundStyle(.purple.opacity(0.5))
                Text(formatThroughput(displayOutRate, binary: binary))
            }
            .font(.title2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }

        if metrics.networkInterfaces.isEmpty && metrics.netInHistory.isEmpty {
            ContentUnavailableView {
                Label("No Active Network Interfaces", systemImage: "network.slash")
            } description: {
                Text("No network interfaces with traffic detected.")
            }
        } else {
            ThroughputChart(
                primaryHistory: displayInHistory,
                secondaryHistory: displayOutHistory,
                primaryColor: .purple,
                secondaryColor: .purple.opacity(0.5),
                primaryLabel: "In",
                secondaryLabel: "Out",
                isLarge: true,
                formatValue: { formatThroughput($0, binary: binary) }
            )
        }

        networkStatsGrid

        if !metrics.networkInterfaces.isEmpty {
            interfaceList
        }
    }

    // MARK: - Stats Grid

    @ViewBuilder
    private var networkStatsGrid: some View {
        Form {
            LabeledContent("In Rate") {
                Text(formatThroughput(metrics.netInBytesPerSec, binary: binary)).monospacedDigit()
            }
            LabeledContent("Out Rate") {
                Text(formatThroughput(metrics.netOutBytesPerSec, binary: binary)).monospacedDigit()
            }
            LabeledContent("Packets In") {
                Text(String(format: "%.0f /s", metrics.netPacketsInPerSec)).monospacedDigit()
            }
            LabeledContent("Packets Out") {
                Text(String(format: "%.0f /s", metrics.netPacketsOutPerSec)).monospacedDigit()
            }
            LabeledContent("Data Received") {
                Text(formatBytes(metrics.netTotalBytesIn, binary: binary)).monospacedDigit()
            }
            LabeledContent("Data Sent") {
                Text(formatBytes(metrics.netTotalBytesOut, binary: binary)).monospacedDigit()
            }
            LabeledContent("Errors In") {
                Text("\(metrics.netErrorsIn)").monospacedDigit()
            }
            LabeledContent("Errors Out") {
                Text("\(metrics.netErrorsOut)").monospacedDigit()
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Interface List

    @ViewBuilder
    private var interfaceList: some View {
        GroupBox("Interfaces") {
            VStack(spacing: 12) {
                ForEach(metrics.networkInterfaces) { iface in
                    let isSelected = selectedInterfaceIDs.contains(iface.id)
                    Button {
                        if selectedInterfaceIDs.contains(iface.id) {
                            selectedInterfaceIDs.remove(iface.id)
                        } else {
                            selectedInterfaceIDs.insert(iface.id)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: isSelected ? "circle.fill" : "circle")
                                    .font(.caption)
                                    .foregroundStyle(isSelected ? .purple : .secondary)

                                Text(iface.displayName)
                                    .font(.callout)
                                    .fontWeight(.medium)
                                Text("(\(iface.id))")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)

                                Spacer()

                                HStack(spacing: 8) {
                                    Label(formatBytes(iface.bytesIn, binary: binary), systemImage: "arrow.down")
                                    Label(formatBytes(iface.bytesOut, binary: binary), systemImage: "arrow.up")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }

                            // Metadata grid
                            HStack(spacing: 16) {
                                if let ipv4 = iface.ipv4Address {
                                    metadataItem("IPv4", ipv4)
                                }
                                if let ipv6 = iface.ipv6Address {
                                    metadataItem("IPv6", ipv6)
                                }
                                if let mac = iface.macAddress {
                                    metadataItem("MAC", mac)
                                }
                                if let subnet = iface.subnetMask {
                                    metadataItem("Subnet", subnet)
                                }
                            }
                            .padding(.leading, 20)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if iface.id != metrics.networkInterfaces.last?.id {
                        Divider()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func metadataItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
