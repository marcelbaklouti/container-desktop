import SwiftUI

/// The top of an inspector: what is selected, how it is doing, and what can be done with it.
struct DetailHeader<Tile: View, Status: View, Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let tile: Tile
    @ViewBuilder let status: Status
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                tile
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.title2.bold())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(title)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(subtitle)
                    }
                    // Another item is another state, not a change of this one.
                    status.id(title).textSelection(.disabled)
                }
                Spacer(minLength: 0)
            }
            .textSelection(.enabled)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) { actions }
            }
            .buttonStyle(.glass)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
