import SwiftUI

/// A list row with an extra column when the list is wide enough. It goes by the row’s width alone, which all rows
/// share, so the column is there for every row or for none.
struct RoomyRow<Content: View>: View {
    @ViewBuilder let content: (_ isRoomy: Bool) -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            content(true).frame(idealWidth: 620, maxWidth: .infinity)
            content(false)
        }
    }
}
