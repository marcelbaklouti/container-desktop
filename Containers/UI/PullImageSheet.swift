import SwiftUI

extension PullPlatform {
    var title: LocalizedStringKey {
        switch self {
        case .automatic: "Best for This Mac"
        case .intel: "Intel"
        case .all: "All Platforms"
        }
    }
}

/// Finds an image, on Docker Hub or by its full name, and downloads it.
struct PullImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let localImages: [ContainerImage]
    /// Called after the sheet closed because someone wants to run the image.
    let onRun: (String) -> Void

    @State private var query: String
    @State private var results: [DockerHub.Repository]?
    @State private var searchFailure: String?
    @State private var chosen: ImageChoice?
    @FocusState private var isSearchFocused: Bool

    init(localImages: [ContainerImage], query: String = "", onRun: @escaping (String) -> Void) {
        self.localImages = localImages
        self.onRun = onRun
        _query = State(initialValue: query)
    }

    var body: some View {
        ZStack {
            // Stays behind the chosen image, so that going back leads to the same place in the list.
            browser
                .modifier(NearbyModifier(isAway: chosen != nil, x: -36))
                .disabled(chosen != nil)
                .accessibilityHidden(chosen != nil)
            if let chosen {
                ImageChoiceView(choice: chosen, localImages: localImages, goBack: { self.chosen = nil }, run: run)
                    .transition(NearbyTransition(x: 36))
            }
        }
        .appAnimation(chosen, .page)
        .onChange(of: chosen) { if chosen == nil { isSearchFocused = true } }
        .frame(width: 780, height: 540)
        .task(id: query) { await search() }
    }

    private var browser: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if trimmedQuery.isEmpty {
                    ForEach(KnownImage.shelves, id: \.title) { shelf in
                        sectionTitle(shelf.title)
                        grid(shelf.images.map(ImageChoice.init(known:)))
                    }
                } else {
                    if let searchFailure {
                        ContentUnavailableView("Couldn’t Search Docker Hub", systemImage: "wifi.exclamationmark", description: Text(searchFailure))
                    } else if let results, !results.isEmpty {
                        sectionTitle(String(localized: "Docker Hub"))
                        grid(results.map(ImageChoice.init(repository:)))
                    } else if results == nil, isSearchable {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    }
                    // Comes with the results, which would otherwise push it away from under the pointer.
                    if results != nil || !isSearchable, !(results ?? []).contains(where: { $0.repoName == trimmedQuery }) {
                        sectionTitle(isSearchable ? String(localized: "Exact Name") : String(localized: "Image"))
                        grid([ImageChoice(reference: trimmedQuery)])
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search", text: $query, prompt: Text("Search Docker Hub, or paste an image name"))
                        .textFieldStyle(.plain)
                        .focused($isSearchFocused)
                        .onSubmit(openFirst)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Clear Search")
                    }
                }
                .font(.title3)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: .capsule)
                Button("Done") { dismiss() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .onAppear { isSearchFocused = true }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title2.bold())
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
    }

    private func grid(_ choices: [ImageChoice]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 32), GridItem(.flexible())], spacing: 0) {
            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                ImageShelfRow(
                    choice: choice,
                    localImages: localImages,
                    hasDivider: index + (choices.count.isMultiple(of: 2) ? 2 : 1) < choices.count,
                    open: { chosen = choice },
                    run: run
                )
            }
        }
    }

    private func run(_ reference: String) {
        dismiss()
        onRun(reference)
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    /// A reference with a tag or another registry is already complete; only names are looked up.
    private var isSearchable: Bool {
        trimmedQuery.count > 1 && !trimmedQuery.contains(":") && !(trimmedQuery.split(separator: "/").first ?? "").contains(".")
    }

    private func openFirst() {
        guard !trimmedQuery.isEmpty else { return }
        chosen = isSearchable ? results?.first.map(ImageChoice.init(repository:)) ?? ImageChoice(reference: trimmedQuery) : ImageChoice(reference: trimmedQuery)
    }

    private func search() async {
        searchFailure = nil
        guard isSearchable else {
            results = nil
            return
        }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        do {
            let found = try await DockerHub.search(trimmedQuery)
            guard !Task.isCancelled else { return }
            results = DockerHub.ranked(found)
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            searchFailure = error.localizedDescription
        }
    }
}

/// An image someone may want, from the popular ones, a search result, or typed in full.
struct ImageChoice: Identifiable, Hashable {
    let repository: String
    let title: String
    let summary: String
    /// The version that was typed, when it was.
    var tag: String?
    var hub: DockerHub.Repository?
    var isOfficial = false
    var isOnDockerHub = true

    var id: String { repository }

    init(known: KnownImage) {
        repository = known.repository
        title = known.title
        summary = known.summary
        isOfficial = !known.repository.contains("/")
    }

    init(repository hub: DockerHub.Repository) {
        repository = hub.repoName
        title = KnownImage.matching(hub.repoName)?.title ?? hub.repoName
        summary = hub.shortDescription
        isOfficial = hub.isOfficial
        self.hub = hub
    }

