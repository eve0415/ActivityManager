import SwiftUI

struct StatCell: View {
    let value: String
    let width: CGFloat
    var highlight: Bool = false

    var body: some View {
        Text(value)
            .font(.callout)
            .monospacedDigit()
            .frame(width: width, alignment: .trailing)
            .foregroundStyle(highlight ? .red : .primary)
    }
}
