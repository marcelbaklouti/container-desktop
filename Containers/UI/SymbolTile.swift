import SwiftUI

/// The colored symbol that leads a row or a header, in the style of System Settings.
struct SymbolTile: View {
    let systemImage: String
    var color: Color = .blue
    var isDimmed = false
    @ScaledMetric private var size: CGFloat

    init(_ systemImage: String, color: Color = .blue, isDimmed: Bool = false, size: CGFloat = 30) {
        self.systemImage = systemImage
        self.color = color
        self.isDimmed = isDimmed
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.48, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background((isDimmed ? Color.gray : color).gradient, in: .rect(cornerRadius: size * 0.25, style: .continuous))
            .opacity(isDimmed ? 0.7 : 1)
            .accessibilityHidden(true)
    }
}

/// A tile that shows at a glance what an image holds: the logo of the software, or a symbol for its kind.
struct ImageTile: View {
    let reference: String
    let isDimmed: Bool
    let showsLogo: Bool
    let size: CGFloat
    @ScaledMetric private var scaledSize: CGFloat

    init(reference: String, isDimmed: Bool = false, showsLogo: Bool = true, size: CGFloat = 30) {
        self.reference = reference
        self.isDimmed = isDimmed
        self.showsLogo = showsLogo
        self.size = size
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        if showsLogo, let logo = ImageLogo(reference: reference) {
            Image("Logos/\(logo.asset)")
                .resizable()
                .scaledToFit()
                .foregroundStyle(logo.needsDarkMark && !isDimmed ? Color.black.opacity(0.85) : .white)
                .padding(scaledSize * 0.2)
                .frame(width: scaledSize, height: scaledSize)
                .background((isDimmed ? Color.gray : logo.color).gradient, in: shape)
                // Keeps nearly black logos such as Rust’s apart from a dark window.
                .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
                .opacity(isDimmed ? 0.7 : 1)
                .accessibilityHidden(true)
        } else {
            let kind = ImageKind(reference: reference)
            SymbolTile(kind.symbol, color: kind.color, isDimmed: isDimmed, size: size)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: scaledSize * 0.25, style: .continuous) }
}

extension ImageLogo {
    var color: Color {
        func part(_ shift: UInt32) -> Double { Double((brandColor >> shift) & 0xFF) / 255 }
        return Color(red: part(16), green: part(8), blue: part(0))
    }
}

extension ImageKind {
    var symbol: String {
        switch self {
        case .database: "cylinder.split.1x2.fill"
        case .cache: "bolt.fill"
        case .web: "globe"
        case .queue: "tray.2.fill"
        case .search: "magnifyingglass"
        case .storage: "externaldrive.fill"
        case .mail: "envelope.fill"
        case .monitoring: "chart.xyaxis.line"
        case .language: "chevron.left.forwardslash.chevron.right"
        case .system: "terminal.fill"
        case .other: "shippingbox.fill"
        }
    }

    var color: Color {
        switch self {
        case .database: .blue
        case .cache: .red
        case .web: .green
        case .queue: .orange
        case .search: .pink
        case .storage: .indigo
        case .mail: .cyan
        case .monitoring: .purple
        case .language: .teal
        case .system: Color(white: 0.35)
        case .other: .brown
        }
    }
}

#Preview {
    HStack {
        ForEach(["postgres", "redis", "nginx", "rabbitmq", "getmeili/meilisearch", "rustfs/rustfs", "axllent/mailpit", "grafana/grafana", "node", "alpine", "me/app"], id: \.self) {
            ImageTile(reference: $0, size: 40)
        }
    }
    .padding()
}