    init(reference: String) {
        let short = ImageName.short(reference)
        repository = ImageName.repository(short)
        title = repository
        tag = short == repository ? nil : String(short.dropFirst(repository.count))
        let first = short.split(separator: "/").first.map(String.init) ?? ""
        isOnDockerHub = !(short.contains("/") && (first.contains(".") || first.contains(":") || first == "localhost"))
        summary = isOnDockerHub ? String(localized: "From Docker Hub") : String(localized: "From \(first)")
    }

    /// What a click on Get downloads.
    var defaultReference: String { repository + (tag ?? ":latest") }

    /// A version that is already on this Mac, the one Get would download if possible.
    func localReference(in images: [ContainerImage]) -> String? {
        let versions = images.map { ImageName.short($0.configuration.name) }.filter { ImageName.repository($0) == repository }
        return versions.first { $0 == defaultReference } ?? versions.first
    }
}

private struct ImageShelfRow: View {
    let choice: ImageChoice
    let localImages: [ContainerImage]
    let hasDivider: Bool
    let open: () -> Void
    let run: (String) -> Void
    @Environment(AppModel.self) private var appModel

    private var failure: String? { appModel.downloads[choice.defaultReference]?.run.error }

    var body: some View {
        let local = choice.localReference(in: localImages)
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 14) {
                    ImageTile(reference: choice.repository, showsLogo: ImageLogo.isFromMaker(choice.repository), size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(choice.title).font(.headline).lineLimit(1).truncationMode(.middle)
                            if choice.isOfficial {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.callout)
                                    .foregroundStyle(.blue)
                                    .help("Official Image")
                                    .accessibilityLabel("Official Image")
                            }
                        }
                        if let failure {
                            Text(failure).font(.callout).foregroundStyle(.red).lineLimit(1).help(failure)
                        } else {
                            Text(choice.summary.isEmpty ? choice.repository : choice.summary)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let hub = choice.hub {
                            Text("\(hub.pullCount.formatted(.number.notation(.compactName))) downloads")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the versions of this image")
            GetImageButton(reference: choice.defaultReference, isLocal: local != nil) { run(local ?? choice.defaultReference) }
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            if hasDivider { Divider().padding(.leading, 62) }
        }
    }
}

