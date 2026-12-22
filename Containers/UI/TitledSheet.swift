import SwiftUI

/// A sheet whose title stands above its content, on the same edge. A navigation title would be set in, as if a button came before it.
struct TitledSheet<Content: View, Accessory: View>: View {
    private let title: Text
    private let subtitle: String?
    private let content: Content
    private let accessory: Accessory

    init(_ title: Text, subtitle: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    title.font(.headline).accessibilityAddTraits(.isHeader)
                    if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer(minLength: 0)
                accessory
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 52)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension TitledSheet where Accessory == EmptyView {
    init(_ title: Text, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, content: content) { EmptyView() }
    }
}
