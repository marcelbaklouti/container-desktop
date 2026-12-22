import SwiftUI

/// One number people look for first, with the unit or context below it.
struct Fact: Identifiable {
    let title: LocalizedStringKey
    let value: String
    let detail: String
    let id = UUID()

    init(_ title: LocalizedStringKey, _ value: String, _ detail: String) {
        self.title = title
        self.value = value
        self.detail = detail
    }
}

/// The most important facts side by side, like the strip below an app’s name in the App Store.
struct FactStrip: View {
    let facts: [Fact]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 { Divider().padding(.vertical, 6) }
                VStack(spacing: 3) {
                    Text(fact.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(fact.value)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .appAnimation(fact.value)
                    Text(fact.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Tabs that switch what a pane shows. macOS 27 tells them apart from a choice between values.
    /// They fill their width: left to size themselves, they shrink on the first click.
    @ViewBuilder
    func tabsPickerStyle() -> some View {
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            pickerStyle(.tabs).buttonSizing(.flexible)
        } else {
            pickerStyle(.segmented).buttonSizing(.flexible)
        }
        #else
        pickerStyle(.segmented).buttonSizing(.flexible)
        #endif
    }
}
