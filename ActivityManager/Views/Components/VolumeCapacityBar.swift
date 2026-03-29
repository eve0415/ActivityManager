import SwiftUI

struct VolumeCapacityBar: View {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let binary: Bool

    private var fraction: CGFloat {
        guard totalBytes > 0 else { return 0 }
        return CGFloat(usedBytes) / CGFloat(totalBytes)
    }

    private var color: Color {
        if fraction > 0.9 { return .red }
        if fraction > 0.75 { return .orange }
        return .accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.quaternary)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: max(fraction * geometry.size.width, 0))
                }
            }
            .frame(height: 8)

            Text("\(formatBytes(usedBytes, binary: binary)) / \(formatBytes(totalBytes, binary: binary))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
