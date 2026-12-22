import SwiftUI

struct KeyboardHint: Identifiable {
    let id = UUID()
    let label: String
    let keys: String
}

/// A spacious empty-state that does more than say "nothing here": it explains, in plain language,
/// what the resource is, offers the primary action, and surfaces the relevant keyboard shortcuts.
struct EmptyStateGuide: View {
    let icon: String
    let title: String
    let message: String
    var primaryLabel: String? = nil
    var primaryIcon: String = "plus"
    var primaryAction: (() -> Void)? = nil
    var secondaryLabel: String? = nil
    var secondaryIcon: String = "square.stack.3d.up"
    var secondaryAction: (() -> Void)? = nil
    var tertiaryLabel: String? = nil
    var tertiaryIcon: String = "shippingbox.and.arrow.backward"
    var tertiaryAction: (() -> Void)? = nil
    var shortcuts: [KeyboardHint] = []
    /// Images to start from with one click, for people who don’t know yet what to type.
    var suggestions: [KnownImage] = []
    var onSuggestion: (KnownImage) -> Void = { _ in }
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 46
    @ScaledMetric(relativeTo: .callout) private var messageWidth = 380

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text(title).font(.title2.weight(.semibold))
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: messageWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if primaryLabel != nil || secondaryLabel != nil || tertiaryLabel != nil {
                HStack(spacing: 10) {
                    if let primaryLabel, let primaryAction {
                        Button(action: primaryAction) {
                            Label(primaryLabel, systemImage: primaryIcon)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let secondaryLabel, let secondaryAction {
                        Button(action: secondaryAction) {
                            Label(secondaryLabel, systemImage: secondaryIcon)
                        }
                        .buttonStyle(.bordered)
                    }
                    if let tertiaryLabel, let tertiaryAction {
                        Button(action: tertiaryAction) {
                            Label(tertiaryLabel, systemImage: tertiaryIcon)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
            }

            if !suggestions.isEmpty {
                HStack(spacing: 12) {
                    ForEach(suggestions) { known in
                        Button { onSuggestion(known) } label: {
                            VStack(spacing: 8) {
                                ImageTile(reference: known.repository, size: 48)
                                Text(known.title).font(.callout)
                            }
                            .frame(width: 92)
                            .padding(.vertical, 12)
                            .background(.quinary, in: .rect(cornerRadius: 16))
                            .contentShape(.rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .help(known.summary)
                    }
                }
            }

            if !shortcuts.isEmpty {
                VStack(spacing: 7) {
                    ForEach(shortcuts) { hint in
                        KeyboardHintRow(hint: hint)
                    }
                }
                .frame(maxWidth: 260)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

private struct KeyboardHintRow: View {
    let hint: KeyboardHint
    @ScaledMetric(relativeTo: .caption) private var keyPaddingHorizontal = 7
    @ScaledMetric(relativeTo: .caption) private var keyPaddingVertical = 2

    var body: some View {
        HStack(spacing: 16) {
            Text(hint.label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(hint.keys)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, keyPaddingHorizontal)
                .padding(.vertical, keyPaddingVertical)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
        }
    }
}
