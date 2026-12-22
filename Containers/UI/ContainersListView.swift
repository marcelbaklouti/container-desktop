import SwiftUI
import AppKit

struct ContainersListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(ContainerStatsStore.self) private var stats
    @State private var searchText = ""
    @AppStorage("showsRunningOnly") private var runningOnly = false
    @State private var pendingDeletion: [Container] = []
    @State private var showRunSheet = false
    @State private var pendingCommit: Container?
    @State private var launchProject: ComposeProject?
    @State private var showMigration = false
    @State private var confirmingPrune = false
    @State private var duplication: DuplicationPayload?
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow

    private struct DuplicationPayload: Identifiable {
        let id = UUID()
        let configuration: RunConfiguration
        let notes: [String]
    }

    private var visibleContainers: [Container] {
        let base = runningOnly ? store.containers.filter { $0.status?.state == "running" } : store.containers
        guard !searchText.isEmpty else { return base }
        return base.filter {
            $0.id.localizedCaseInsensitiveContains(searchText)
                || $0.configuration.image.reference.localizedCaseInsensitiveContains(searchText)
                || $0.configuration.publishedPorts.contains { String($0.hostPort).hasPrefix(searchText) }
        }
    }

    private struct ContainerGroup: Identifiable {
        let id: String
        let title: String?
        let containers: [Container]
    }

    private var containerGroups: [ContainerGroup] {
        let grouped = Dictionary(grouping: visibleContainers) { $0.project ?? "" }
        var groups: [ContainerGroup] = []
        for project in grouped.keys.filter({ !$0.isEmpty }).sorted() {
            let containers = (grouped[project] ?? []).sorted { $0.id < $1.id }
            groups.append(ContainerGroup(id: project, title: project, containers: containers))
        }
        if let standalone = grouped[""], !standalone.isEmpty {
            let title: String? = groups.isEmpty ? nil : String(localized: "Other Containers")
            groups.append(ContainerGroup(id: "__standalone__", title: title, containers: standalone.sorted { $0.id < $1.id }))
        }
        return groups
    }

    @ViewBuilder
    private func row(_ container: Container) -> some View {
        ContainerRow(container: container)
            .tag(container.id)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    pendingDeletion = [container]
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }

    private var selection: Set<String> {
        get { appModel.navigator.containerSelection }
        nonmutating set { appModel.navigator.containerSelection = newValue }
    }

    var body: some View {
        decoratedList
            .sheet(isPresented: $showRunSheet) {
                RunContainerSheet(store: store)
            }
            .sheet(item: $pendingCommit) { container in
                CommitContainerSheet(store: store, container: container)
            }
            .sheet(item: $launchProject) { project in
                ComposeLaunchSheet(project: project)
            }
            .onChange(of: appModel.navigator.wantsMigration, initial: true) { _, wanted in
                guard wanted else { return }
                appModel.navigator.wantsMigration = false
                showMigration = true
            }
            .sheet(isPresented: $showMigration) {
                MigrationSheet()
            }
            .sheet(item: $duplication) { payload in
                RunContainerSheet(store: store, configuration: payload.configuration, footnotes: payload.notes, isCopy: true)
            }
            .newItemCommand("Run Container…") { showRunSheet = true }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
            .onChange(of: store.containers, initial: true) { _, items in
                guard store.hasLoaded else { return }
                let trimmed = selection.intersection(Set(items.map(\.id)))
                if trimmed != selection { selection = trimmed }
            }
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).containerSelection) {
            ForEach(containerGroups) { group in
                Section {
                    ForEach(group.containers) { container in
                        row(container)
                    }
                } header: {
                    sectionHeader(group)
                }
            }
        }
        .showsSelection(selection, hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection.isEmpty) { bulkMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            bulkMenu(ids)
        } primaryAction: { ids in
            for id in ids { openWindow(id: "container", value: id) }
        }
        .onDeleteCommand {
            let selected = store.containers.filter { selection.contains($0.id) }
            if !selected.isEmpty { pendingDeletion = selected }
        }
        .listAnimation(store.containers, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
        .navigationTitle("Containers")
        .navigationSubtitle(overallSummary)
        .areaSearch(text: $searchText, prompt: "Filter containers")
        .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
        .toolbar { toolbarContent }
        .confirmationDialog(
            pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first?.id ?? "")”?" : "Delete \(pendingDeletion.count) containers?",
            isPresented: deletionBinding
        ) {
            // Asked of the store, since a container may have stopped or started after the menu was drawn.
            let running = store.containers.filter { container in container.isRunning && pendingDeletion.contains { $0.id == container.id } }.map(\.id)
            Button(running.isEmpty ? "Delete" : "Stop and Delete", role: .destructive) {
                let ids = pendingDeletion.map(\.id)
                pendingDeletion = []
                Task {
                    if !running.isEmpty { await store.stop(running) }
                    await store.delete(ids)
                }
            }
        } message: {
            Text("Everything written inside \(pendingDeletion.count == 1 ? "it" : "them") is deleted. Volumes keep their data.")
        }
        .confirmationDialog("Delete all stopped containers?", isPresented: $confirmingPrune) {
            Button(stoppedCount == 1 ? "Delete 1 Container" : "Delete \(stoppedCount) Containers", role: .destructive) {
                Task { await store.prune() }
            }
        } message: {
            Text("Everything written inside them is deleted, including stopped services of your stacks. Volumes keep their data.")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if selection.count == 1, let id = selection.first, let selected = store.containers.first(where: { $0.id == id }) {
            ContainerInspector(container: selected, tab: Bindable(appModel.navigator).containerTab)
        } else if selection.count > 1 {
            ContentUnavailableView("\(selection.count) Selected", systemImage: "shippingbox", description: Text("Select a single container to inspect it."))
        }
    }

    private var overallSummary: String {
        let runningIDs = store.containers.filter { $0.status?.state == "running" }.map(\.id)
        guard !runningIDs.isEmpty else { return "" }
        let memBytes = stats.totalMemory(for: runningIDs)
        guard memBytes > 0 else { return "\(runningIDs.count) running" }
        let cpu = CPUText.whole(stats.totalCPU(for: runningIDs))
        let mem = ByteCountFormatStyle(style: .memory).format(Int64(memBytes))
        return "\(runningIDs.count) running · \(cpu) CPU · \(mem)"
    }

    private func groupSummary(_ group: ContainerGroup) -> String? {
        let runningIDs = group.containers.filter { $0.status?.state == "running" }.map(\.id)
        guard !runningIDs.isEmpty else { return nil }
        let memBytes = stats.totalMemory(for: runningIDs)
        guard memBytes > 0 else { return nil }
        let cpu = CPUText.whole(stats.totalCPU(for: runningIDs))
        let mem = ByteCountFormatStyle(style: .memory).format(Int64(memBytes))
        return "\(cpu) · \(mem)"
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.containers.isEmpty {
            EmptyStateGuide(
                icon: "shippingbox",
                title: "No Containers",
                message: "Pick something to start with, or run any image. Everything stays in its own container, so your Mac stays clean.",
                primaryLabel: "Run a Container",
                primaryIcon: "plus",
                primaryAction: { showRunSheet = true },
                secondaryLabel: "Launch Stack",
                secondaryIcon: Area.stacks.systemImage,
                secondaryAction: { pickComposeFile() },
                tertiaryLabel: appModel.dockerAvailability != .notInstalled ? "Migrate from Docker" : nil,
                tertiaryAction: appModel.dockerAvailability != .notInstalled ? { showMigration = true } : nil,
                shortcuts: [
                    KeyboardHint(label: "Run a container", keys: "⌘N"),
                    KeyboardHint(label: "Launch a Compose stack", keys: "⇧⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                ],
                suggestions: KnownImage.starters,
                onSuggestion: { known in
                    var configuration = RunConfiguration()
                    configuration.image = known.repository
                    configuration.apply(known)
                    duplication = DuplicationPayload(configuration: configuration, notes: [])
                }
            )
        } else if visibleContainers.isEmpty, runningOnly {
            ContentUnavailableView {
                Label("Nothing Is Running", systemImage: "shippingbox")
            } actions: {
                Button("Show All Containers") { runningOnly = false }
            }
        } else if visibleContainers.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    /// Context menu for the current selection (one or many). SwiftUI passes the effective
    /// target set, so the same menu serves single-click and multi-select.
    @ViewBuilder
    private func bulkMenu(_ ids: Set<String>) -> some View {
        let selected = store.containers.filter { ids.contains($0.id) && store.pendingTransitions[$0.id] == nil }
        let running = selected.filter { $0.status?.state == "running" }
        let stopped = selected.filter { $0.status?.state != "running" }
        let restarting = selected.filter { appModel.restarts.isRestarting($0.id) }
        if !restarting.isEmpty {
            Button { Task { await appModel.stopRestarting(restarting.map(\.id)) } } label: { Label("Stop Restarting", systemImage: "stop.fill") }
        }
        if !stopped.isEmpty {
            Button { Task { await store.start(stopped.map(\.id)) } } label: { Label(actionLabel("Start", stopped.count), systemImage: "play.fill") }
        }
        if !running.isEmpty {
            Button { Task { await store.stop(running.map(\.id)) } } label: { Label(actionLabel("Stop", running.count), systemImage: "stop.fill") }
            Button { Task { await store.restart(running.map(\.id)) } } label: { Label(actionLabel("Restart", running.count), systemImage: "arrow.clockwise") }
        }
        if selected.count == 1, let container = selected.first {
            Divider()
            Button { openWindow(id: "container", value: container.id) } label: { Label("Open in New Window", systemImage: "macwindow.on.rectangle") }
            Button { show(.logs, of: container) } label: { Label("Show Logs", systemImage: "text.alignleft") }
            if container.isRunning {
                Button { show(.terminal, of: container) } label: { Label("Open Terminal", systemImage: "terminal") }
                Button { show(.files, of: container) } label: { Label("Browse Files", systemImage: "folder") }
            }
            Divider()
            if container.status?.state == "running" {
                Button { Task { await store.kill(container) } } label: { Label("Force Stop", systemImage: "bolt.fill") }
            }
            if let project = container.project {
                Button {
                    appModel.navigator.area = .stacks
                    appModel.navigator.stackSelection = project
                } label: {
                    Label("Show in Stacks", systemImage: Area.stacks.systemImage)
                }
            }
            Divider()
            Button { Task { await duplicate(container) } } label: {
                Label("Duplicate…", systemImage: "plus.square.on.square")
            }
            Button { Task { await copyRunCommand(container) } } label: {
                Label("Copy Run Command", systemImage: "terminal")
            }
            let webPorts = container.isRunning ? container.configuration.publishedPorts.filter { WebPort.isLikely($0.containerPort) } : []
            if !webPorts.isEmpty {
                Divider()
                ForEach(webPorts, id: \.self) { port in
                    Button {
                        if let url = URL(string: "http://localhost:\(port.hostPort)") { openURL(url) }
                    } label: {
                        Label("Open localhost:\(String(port.hostPort))", systemImage: "arrow.up.right")
                    }
                }
            }
            Divider()
            Button { exportFilesystem(container) } label: { Label("Export Files…", systemImage: "arrow.down.doc") }
            Button { pendingCommit = container } label: { Label("Save as Image…", systemImage: "square.stack.3d.up") }
            if container.isRunning {
                Button { Task { await reclaimSpace(container) } } label: { Label("Reclaim Disk Space", systemImage: "internaldrive") }
            }
        }
        if !selected.isEmpty {
            Divider()
            DeleteMenuButton(actionLabel(String(localized: "Delete"), selected.count) + "…") { pendingDeletion = selected }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Menu {
                Button { showRunSheet = true } label: { Label("Run Container…", systemImage: "shippingbox") }
                Button { pickComposeFile() } label: { Label("Launch Stack…", systemImage: Area.stacks.systemImage) }
                if appModel.dockerAvailability != .notInstalled {
                    Divider()
                    Button { showMigration = true } label: { Label("Migrate from Docker…", systemImage: "shippingbox.and.arrow.backward") }
                }
            } label: {
                Label("New", systemImage: "plus")
            }
            .menuIndicator(.hidden)
            .help("Run a Container or Launch a Stack")
        }
        ToolbarItem {
            Menu {
                Toggle("Show Running Only", isOn: $runningOnly)
                Divider()
                Button(role: .destructive) { confirmingPrune = true } label: {
                    Label("Delete Stopped Containers…", systemImage: "trash")
                }
                .disabled(stoppedCount == 0)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More Actions")
        }
    }

    private func show(_ tab: InspectorTab, of container: Container) {
        appModel.navigator.containerTab = tab
        selection = [container.id]
        UserDefaults.standard.set(true, forKey: "showsInspector")
    }

    private var stoppedCount: Int {
        store.containers.count { $0.status?.state != "running" }
    }

    @ViewBuilder
    private func sectionHeader(_ group: ContainerGroup) -> some View {
        if let title = group.title {
            HStack(spacing: 10) {
                Text(title)
                if let summary = groupSummary(group) {
                    Text(summary)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                groupActions(group)
            }
        }
    }

    /// Start/Stop the whole Compose group from its section header.
    @ViewBuilder
    private func groupActions(_ group: ContainerGroup) -> some View {
        if group.id != "__standalone__" {
            let settled = group.containers.filter { store.pendingTransitions[$0.id] == nil }
            let running = settled.filter { $0.status?.state == "running" }.map(\.id)
            let startable = appModel.startableIDs(of: Stack(name: group.id, containers: group.containers))
            let stopped = settled.map(\.id).filter { startable.contains($0) && !running.contains($0) }
            HStack(spacing: 0) {
                if !stopped.isEmpty {
                    Button { Task { await store.start(stopped) } } label: { groupSymbol("play.fill") }
                        .help("Start all in \(group.title ?? "this group")")
                        .accessibilityLabel("Start all in \(group.title ?? "this group")")
                }
                let stoppable = store.stoppableIDs(of: group.containers)
                if !stoppable.isEmpty {
                    Button { Task { await store.stop(stoppable) } } label: { groupSymbol("stop.fill") }
                        .help("Stop all in \(group.title ?? "this group")")
                        .accessibilityLabel("Stop all in \(group.title ?? "this group")")
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
    }

    /// Large enough to hit, and in line with the buttons of the rows below.
    private func groupSymbol(_ name: String) -> some View {
        Image(systemName: name).frame(width: 28, height: 22).contentShape(.rect).offset(x: 5)
    }

    private func actionLabel(_ verb: String, _ count: Int) -> String {
        count == 1 ? verb : "\(verb) \(count)"
    }

    private func pickComposeFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = String(localized: "Choose a Compose file, such as compose.yaml")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            launchProject = try ComposeProject.load(from: url)
        } catch {
            store.issue = .plain(title: String(localized: "Couldn’t Read the Compose File"), reason: error.localizedDescription)
        }
    }

    private func duplicate(_ container: Container) async {
        let imageConfig = await store.imageDefaults(for: container)
        var notes: [String] = []
        var configuration = RunConfiguration(
            duplicating: container,
            imageConfig: imageConfig,
            existingIDs: Set(store.containers.map(\.id)),
            notes: &notes
        )
        configuration.image = ImageName.short(configuration.image)
        duplication = DuplicationPayload(configuration: configuration, notes: notes)
    }

    private func copyRunCommand(_ container: Container) async {
        let imageConfig = await store.imageDefaults(for: container)
        let command = RunCommandFormatter.command(for: container, imageConfig: imageConfig)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    private func reclaimSpace(_ container: Container) async {
        await appModel.track(String(localized: "Reclaiming space…"), failure: String(localized: "Couldn’t Reclaim Disk Space")) {
            try await store.reclaimSpace(container)
        }
    }

    private func exportFilesystem(_ container: Container) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(container.id).tar"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await appModel.track(String(localized: "Exporting \(container.id)…"), failure: String(localized: "Couldn’t Export the Files"), revealing: url) {
                try await store.export(container, to: url)
            }
        }
    }

    private var deletionBinding: Binding<Bool> {
        Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
    }

}

struct ContainerRow: View {
    let container: Container
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(ContainerStatsStore.self) private var stats
    @Environment(\.openURL) private var openURL

    private func row(isRoomy: Bool) -> some View {
        HStack(spacing: 12) {
            ImageTile(reference: container.configuration.image.reference, isDimmed: !store.looksRunning(container))
            VStack(alignment: .leading, spacing: 2) {
                Text(container.nameInStack)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(container.id)
                ViewThatFits(in: .horizontal) {
                    if let ports {
                        Text(verbatim: "\(ImageName.short(container.configuration.image.reference))  ·  \(ports)")
                        Text(ports)
                    }
                    Text(ImageName.short(container.configuration.image.reference)).truncationMode(.middle)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            if isRoomy { usage.padding(.trailing, 4) }
            status
            ContainerRowActions(container: container)
        }
    }

    var body: some View {
        RoomyRow(content: row)
            .padding(.vertical, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(container.id)
            .accessibilityValue(accessibilityValue)
            .accessibilityActions {
                if container.isRunning {
                    Button("Stop") { Task { await store.stop(container) } }
                    if let address = container.webAddress { Button("Open in Browser") { openURL(address) } }
                } else {
                    Button("Start") { Task { await store.start(container) } }
                }
            }
    }

    private var status: some View {
        ContainerStateBadge(container: container)
            .frame(width: 104, alignment: .leading)
    }

    private var usage: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(liveStats ?? "")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(uptime ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(width: 130, alignment: .trailing)
    }

    private var accessibilityValue: String {
        let state = ContainerStateBadge.state(of: container, appModel: appModel, transition: store.pendingTransitions[container.id])
        var parts = [state.text, ImageName.short(container.configuration.image.reference)]
        if let ports { parts.append(ports) }
        if let liveStats { parts.append(liveStats) }
        return parts.joined(separator: ", ")
    }

    /// Where the container is reached on this Mac: what people look for most often.
    private var ports: String? {
        let ports = container.configuration.publishedPorts.map(\.hostPort)
        guard let first = ports.first else { return nil }
        let shown = ports.prefix(2).map(String.init).joined(separator: ", ") + (ports.count > 2 ? "…" : "")
        return ports.count == 1 ? String(localized: "Port \(String(first))") : String(localized: "Ports \(shown)")
    }

    private var uptime: String? {
        guard store.looksRunning(container), let started = container.status?.startedDate else { return nil }
        return DateText.uptime(since: started).map { String(localized: "Up \($0)") }
    }

    private var liveStats: String? {
        guard store.looksRunning(container), let cpu = stats.cpu(for: container.id) else { return nil }
        let cpuText = CPUText.whole(cpu)
        guard let mem = stats.memory(for: container.id) else { return cpuText }
        return "\(cpuText) · \(ByteCountFormatStyle(style: .memory).format(Int64(mem)))"
    }
}

/// What people do most with a container, without opening a menu: open it in the browser, start it, stop it.
struct ContainerRowActions: View {
    let container: Container
    @Environment(ContainerStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            if store.looksRunning(container), let address = container.webAddress {
                Button { openURL(address) } label: { Image(systemName: "safari") }
                    .help("Open \(address.host() ?? ""):\(String(address.port ?? 80)) in Your Browser")
                    .accessibilityLabel("Open in Browser")
            }
            Group {
                if store.looksRunning(container) {
                    Button { Task { await store.stop(container) } } label: { Image(systemName: "stop.fill") }
                        .help("Stop")
                        .accessibilityLabel("Stop")
                } else {
                    Button { Task { await store.start(container) } } label: { Image(systemName: "play.fill") }
                        .help("Start")
                        .accessibilityLabel("Start")
                }
            }
            .frame(width: 16)
            .disabled(store.pendingTransitions[container.id] != nil)
        }
        .buttonStyle(.borderless)
        .frame(width: 44, alignment: .trailing)
    }
}

/// Which ports are worth opening in a browser. Databases and queues speak protocols it doesn’t know.
nonisolated enum WebPort {
    private static let others: Set<Int> = [
        22, 25, 53, 465, 587, 1025, 1433, 1521, 3306, 4222, 5432, 5672, 6379, 6380, 9042, 9092, 11211, 26257, 27017, 33060,
    ]

    static func isLikely(_ containerPort: Int) -> Bool { !others.contains(containerPort) }
}

extension Container {
    /// Where the container’s website is, if it probably has one.
    var webAddress: URL? {
        guard let port = configuration.publishedPorts.first(where: { WebPort.isLikely($0.containerPort) }) else { return nil }
        return URL(string: "http://localhost:\(port.hostPort)")
    }
}
