import SwiftUI

/// A state in words with a colored dot. The words carry the meaning, so it reads without color.
/// A spinner takes the place of the dot while something is happening, so the words stay where they are.
struct StatusBadge: View {
    let text: LocalizedStringKey
    let tint: Color
    var isBusy = false
    @ScaledMetric(relativeTo: .callout) private var dotSize = 8

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint.gradient)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView().controlSize(.mini).transition(.opacity) } }
                .frame(width: dotSize, height: dotSize)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .lineLimit(1)
        .fixedSize()
        .fades(on: text)
    }
}

/// A short remark about an item, such as “Default”, that isn’t a state.
struct TagLabel: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.quaternary, in: .capsule)
    }
}

#Preview {
    HStack {
        StatusBadge(text: "Running", tint: .green)
        StatusBadge(text: "Stopped", tint: .gray)
        TagLabel("Default")
    }
    .padding()
}
