import SwiftUI

struct StatCell: View {
  let value: String
  let width: CGFloat
  var color: Color?
  var isAvailable: Bool = true

  var body: some View {
    Text(value)
      .font(.callout)
      .monospacedDigit()
      .frame(width: width, alignment: .trailing)
      .foregroundStyle(isAvailable ? (color ?? .primary) : .secondary)
  }
}
