import SwiftUI

struct MemoryCompositionBar: View {
    let active: UInt64
    let wired: UInt64
    let compressed: UInt64
    let cached: UInt64
    let free: UInt64
    let total: UInt64

    private var segments: [(label: String, bytes: UInt64, color: Color)] {
        [
            ("Active", active, .blue),
            ("Wired", wired, .orange),
            ("Compressed", compressed, .purple),
            ("Cached", cached, .green),
            ("Free", free, .gray.opacity(0.3)),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(segments, id: \.label) { segment in
                        let fraction = total > 0
                            ? CGFloat(segment.bytes) / CGFloat(total)
                            : 0
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: fraction * geometry.size.width)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 12)

            HStack(spacing: 12) {
                ForEach(segments, id: \.label) { segment in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(segment.color)
                            .frame(width: 8, height: 8)
                        Text("\(segment.label) \(formatGB(segment.bytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func formatGB(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }
}
