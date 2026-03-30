import SwiftUI

struct SubsystemScoreCard: View {
  let result: SubsystemResult
  let isExpanded: Bool
  let maxScore: Double
  let onToggle: () -> Void

  private var color: Color {
    switch result.subsystem {
    case .cpu: return .blue
    case .memory: return .green
    case .disk: return .orange
    case .network: return .purple
    }
  }

  var body: some View {
    Button(action: onToggle) {
      VStack(alignment: .leading, spacing: 8) {
        headerRow
        if isExpanded {
          testBreakdown
        }
      }
      .padding(.vertical, 8)
      .padding(.horizontal, 12)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    .animation(.easeInOut(duration: 0.15), value: isExpanded)
  }

  // MARK: - Header Row

  private var headerRow: some View {
    HStack {
      Image(systemName: "chevron.right")
        .font(.caption2)
        .foregroundStyle(.secondary)
        .rotationEffect(.degrees(isExpanded ? 90 : 0))

      Circle().fill(color).frame(width: 10, height: 10)

      Text(result.subsystem.displayName)
        .font(.callout)
        .fontWeight(.semibold)

      if result.thermalWarning {
        Image(systemName: "thermometer.sun.fill")
          .foregroundStyle(.orange)
          .font(.caption)
      }

      Spacer()

      ScoreBar(score: result.score, maxScore: maxScore, color: color)
        .frame(width: 120, height: 8)

      Text(result.formattedScore)
        .font(.title3)
        .fontWeight(.medium)
        .monospacedDigit()
        .frame(width: 80, alignment: .trailing)
    }
  }

  // MARK: - Test Breakdown

  private var testBreakdown: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(result.testResults) { test in
        HStack(spacing: 8) {
          Text(test.displayName)
            .font(.caption)
            .foregroundStyle(.secondary)

          Spacer()

          if test.thermalWarning {
            Image(systemName: "thermometer.sun.fill")
              .foregroundStyle(.orange)
              .font(.caption2)
          }

          ScoreBar(score: test.score, maxScore: maxScore, color: color)
            .frame(width: 80, height: 6)

          Text(test.formattedScore)
            .font(.caption)
            .monospacedDigit()
            .frame(width: 60, alignment: .trailing)
        }
      }
    }
    .padding(.leading, 28)
  }
}