/// One image: what it is, which version to get, and the download itself.
private struct ImageChoiceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let choice: ImageChoice
    let localImages: [ContainerImage]
    let goBack: () -> Void
    let run: (String) -> Void

    @State private var tags: [DockerHub.Tag]?
    @State private var versionsFailure: String?
    @State private var isChecking = false
    @State private var isNewest = false
    @State private var details: DockerHub.Details?
    @State private var tag = "latest"
    @State private var filter = ""
    @State private var platform = PullPlatform.automatic

    private var reference: String {
        if let typed = choice.tag { return choice.repository + typed }
        return "\(choice.repository):\(tag)"
    }

    private var download: ImageDownload? { appModel.downloads[reference] }

    private var shownDownload: ImageDownload? {
        guard let download, download.run.isRunning || download.run.error != nil else { return nil }
        return download
    }

    private func isLocal(_ reference: String) -> Bool {
        localImages.contains { ImageName.short($0.configuration.name) == reference } || appModel.downloads[reference]?.run.hasSucceeded == true
    }

    var body: some View {
        VStack(spacing: 0) {
            navigationBar
            header
            if choice.isOnDockerHub || shownDownload != nil {
                Divider().padding(.horizontal, 28)
                // The progress takes the place of the facts, so the versions below stay where they are.
                ZStack {
                    FactStrip(facts: facts).modifier(NearbyModifier(isAway: shownDownload != nil)).accessibilityHidden(shownDownload != nil)
                    if let shownDownload {
                        CommandProgressView(run: shownDownload.run, startingTitle: "Connecting…", finishedTitle: "Downloaded", showsDetails: false)
                            .transition(NearbyTransition())
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            Divider().padding(.horizontal, 28)
            ZStack { versions.transition(NearbyTransition()) }.fades(on: tags == nil)
        }
        .task(id: filter) { await loadTags() }
        .task { await loadDetails() }
        .onChange(of: download?.run.hasSucceeded) { _, hasSucceeded in
            if isChecking, hasSucceeded == true { isNewest = true }
        }
        .onChange(of: reference) { isChecking = false; isNewest = false }
        .appAnimation(download?.run.isRunning)
        .onExitCommand(perform: goBack)
    }

    private var navigationBar: some View {
        HStack {
            Button(action: goBack) { Image(systemName: "chevron.left") }
                .buttonBorderShape(.circle)
                .help("Back to Search")
                .accessibilityLabel("Back to Search")
            Spacer()
            if choice.isOnDockerHub, let page = DockerHub.page(of: choice.repository) {
                Link(destination: page) { Label("Docker Hub", systemImage: "arrow.up.right") }
            }
            Button("Done") { dismiss() }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 22) {
            ImageTile(reference: choice.repository, showsLogo: ImageLogo.isFromMaker(choice.repository), size: 96)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(choice.title).font(.title.bold()).lineLimit(1).truncationMode(.middle)
                    if choice.isOfficial {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title3)
                            .foregroundStyle(.blue)
                            .help("Official Image")
                            .accessibilityLabel("Official Image")
                    }
                }
                Text(choice.summary)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    GetImageButton(reference: reference, isLocal: isLocal(reference), platform: platform, isProminent: true) { run(reference) }
                    Text(ImageName.short(reference))
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    if isLocal(reference), download?.run.isRunning != true {
                        if isNewest {
                            Label("You have the newest build", systemImage: "checkmark.circle.fill")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Check for a Newer Build") {
                                isChecking = true
                                appModel.downloads.start(reference, platform: platform)
                            }
                            .buttonStyle(.link)
                            .help("Downloads this version again if it changed")
                        }
                    }
                }
                .frame(minHeight: 32)
                .padding(.top, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 18)
    }

    private var facts: [Fact] {
        let count = IntegerFormatStyle<Int>.number.notation(.compactName)
        let selected = tags?.first { $0.name == tag }
        let size = selected?.nativeSize.map { ByteCountFormatStyle(style: .file).format(Int64($0)) }
        return [
            Fact("Downloads", (choice.hub?.pullCount ?? details?.pullCount)?.formatted(count) ?? "–", String(localized: "in total")),
            Fact("Stars", (choice.hub?.starCount ?? details?.starCount)?.formatted(count) ?? "–", String(localized: "on Docker Hub")),
            Fact("Size", size ?? "–", String(localized: "to download")),
            madeFor(selected),
            Fact("Updated", selected?.lastUpdated.map(DateText.relative) ?? "–", choice.tag == nil ? tag : ""),
        ]
    }

    private func madeFor(_ tag: DockerHub.Tag?) -> Fact {
        guard let tag, tag.images != nil else { return Fact("Made For", "–", "") }
        return tag.isIntelOnly
            ? Fact("Made For", String(localized: "Intel"), String(localized: "runs with Rosetta"))
            : Fact("Made For", String(localized: "Apple Silicon"), String(localized: "full speed"))
    }

    @ViewBuilder
    private var versions: some View {
        if let versionsFailure {
            ContentUnavailableView {
                Label("Couldn’t Load the Versions", systemImage: "wifi.exclamationmark")
            } description: {
                Text(versionsFailure)
            } actions: {
                Button("Try Again") { Task { await loadTags() } }
            }
        } else if choice.tag != nil || !choice.isOnDockerHub {
            ContentUnavailableView {
                Label(reference, systemImage: "shippingbox")
            } description: {
                Text(choice.isOnDockerHub ? "This exact version will be downloaded." : "Images from this registry can’t be listed. This exact version will be downloaded.")
            }
        } else if let tags {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Versions").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Picker("Platform", selection: $platform) {
                        ForEach(PullPlatform.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    TextField("Filter", text: $filter, prompt: Text("Filter versions"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                }
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 6)
                List(selection: tagSelection) {
                    ForEach(tags) { tag in
                        TagRow(tag: tag, isLocal: isLocal("\(choice.repository):\(tag.name)")).tag(tag.name)
                    }
                    if !filter.isEmpty, !tags.contains(where: { $0.name == filter }) {
                        Text("Use “\(filter)”").tag(filter)
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 20, for: .scrollContent)
            }
            .disabled(download?.run.isRunning == true)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var tagSelection: Binding<String?> {
        Binding(get: { tag }, set: { if let value = $0 { tag = value } })
    }

    private func loadDetails() async {
        guard choice.hub == nil, choice.isOnDockerHub else { return }
        details = try? await DockerHub.details(of: choice.repository)
    }

    private func loadTags() async {
        guard choice.tag == nil, choice.isOnDockerHub else { return }
        if !filter.isEmpty {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        }
        versionsFailure = nil
        let found: [DockerHub.Tag]
        do {
            found = try await DockerHub.tags(of: choice.repository, matching: filter)
        } catch {
            if !Task.isCancelled { versionsFailure = error.localizedDescription }
            return
        }
        guard !Task.isCancelled else { return }
        tags = found.isEmpty && filter.isEmpty ? [DockerHub.Tag(name: "latest", fullSize: nil, images: nil, lastUpdated: nil)] : found
        if filter.isEmpty, let first = tags?.first, !found.contains(where: { $0.name == tag }) { tag = first.name }
    }
}

private struct TagRow: View {
    let tag: DockerHub.Tag
    let isLocal: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(tag.name).fontWeight(.medium).lineLimit(1)
            if isLocal { TagLabel("On This Mac") }
            if tag.isIntelOnly { TagLabel("Intel only") }
            Spacer()
            if let updated = tag.lastUpdated {
                Text(DateText.relative(updated)).foregroundStyle(.secondary)
            }
            if let size = tag.nativeSize {
                Text(Int64(size), format: .byteCount(style: .file))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
