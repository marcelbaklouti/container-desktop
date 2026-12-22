import SwiftUI

/// When something happened: the day and time as this Mac writes them, with how long ago that is below.
struct DateRow: View {
    let title: LocalizedStringKey
    let iso: String

    init(_ title: LocalizedStringKey, _ iso: String) {
        self.title = title
        self.iso = iso
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            LabeledContent {
                Text(DateText.date(iso).map(DateText.exact) ?? iso)
            } label: {
                Text(title)
                if DateText.date(iso) != nil { Text(DateText.relative(iso)) }
            }
        }
    }
}
