import SwiftUI

/// Goes to anything by name, from anywhere in the app.
struct QuickOpenSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var highlighted: String?
    @FocusState private var isFocused: Bool

    private struct Item: Identifiable {
        enum Icon { case image(String, isDimmed: Bool), symbol(String, Color) }

        let id: String
        let title: String
        let detail: String
        let kind: LocalizedStringKey
        let icon: Icon
        let open: (Navigator) -> Void
    }

    var body: some View {
        let items = results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Go To", text: $query, prompt: Text("Go to a container, stack, image, volume, or network"))
                    .textFieldStyle(.plain)
                    .font(.title2)
                    .focused($isFocused)
                    .onSubmit { open(items.first { $0.id == highlighted } ?? items.first) }
                    .onKeyPress(.downArrow) { move(1, in: items) }
                    .onKeyPress(.upArrow) { move(-1, in: items) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.borderless)
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in row(item, isHighlighted: item.id == (highlighted ?? items.first?.id)) }
                    }
                    .padding(8)
                }
                .onChange(of: highlighted) { _, id in if let id { proxy.scrollTo(id) } }
            }
        }
        .frame(width: 600, height: 420)
        .onChange(of: query) { highlighted = nil }
        .onAppear { isFocused = true }
        .task {
            async let images: Void = appModel.images.refresh()
            async let volumes: Void = appModel.volumes.refresh()
            async let networks: Void = appModel.networks.refresh()
            _ = await (images, volumes, networks)
        }
    }

    private func row(_ item: Item, isHighlighted: Bool) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                switch item.icon {
                case let .image(reference, isDimmed): ImageTile(reference: reference, isDimmed: isDimmed, size: 26)
                case let .symbol(name, color): SymbolTile(name, color: color, size: 26)
                }
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Text(item.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text(item.kind).font(.callout).foregroundStyle(.secondary).fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(isHighlighted ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private func move(_ step: Int, in items: [Item]) -> KeyPress.Result {
        guard !items.isEmpty else { return .ignored }
        let current = items.firstIndex { $0.id == highlighted } ?? 0
        highlighted = items[min(max(current + step, 0), items.count - 1)].id
        return .handled
    }

    private func open(_ item: Item?) {
        guard let item else { return }
        dismiss()
        item.open(appModel.navigator)
    }

    private var results: [Item] {
        let found = all.enumerated().compactMap { index, item in
            QuickOpenMatch.score(query, title: item.title, detail: item.detail).map { (score: $0, index: index, item: item) }
        }
        .sorted { ($1.score, $0.index) < ($0.score, $1.index) }
        .map(\.item)
        let name = query.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return found }
        return found + [Item(id: "download", title: String(localized: "Find “\(name)” on Docker Hub"), detail: "", kind: "Download", icon: .symbol("arrow.down", .blue)) {
            $0.downloadQuery = name
            $0.area = .images
        }]
    }

    private var all: [Item] {
        let containers = appModel.containers.containers
        var items = containers.sorted { ($0.isRunning ? 0 : 1, $0.id) < ($1.isRunning ? 0 : 1, $1.id) }.map { container in
            Item(
                id: "container/\(container.id)", title: container.id, detail: ImageName.short(container.configuration.image.reference), kind: "Container",
                icon: .image(container.configuration.image.reference, isDimmed: !container.isRunning)
            ) { $0.showContainer(container.id) }
        }
        items += Stack.stacks(from: containers).map { stack in
            Item(id: "stack/\(stack.id)", title: stack.name, detail: "", kind: "Stack", icon: .symbol("rectangle.3.group", .indigo)) {
                $0.stackSelection = stack.id
                $0.area = .stacks
            }
        }
        items += appModel.images.images.map { image in
            let name = ImageName.short(image.configuration.name)
            return Item(id: "image/\(image.id)", title: name, detail: "", kind: "Image", icon: .image(name, isDimmed: false)) {
                $0.imageSelection = [image.id]
                $0.area = .images
            }
        }
        items += appModel.volumes.volumes.map { volume in
            Item(id: "volume/\(volume.id)", title: volume.configuration.name, detail: "", kind: "Volume", icon: .symbol("externaldrive.fill", .indigo)) {
                $0.volumeSelection = [volume.id]
                $0.area = .volumes
            }
        }
        items += appModel.networks.networks.map { network in
            Item(id: "network/\(network.id)", title: network.configuration.name, detail: "", kind: "Network", icon: .symbol("network", .blue)) {
                $0.networkSelection = [network.id]
                $0.area = .networks
            }
        }
        items += (Area.resources + Area.tools).map { area in
            Item(id: "area/\(area.id)", title: area.title, detail: "", kind: "Page", icon: .symbol(area.systemImage, .gray)) { $0.area = area }
        }
        return items
    }
}
