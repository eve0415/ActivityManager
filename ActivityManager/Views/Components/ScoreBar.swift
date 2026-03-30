import SwiftUI

struct ScoreBar: View {
  let score: Double
  let maxScore: Double
  let color: Color

  private var fraction: CGFloat {
    guard maxScore > 0 else { return 0 }
    return min(CGFloat(score / maxScore), 1.0)
  }

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        RoundedRectangle(cornerRadius: 3)
          .fill(.quaternary)
        RoundedRectangle(cornerRadius: 3)
          .fill(color)
          .frame(width: max(fraction * geometry.size.width, 0))
      }
    }
  }
}
