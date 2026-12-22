import SwiftUI
import AppKit

struct ImagesListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var containerStore
    /// Finished downloads whose image is in the list by now.
    @State private var listedDownloads: Set<String> = []
    @State private var searchText = ""
    @State private var showPull = false
    @State private var pullQuery = ""
    @AppStorage("imageOrder") private var order = ListOrder.name
    @State private var tagging: ContainerImage?
    @State private var pushing: ContainerImage?
    @State private var pendingDeletion: [ContainerImage] = []
    @State private var showBuild = false
    @State private var running: RunRequest?
    @State private var requestedRun: String?
    @State private var confirmingPrune = false

    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue

    private var store: ImageStore { appModel.images }

    private var selection: Set<String> {
        get { appModel.navigator.imageSelection }
        nonmutating set { appModel.navigator.imageSelection = newValue }
    }

    var body: some View {
        decoratedList
            .task(id: pollIntervalRaw) { await store.poll(every: (PollInterval(rawValue: pollIntervalRaw) ?? .standard).images) }
            .onChange(of: store.images, initial: true) { _, items in
                guard store.hasLoaded else { return }
                let trimmed = selection.intersection(Set(items.map(\.id)))
                if trimmed != selection { selection = trimmed }
            }
            .onChange(of: appModel.navigator.downloadQuery, initial: true) { _, requested in
                guard let requested else { return }
                appModel.navigator.downloadQuery = nil
                pullQuery = requested
                showPull = true
            }
            .sheet(isPresented: $showPull, onDismiss: {
                pullQuery = ""
                runRequested()
            }) {
                PullImageSheet(localImages: store.images, query: pullQuery) { requestedRun = $0 }
            }
            .sheet(isPresented: $showBuild, onDismiss: runRequested) {
                BuildImageSheet(store: store) { requestedRun = $0 }
            }
            .sheet(item: $running) { request in
                RunContainerSheet(store: containerStore, configuration: request.configuration)
            }
            .onAppear { listedDownloads = succeededDownloads }
            .onChange(of: succeededDownloads) { _, succeeded in
                Task {
                    await store.refresh()
                    listedDownloads = succeeded
                }
            }
            .newItemCommand("Download Image…") { showPull = true }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
            .sheet(item: $tagging) { image in TagImageSheet(store: store, image: image) }
            .sheet(item: $pushing) { image in PushImageSheet(reference: image.configuration.name) }
    }

    private var succeededDownloads: Set<String> {
        Set(appModel.downloads.items.filter(\.run.hasSucceeded).map(\.reference))
    }

    private var entries: [ImageListEntry] {
        let listed = Set(filteredImages.map { ImageName.short($0.configuration.name) })
        return ImageListEntry.sorted(
            images: filteredImages,
            downloads: appModel.downloads.items.filter {
                !listed.contains(ImageName.short($0.reference)) && (!listedDownloads.contains($0.reference) || !$0.run.hasSucceeded)
            },
            isByName: order == .name
        )
    }

    /// An image being downloaded again shows that in its own row.
    private func download(of image: ContainerImage) -> ImageDownload? {
        let name = ImageName.short(image.configuration.name)
        return appModel.downloads.items.first { ImageName.short($0.reference) == name && !$0.run.hasSucceeded }
    }

    private func runRequested() {
        guard let reference = requestedRun else { return }
        requestedRun = nil
        run(reference)
    }

    private func run(_ reference: String) {
        running = RunRequest(reference: reference, images: store.images)
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).imageSelection) {
            ForEach(entries) { entry in
                switch entry {
                case let .download(download, _):
                    ImageDownloadRow(download: download).selectionDisabled()
                case let .image(image):
                    Group {
                        if let download = download(of: image) {
                            ImageDownloadRow(download: download)
                        } else {
                            ImageRow(image: image, users: users(of: image), run: { run(ImageName.short(image.configuration.name)) })
                        }
                    }
                    .tag(image.id)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { pendingDeletion = [image] } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
        }
        .showsSelection(selection, hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection.isEmpty) { imageMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            imageMenu(ids)
        }
        .onDeleteCommand {
            let selected = store.images.filter { selection.contains($0.id) }
            if !selected.isEmpty { pendingDeletion = selected }
        }
        .listAnimation(store.images, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
        .navigationTitle("Images")
        .areaSearch(text: $searchText, prompt: "Filter images")
        .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
        .toolbar { toolbarContent }
        .confirmationDialog(pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first.map { ImageName.short($0.configuration.name) } ?? "")”?" : "Delete \(pendingDeletion.count) images?", isPresented: deletionBinding) {
            Button("Delete", role: .destructive) {
                let names = pendingDeletion.map { $0.configuration.name }
                pendingDeletion = []
                Task { await store.delete(names) }
            }
        } message: {
            Text(deletionMessage)
        }
        .confirmationDialog("Delete all unused images?", isPresented: $confirmingPrune) {
            Button("Delete Unused Images", role: .destructive) { Task { await store.prune() } }
        } message: {
            Text("This deletes every image that no container uses. Ones you built or saved on this Mac can’t be downloaded again.")
        }
        .issueAlert(issueBinding) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    /// Apple's runtime deletes an image even while containers reference it, so the honest place
    /// to warn about in-use images is the confirmation, not an error afterwards.
    private var deletionMessage: String {
        let inUse = pendingDeletion.filter { inUseDigests.contains($0.configuration.descriptor.digest) }
        let base = String(localized: "Images you built or saved on this Mac can’t be downloaded again.")
        guard !inUse.isEmpty else { return base }
        let names = inUse.map { ImageName.short($0.configuration.name) }.formatted(.list(type: .and))
        let warning = inUse.count == 1
            ? String(localized: "\(names) is still used by a container.")
            : String(localized: "\(names) are still used by containers.")
        return "\(base)\n\(warning)"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Button { showPull = true } label: { Label("Download Image", systemImage: "arrow.down.circle") }
                .help("Download an Image…")
            Button { showBuild = true } label: { Label("Build Image", systemImage: "hammer") }
                .help("Build an Image…")
        }
        ToolbarItem {
            Menu {
                ListOrderPicker(order: $order)
                Divider()
                Button { importImage() } label: { Label("Import from File…", systemImage: "arrow.up.doc") }
                Divider()
                Button(role: .destructive) { confirmingPrune = true } label: { Label("Delete Unused Images…", systemImage: "trash") }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More Actions")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if selection.count == 1, let id = selection.first, let selected = store.images.first(where: { $0.id == id }) {
            ImageDetailView(image: selected, users: users(of: selected), run: { run(ImageName.short(selected.configuration.name)) }, push: { pushing = selected })
        } else if selection.count > 1 {
            ContentUnavailableView("\(selection.count) Selected", systemImage: "square.stack.3d.up", description: Text("Select a single image to inspect it."))
        }
    }

    private var filteredImages: [ContainerImage] {
        let found = store.images.filter { searchText.isEmpty || ImageName.short($0.configuration.name).localizedCaseInsensitiveContains(searchText) }
        return order == .name ? found : order.sorted(found, name: { ImageName.short($0.configuration.name) }, size: \.displaySize, date: \.configuration.creationDate)
    }

    /// Images currently backing a container, matched by canonical image digest (robust to how the
    /// container referenced the image — tag, digest, or short name). Derived from the shared
    /// ContainerStore poll rather than a second `ls --all` of our own.
    private var inUseDigests: Set<String> {
        Set(containerStore.containers.map { $0.configuration.image.descriptor.digest })
    }

    private func users(of image: ContainerImage) -> [Container] {
        containerStore.containers.filter { $0.configuration.image.descriptor.digest == image.configuration.descriptor.digest }
    }

    @ViewBuilder
    private func imageMenu(_ ids: Set<String>) -> some View {
        let selected = store.images.filter { ids.contains($0.id) }
        if selected.count == 1, let image = selected.first {
            Button { run(ImageName.short(image.configuration.name)) } label: { Label("Run…", systemImage: "play.fill") }
            Divider()
            Button { appModel.downloads.start(ImageName.short(image.configuration.name), platform: .automatic) } label: { Label("Download Again", systemImage: "arrow.clockwise") }
            Button { tagging = image } label: { Label("Tag…", systemImage: "tag") }
            Button { pushing = image } label: { Label("Push…", systemImage: "arrow.up.circle") }
            Button { exportImage(image) } label: { Label("Export…", systemImage: "arrow.down.doc") }
            Divider()
        }
        if !selected.isEmpty {
            DeleteMenuButton(selected.count == 1 ? String(localized: "Delete…") : String(localized: "Delete \(selected.count)…")) { pendingDeletion = selected }
        }
    }

    private func exportImage(_ image: ContainerImage) {
        let panel = NSSavePanel()
        let safeName = ImageName.short(image.configuration.name)
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        panel.nameFieldStringValue = "\(safeName).tar"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await appModel.track(String(localized: "Exporting \(ImageName.short(image.configuration.name))…"), failure: String(localized: "Couldn’t Export the Image"), revealing: url) {
                try await store.save(image, to: url)
            }
        }
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await appModel.track(String(localized: "Importing \(url.lastPathComponent)…"), failure: String(localized: "Couldn’t Import the Image")) {
                try await store.load(from: url)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.images.isEmpty, appModel.downloads.items.isEmpty {
            EmptyStateGuide(
                icon: "square.stack.3d.up",
                title: "No Images",
                message: "An image is the blueprint a container runs from — an app and its dependencies, frozen and ready. Download one, or build your own.",
                primaryLabel: "Download an Image",
                primaryIcon: "arrow.down.circle",
                primaryAction: { showPull = true },
                secondaryLabel: "Build…",
                secondaryIcon: "hammer",
                secondaryAction: { showBuild = true },
                shortcuts: [
                    KeyboardHint(label: "Download an image", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if filteredImages.isEmpty, !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private var deletionBinding: Binding<Bool> {
        Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
    }

    private var issueBinding: Binding<RuntimeIssue?> {
        Binding(get: { store.issue }, set: { store.issue = $0 })
    }
}

/// A download stands where its image will be, so the list doesn’t jump when it is done.
enum ImageListEntry: Identifiable {
    case image(ContainerImage)
    /// Until the image is here, its download has the image's own identity, so that one row turns into the other.
    case download(ImageDownload, isUpdate: Bool)

    var id: String {
        switch self {
        case let .image(image): ImageName.short(image.configuration.name)
        case let .download(download, isUpdate): (isUpdate ? "download:" : "") + ImageName.short(download.reference)
        }
    }

    /// In any order but by name, nobody knows yet where a download belongs, so it comes first.
    static func sorted(images: [ContainerImage], downloads: [ImageDownload], isByName: Bool = true) -> [ImageListEntry] {
        var entries = images.map(ImageListEntry.image)
        for download in downloads {
            let isUpdate = images.contains { ImageName.short($0.configuration.name) == ImageName.short(download.reference) }
            if isUpdate, download.run.hasSucceeded { continue }
            let index = isByName ? entries.firstIndex { entry in
                guard case let .image(image) = entry else { return false }
                return ImageName.short(image.configuration.name) >= ImageName.short(download.reference)
            } : 0
            entries.insert(.download(download, isUpdate: isUpdate), at: index ?? entries.endIndex)
        }
        return entries
    }
}

/// Opens the run sheet for an image, already filled in for images the app knows.
struct RunRequest: Identifiable {
    let id = UUID()
    let configuration: RunConfiguration

    init(reference: String, images: [ContainerImage]) {
        var configuration = RunConfiguration()
        configuration.image = reference
        if let known = KnownImage.matching(reference) {
            configuration.apply(known)
        } else if let image = images.first(where: { ImageName.short($0.configuration.name) == ImageName.withDefaultTag(reference) }) {
            configuration.publish(image.exposedPorts)
        }
        self.configuration = configuration
    }
}

struct ImageRow: View {
    let image: ContainerImage
    let users: [Container]
    let run: () -> Void

    private var name: String { ImageName.short(image.configuration.name) }

    var body: some View {
        HStack(spacing: 12) {
            ImageTile(reference: name)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Int64(image.displaySize), format: .byteCount(style: .file))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
            Button(action: run) { Image(systemName: "play.fill") }
                .buttonStyle(.borderless)
                .help("Run a Container from This Image…")
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(subtitle), \(ByteCountFormatStyle(style: .file).format(Int64(image.displaySize)))")
        .accessibilityAction(named: "Run", run)
    }

    private var subtitle: String {
        let age = String(localized: "Created \(DateText.relative(image.configuration.creationDate))")
        switch users.count {
        case 0: return age
        case 1: return String(localized: "Used by \(users[0].id)")
        default: return String(localized: "Used by \(users.count) containers")
        }
    }
}

/// As high as the row of the finished image.
private struct ImageDownloadRow: View {
    let download: ImageDownload
    @Environment(AppModel.self) private var appModel

    var body: some View {
        HStack(spacing: 12) {
            ImageTile(reference: download.reference, isDimmed: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ImageName.short(download.reference)).font(.headline).lineLimit(1).truncationMode(.middle)
                if let error = download.run.error {
                    Text(error).font(.callout).foregroundStyle(.red).lineLimit(1).help(error)
                } else {
                    Text(status).font(.callout.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if download.run.error != nil {
                Button("Try Again") { appModel.downloads.start(download.reference, platform: download.platform) }
            } else {
                ProgressView(value: download.run.hasSucceeded ? 1 : download.run.progress?.fraction)
                    .progressViewStyle(.linear)
                    .appAnimation(download.run.progress?.fraction)
                    .frame(width: 120)
                    .accessibilityHidden(true)
            }
            Button { appModel.downloads.dismiss(download) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(download.run.error == nil ? "Stop Download" : "Dismiss")
                .accessibilityLabel(download.run.error == nil ? "Stop Download" : "Dismiss")
        }
        .padding(.vertical, 5)
    }

    private var status: String {
        guard let progress = download.run.progress else { return String(localized: "Connecting…") }
        return [String(localized: "Downloading"), progress.detail].compactMap(\.self).joined(separator: " · ")
    }
}

struct ImageDetailView: View {
    let image: ContainerImage
    let users: [Container]
    let run: () -> Void
    let push: () -> Void
    @State private var showsHistory = false

    private var name: String { ImageName.short(image.configuration.name) }

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(title: name, subtitle: ByteCountFormatStyle(style: .file).format(Int64(image.displaySize))) {
                ImageTile(reference: name, size: 56)
            } status: {
            } actions: {
                Button(action: run) { Label("Run…", systemImage: "play.fill") }
                Button(action: push) { Label("Push…", systemImage: "arrow.up.circle") }
            }
            details
        }
    }

    private var details: some View {
        Form {
            Section("Used By") {
                if users.isEmpty {
                    Text("No containers").foregroundStyle(.secondary)
                } else {
                    ForEach(users) { ContainerLink(container: $0) }
                }
            }
            Section {
                DateRow("Created", image.configuration.creationDate)
                LabeledContent("Digest", value: image.shortDigest)
            }
            Section("Platforms") {
                ForEach(image.realPlatforms, id: \.digest) { variant in
                    LabeledContent(platformLabel(variant)) {
                        Text(Int64(variant.size), format: .byteCount(style: .file))
                    }
                }
            }
            if !image.hostHistory.isEmpty {
                Section("History", isExpanded: $showsHistory) {
                    ForEach(Array(image.hostHistory.enumerated()), id: \.offset) { _, entry in
                        if let command = entry.instruction {
                            Text(command)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .lineLimit(4)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }

    private func platformLabel(_ variant: ImageVariant) -> String {
        var label = "\(variant.platform.os)/\(variant.platform.architecture)"
        if let v = variant.platform.variant { label += " (\(v))" }
        return label
    }
}

struct TagImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: ImageStore
    let image: ContainerImage

    @State private var target = ""
    @State private var isTagging = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text("Tag Image")) {
            Form {
                Section {
                    LabeledContent("Image", value: ImageName.short(image.configuration.name))
                    TextField("New name", text: $target, prompt: Text("you/my-app:1.0"))
                } footer: {
                    Text("The image keeps its current name too. To push to Docker Hub, start the new name with your account.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(isTagging)
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isTagging) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Tag", while: "Tagging…", isWorking: isTagging) { Task { await tag() } }
                        .disabled(target.isEmpty || isTagging)
                }
            }
        }
        .frame(width: 460, height: 280)
        .interactiveDismissDisabled(isTagging)
    }

    private func tag() async {
        isTagging = true
        error = nil
        do {
            try await store.tag(source: image.configuration.name, target: target)
            dismiss()
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isTagging = false
        }
    }
}
