import SwiftUI

struct DiskDetailView: View {
    let metrics: SystemMetrics
    @Binding var selectedDiskIDs: Set<String>
    let binary: Bool

    private var displayReadHistory: [Double] {
        if selectedDiskIDs.isEmpty {
            return metrics.diskReadHistory
        }
        let selected = metrics.perDiskIO.filter { selectedDiskIDs.contains($0.id) }
        guard let first = selected.first else { return metrics.diskReadHistory }
        let count = first.readHistory.count
        return (0..<count).map { i in
            selected.reduce(0.0) { $0 + ($1.readHistory.indices.contains(i) ? $1.readHistory[i] : 0) }
        }
    }

    private var displayWriteHistory: [Double] {
        if selectedDiskIDs.isEmpty {
            return metrics.diskWriteHistory
        }
        let selected = metrics.perDiskIO.filter { selectedDiskIDs.contains($0.id) }
        guard let first = selected.first else { return metrics.diskWriteHistory }
        let count = first.writeHistory.count
        return (0..<count).map { i in
            selected.reduce(0.0) { $0 + ($1.writeHistory.indices.contains(i) ? $1.writeHistory[i] : 0) }
        }
    }

    private var displayReadRate: Double {
        if selectedDiskIDs.isEmpty { return metrics.diskReadBytesPerSec }
        return metrics.perDiskIO.filter { selectedDiskIDs.contains($0.id) }.reduce(0) { $0 + $1.readBytesPerSec }
    }

    private var displayWriteRate: Double {
        if selectedDiskIDs.isEmpty { return metrics.diskWriteBytesPerSec }
        return metrics.perDiskIO.filter { selectedDiskIDs.contains($0.id) }.reduce(0) { $0 + $1.writeBytesPerSec }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Disk")
                .font(.title)
                .fontWeight(.semibold)
            Spacer()
            Text("\(formatThroughput(displayReadRate, binary: binary)) read, \(formatThroughput(displayWriteRate, binary: binary)) write")
                .font(.title2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }

        if metrics.perDiskIO.isEmpty && metrics.diskReadHistory.isEmpty {
            ContentUnavailableView {
                Label("I/O Data Not Available", systemImage: "internaldrive")
            } description: {
                Text("Disk I/O statistics are not available in this environment.")
            }
        } else {
            ThroughputChart(
                primaryHistory: displayReadHistory,
                secondaryHistory: displayWriteHistory,
                primaryColor: .orange,
                secondaryColor: .orange.opacity(0.5),
                primaryLabel: "Read",
                secondaryLabel: "Write",
                isLarge: true,
                formatValue: { formatThroughput($0, binary: binary) }
            )
        }

        diskStatsGrid

        if !metrics.volumes.isEmpty {
            volumeList
        }
    }

    // MARK: - Stats Grid

    @ViewBuilder
    private var diskStatsGrid: some View {
        Form {
            LabeledContent("Read Rate") {
                Text(formatThroughput(metrics.diskReadBytesPerSec, binary: binary)).monospacedDigit()
            }
            LabeledContent("Write Rate") {
                Text(formatThroughput(metrics.diskWriteBytesPerSec, binary: binary)).monospacedDigit()
            }
            LabeledContent("Read IOPS") {
                Text(String(format: "%.0f", metrics.diskReadOpsPerSec)).monospacedDigit()
            }
            LabeledContent("Write IOPS") {
                Text(String(format: "%.0f", metrics.diskWriteOpsPerSec)).monospacedDigit()
            }
            LabeledContent("Avg Read Latency") {
                Text(String(format: "%.2f ms", metrics.diskReadLatencyMs)).monospacedDigit()
            }
            LabeledContent("Avg Write Latency") {
                Text(String(format: "%.2f ms", metrics.diskWriteLatencyMs)).monospacedDigit()
            }
            LabeledContent("Data Read") {
                Text(formatBytes(metrics.diskTotalBytesRead, binary: binary)).monospacedDigit()
            }
            LabeledContent("Data Written") {
                Text(formatBytes(metrics.diskTotalBytesWritten, binary: binary)).monospacedDigit()
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Volume List

    @ViewBuilder
    private var volumeList: some View {
        GroupBox("Volumes") {
            VStack(spacing: 8) {
                ForEach(metrics.volumes) { volume in
                    let isSelected = volume.diskBSDName.map { selectedDiskIDs.contains($0) } ?? false
                    Button {
                        if let bsdName = volume.diskBSDName {
                            if selectedDiskIDs.contains(bsdName) {
                                selectedDiskIDs.remove(bsdName)
                            } else {
                                selectedDiskIDs.insert(bsdName)
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: isSelected ? "circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(isSelected ? .orange : .secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(volume.name)
                                        .font(.callout)
                                        .fontWeight(.medium)
                                    if volume.mountPoint != "/" {
                                        Text(volume.mountPoint)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                VolumeCapacityBar(
                                    usedBytes: volume.usedBytes,
                                    totalBytes: volume.totalBytes,
                                    binary: binary
                                )
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
