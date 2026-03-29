import SwiftUI

struct SortableColumnHeader: View {
    let title: String
    let sortOrder: SortOrder
    @Binding var currentSort: SortOrder
    @Binding var ascending: Bool
    var width: CGFloat? = nil
    var alignment: Alignment = .trailing
    var onSortChanged: (() -> Void)? = nil

    private var isActive: Bool { currentSort == sortOrder }

    var body: some View {
        Button {
            if isActive {
                ascending.toggle()
            } else {
                currentSort = sortOrder
                ascending = false
            }
            onSortChanged?()
        } label: {
            HStack(spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if isActive {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(width: width, alignment: alignment)
    }
}
