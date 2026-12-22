import SwiftUI
import AppKit

struct VolumesListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var containerStore
    @State private var searchText = ""
    @State private var showCreate = false
    @AppStorage("volumeOrder") private var order = ListOrder.name
    @State private var pendingDeletion: [Volume] = []
    @State private var cloning: Volume?
    @State private var restoring: BackupFile?
    @State private var confirmingPrune = false

    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue

    private var store: VolumeStore { appModel.volumes }

    private var selection: Set<String> {
        get { appModel.navigator.volumeSelection }
        nonmutating set { appModel.navigator.volumeSelection = newValue }
    }

    var body: some View {
        decoratedList
            .navigationTitle("Volumes")
            .areaSearch(text: $searchText, prompt: "Filter volumes")
            .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
            .toolbar { toolbarContent }
            .task(id: pollIntervalRaw) { await store.poll(every: (PollInterval(rawValue: pollIntervalRaw) ?? .standard).secondary) }
            .newItemCommand("New Volume…") { showCreate = true }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
        .onChange(of: store.volumes, initial: true) { _, items in
            guard store.hasLoaded else { return }
            let trimmed = selection.intersection(Set(items.map(\.id)))
            if trimmed != selection { selection = trimmed }
        }
        .sheet(isPresented: $showCreate) { CreateVolumeSheet(store: store) }
        .sheet(item: $cloning) { volume in CopyVolumeSheet(store: store, source: .volume(volume.configuration.name)) }
        .sheet(item: $restoring) { file in CopyVolumeSheet(store: store, source: .backup(file.url)) }
        .confirmationDialog(pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first?.id ?? "")”?" : "Delete \(pendingDeletion.count) volumes?", isPresented: deletionBinding) {
            Button("Delete", role: .destructive) {
                let ids = pendingDeletion.map(\.id)
                let mountedBy = Dictionary(uniqueKeysWithValues: pendingDeletion.map { ($0.id, containersMounting($0)) })
                pendingDeletion = []
                Task { await store.delete(ids, mountedBy: mountedBy) }
            }
        } message: {
            Text("Everything stored in \(pendingDeletion.count == 1 ? "it" : "them") is deleted for good. To keep a copy, choose Back Up first.")
        }
        .confirmationDialog("Delete all unused volumes?", isPresented: $confirmingPrune) {
            Button("Delete Unused Volumes", role: .destructive) { Task { await store.prune() } }
        } message: {
            Text("This deletes every volume that no container uses, with everything stored in it. You can’t undo this.")
        }
        .issueAlert(issueBinding) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    private func containersMounting(_ volume: Volume) -> [String] {
        UsageIndex.containersMounting(volume.configuration.name, in: containerStore.containers).map(\.id)
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).volumeSelection) {
            ForEach(filteredVolumes) { volume in
                VolumeRow(
                    volume: volume,
                    usedBytes: store.usedSizes[volume.id],
                    users: containersMounting(volume)
                )
                .tag(volume.id)
                .swipeActions(edge: .trailing) { deleteButton(volume) }
            }
        }
        .showsSelection(selection, hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection.isEmpty) { volumeMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            volumeMenu(ids)
        }
        .onDeleteCommand {
            let selected = store.volumes.filter { selection.contains($0.id) }
            if !selected.isEmpty { askToDelete(selected) }
        }
        .listAnimation(store.volumes, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button { showCreate = true } label: { Label("Create Volume", systemImage: "plus") }
                .help("Create Volume…")
        }
        ToolbarItem {
            Menu {
                ListOrderPicker(order: $order)
                Divider()
                Button { chooseBackup() } label: { Label("Restore a Backup…", systemImage: "arrow.up.doc") }
                Divider()
                Button(role: .destructive) { confirmingPrune = true } label: { Label("Delete Unused Volumes…", systemImage: "trash") }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More Actions")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if selection.count == 1, let id = selection.first, let selected = store.volumes.first(where: { $0.id == id }) {
            VolumeInspector(
                volume: selected, usedBytes: store.usedSizes[selected.id],
                backUp: { backUp(selected) }, duplicate: { cloning = selected }, delete: { askToDelete([selected]) }
            )
        } else if selection.count > 1 {
            ContentUnavailableView("\(selection.count) Selected", systemImage: "externaldrive", description: Text("Select a single volume to inspect it."))
        }
    }

    private func backUp(_ volume: Volume) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(volume.configuration.name).tgz"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await appModel.track(String(localized: "Backing up \(volume.configuration.name)…"), failure: String(localized: "Couldn’t Back Up the Volume"), revealing: url) {
                try await store.backUp(volume, to: url)
            }
        }
    }

    private func chooseBackup() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = String(localized: "Choose a volume backup — a tar archive, compressed or not")
        if panel.runModal() == .OK, let url = panel.url { restoring = BackupFile(url: url) }
    }

    @ViewBuilder
    private func deleteButton(_ volume: Volume) -> some View {
        Button(role: .destructive) { askToDelete([volume]) } label: { Label("Delete", systemImage: "trash") }
    }

    @ViewBuilder
    private func volumeMenu(_ ids: Set<String>) -> some View {
        let selected = store.volumes.filter { ids.contains($0.id) }
        if selected.count == 1, let volume = selected.first {
            Button { backUp(volume) } label: { Label("Back Up…", systemImage: "arrow.down.doc") }
            Button { cloning = volume } label: { Label("Duplicate…", systemImage: "plus.square.on.square") }
            Divider()
        }
        if !selected.isEmpty {
            DeleteMenuButton(selected.count == 1 ? String(localized: "Delete…") : String(localized: "Delete \(selected.count)…")) { askToDelete(selected) }
        }
    }

    private var filteredVolumes: [Volume] {
        let found = store.volumes.filter { searchText.isEmpty || $0.configuration.name.localizedCaseInsensitiveContains(searchText) }
        return order == .name ? found : order.sorted(found, name: \.configuration.name, size: { store.usedSizes[$0.id] ?? 0 }, date: \.configuration.creationDate)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.volumes.isEmpty {
            EmptyStateGuide(
                icon: "externaldrive",
                title: "No Volumes",
                message: "A volume stores data that needs to outlive a container — databases, uploads, caches — so it survives restarts and rebuilds.",
                primaryLabel: "Create a Volume",
                primaryAction: { showCreate = true },
                shortcuts: [
                    KeyboardHint(label: "Create a volume", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if filteredVolumes.isEmpty, !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    /// One that is in use can't go, so say that instead of asking.
    private func askToDelete(_ items: [Volume]) {
        if items.count == 1, let item = items.first, case let users = containersMounting(item), !users.isEmpty {
            store.issue = .volumeInUse(item.configuration.name, mountedBy: users)
        } else {
            pendingDeletion = items
        }
    }

    private var deletionBinding: Binding<Bool> {
        Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
    }

    private var issueBinding: Binding<RuntimeIssue?> {
        Binding(get: { store.issue }, set: { store.issue = $0 })
    }
}

struct VolumeRow: View {
    let volume: Volume
    let usedBytes: Int?
    var users: [String] = []

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile("externaldrive.fill", color: .indigo)
            VStack(alignment: .leading, spacing: 2) {
                Text(volume.configuration.name).font(.headline)
                Text(usage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let size {
                Text(size)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(volume.configuration.name)
        .accessibilityValue([usage, size].compactMap(\.self).joined(separator: ", "))
    }

    private var size: String? {
        usedBytes.map { ByteCountFormatStyle(style: .file).format(Int64($0)) }
    }

    private var usage: String {
        switch users.count {
        case 0: String(localized: "Not used by a container")
        case 1: String(localized: "Used by \(users[0])")
        default: String(localized: "Used by \(users.count) containers")
        }
    }
}

struct BackupFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct VolumeInspector: View {
    let volume: Volume
    let usedBytes: Int?
    let backUp: () -> Void
    let duplicate: () -> Void
    let delete: () -> Void
    @State private var showsFiles = false

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(title: volume.configuration.name, subtitle: usedBytes.map { ByteCountFormatStyle(style: .file).format(Int64($0)) } ?? "") {
                SymbolTile("externaldrive.fill", color: .indigo, size: 56)
            } status: {
            } actions: {
                Button(action: backUp) { Label("Back Up…", systemImage: "arrow.down.doc") }
                Button(action: duplicate) { Label("Duplicate…", systemImage: "plus.square.on.square") }
                Button(role: .destructive, action: delete) { Label("Delete…", systemImage: "trash") }
                    .labelStyle(.iconOnly)
                    .help("Delete…")
            }
            Picker("View", selection: $showsFiles) {
                Text("Details").tag(false)
                Text("Files").tag(true)
            }
            .tabsPickerStyle()
            .labelsHidden()
            .frame(width: 160)
            .padding(.bottom, 10)

            Divider()

            if showsFiles {
                VolumeFilesView(volume: volume.configuration.name)
            } else {
                VolumeDetailView(volume: volume)
            }
        }
    }
}

struct VolumeDetailView: View {
    let volume: Volume
    @Environment(ContainerStore.self) private var containerStore
    @State private var showsMore = false

    var body: some View {
        Form {
            Section("Used By") {
                let mounting = UsageIndex.containersMounting(volume.configuration.name, in: containerStore.containers)
                if mounting.isEmpty {
                    Text("No containers").foregroundStyle(.secondary)
                } else {
                    ForEach(mounting) { ContainerLink(container: $0) }
                }
            }
            Section {
                DateRow("Created", volume.configuration.creationDate)
                if let allocatedBytes = volume.configuration.sizeInBytes {
                    LabeledContent("Can grow to") {
                        Text(Int64(allocatedBytes), format: .byteCount(style: .file))
                    }
                }
            }
            Section("More", isExpanded: $showsMore) {
                LabeledContent("Format", value: volume.configuration.format)
                Text(volume.configuration.source)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            if !volume.configuration.labels.isEmpty {
                Section("Labels") {
                    ForEach(volume.configuration.labels.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                        LabeledContent(key, value: value)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
        .navigationTitle(volume.configuration.name)
    }
}

struct CopyVolumeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let store: VolumeStore
    let source: VolumeStore.Source

    @State private var name = ""
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text(source.actionTitle)) {
            Form {
                Section {
                    LabeledContent("From", value: source.title)
                    NameField(title: "New volume", name: $name, prompt: Text("my-volume"), problem: problem)
                } footer: {
                    if let user = runningUser {
                        Text("\(user) is using this volume. Stop it first if it’s a database, so the copy is complete.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isWorking) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Create", while: "Copying…", isWorking: isWorking) { Task { await create() } }
                        .disabled(name.isEmpty || problem != nil || isWorking)
                }
            }
        }
        .frame(width: 440, height: 300)
        .interactiveDismissDisabled(isWorking)
        .onAppear { name = source.suggestedName(existing: Set(store.volumes.map(\.id))) }
    }

    private var problem: String? { ItemName.item.problem(with: name, existing: isWorking ? [] : Set(store.volumes.map(\.id))) }

    private var runningUser: String? {
        guard case let .volume(name) = source else { return nil }
        return UsageIndex.containersMounting(name, in: appModel.containers.containers).first(where: \.isRunning)?.id
    }

    private func create() async {
        isWorking = true
        error = nil
        do {
            try await store.create(name: name, from: source)
            dismiss()
            appModel.navigator.volumeSelection = [name]
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isWorking = false
        }
    }
}

struct CreateVolumeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let store: VolumeStore

    @State private var name = ""
    @State private var size = ""
    @State private var isCreating = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text("Create Volume")) {
            Form {
                Section {
                    NameField(name: $name, prompt: Text("my-volume"), problem: problem)
                    TextField("Size limit", text: $size, prompt: Text("optional, e.g. 10G"))
                }
            }
            .formStyle(.grouped)
            .disabled(isCreating)
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isCreating) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Create", while: "Creating…", isWorking: isCreating) { Task { await create() } }
                        .disabled(name.isEmpty || problem != nil || isCreating)
                }
            }
        }
        .frame(width: 440, height: 300)
        .interactiveDismissDisabled(isCreating)
    }

    private var problem: String? { ItemName.item.problem(with: name, existing: isCreating ? [] : Set(store.volumes.map(\.id))) }

    private func create() async {
        isCreating = true
        error = nil
        do {
            try await store.create(name: name, size: size)
            dismiss()
            appModel.navigator.volumeSelection = [name]
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isCreating = false
        }
    }
}
