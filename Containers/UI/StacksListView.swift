import SwiftUI
import AppKit

struct StacksListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(ContainerStatsStore.self) private var stats
    @State private var searchText = ""
    @State private var launchProject: ComposeProject?
    @State private var pendingDeletion: Stack?

    private var stacks: [Stack] {
        let all = Stack.stacks(from: store.containers)
        guard !searchText.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var selection: String? {
        get { appModel.navigator.stackSelection }
        nonmutating set { appModel.navigator.stackSelection = newValue }
    }

    var body: some View {
        decoratedList
            .navigationTitle("Stacks")
            .navigationSubtitle(overallSummary)
            .areaSearch(text: $searchText, prompt: "Filter stacks")
            .itemInspector(hasSelection: selection != nil) { inspectorContent }
            .toolbar { toolbarContent }
            .onChange(of: store.containers, initial: true) { _, containers in
                if store.hasLoaded, let selection, !Stack.stacks(from: containers).contains(where: { $0.id == selection }) {
                    self.selection = nil
                }
            }
            .newItemCommand("Launch Stack…") { pickComposeFile() }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
            .onChange(of: appModel.navigator.wantsComposeFile, initial: true) { _, wanted in
                guard wanted else { return }
                appModel.navigator.wantsComposeFile = false
                // The panel runs modally, so it opens once the area is on screen.
                Task { pickComposeFile() }
            }
            .sheet(item: $launchProject) { project in
                ComposeLaunchSheet(project: project)
            }
            .confirmationDialog(
                "Delete the “\(pendingDeletion?.name ?? "")” stack?",
                isPresented: deletionBinding
            ) {
                Button("Delete Stack", role: .destructive) { deletePending(includingVolumes: false) }
                Button("Delete Stack and Volumes", role: .destructive) { deletePending(includingVolumes: true) }
            } message: {
                Text("This stops and deletes all its containers and networks. Its volumes keep their data unless you delete them too.")
            }
    }

    private func deletePending(includingVolumes: Bool) {
        guard let stack = pendingDeletion else { return }
        pendingDeletion = nil
        Task { await store.deleteStack(stack, includingVolumes: includingVolumes) }
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).stackSelection) {
            ForEach(stacks) { stack in
                StackRow(stack: stack)
                    .tag(stack.id)
            }
        }
        .showsSelection(selection.map { [$0] } ?? [], hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection == nil) {
            if let stack = stacks.first(where: { $0.id == selection }) { stackMenu(stack) }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let name = ids.first, let stack = stacks.first(where: { $0.id == name }) {
                stackMenu(stack)
            }
        }
        .onDeleteCommand {
            if let selection, let stack = stacks.first(where: { $0.id == selection }) {
                pendingDeletion = stack
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { ["yml", "yaml"].contains($0.pathExtension.lowercased()) }) else { return false }
            openCompose(url)
            return true
        }
        .listAnimation(store.containers, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
    }

    @ViewBuilder
    private func stackMenu(_ stack: Stack) -> some View {
        let settled = stack.containers.filter { store.pendingTransitions[$0.id] == nil }
        let running = settled.filter { $0.status?.state == "running" }.map(\.id)
        let startable = appModel.startableIDs(of: stack)
        let stopped = settled.map(\.id).filter { startable.contains($0) && !running.contains($0) }
        if !stopped.isEmpty {
            Button { Task { await store.start(stopped) } } label: { Label("Start All", systemImage: "play.fill") }
        }
        let stoppable = store.stoppableIDs(of: stack.containers)
        if !stoppable.isEmpty {
            Button { Task { await store.stop(stoppable) } } label: { Label("Stop All", systemImage: "stop.fill") }
        }
        if !running.isEmpty {
            Button { Task { await store.restart(running) } } label: { Label("Restart All", systemImage: "arrow.clockwise") }
        }
        Divider()
        if stack.configFile != nil {
            Button { relaunch(stack) } label: { Label("Relaunch Stack…", systemImage: "arrow.triangle.2.circlepath") }
            Button { openComposeFile(stack) } label: { Label("Show Compose File in Finder", systemImage: "doc.text.magnifyingglass") }
        }
        Button {
            appModel.navigator.area = .containers
            appModel.navigator.containerSelection = Set(stack.memberIDs)
        } label: {
            Label("Show in Containers", systemImage: "shippingbox")
        }
        Divider()
        DeleteMenuButton(String(localized: "Delete Stack…")) { pendingDeletion = stack }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button {
                pickComposeFile()
            } label: {
                Label("Launch Stack", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .help("Launch a Stack from a Compose File…")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if let selection, let stack = stacks.first(where: { $0.id == selection }) {
            StackInspector(stack: stack, onDelete: { pendingDeletion = stack }, onRelaunch: { relaunch(stack) }, onOpenComposeFile: { openComposeFile(stack) })
        }
    }

    private var overallSummary: String {
        let all = Stack.stacks(from: store.containers)
        guard !all.isEmpty else { return "" }
        let services = all.reduce(0) { $0 + $1.runningCount }
        let stackWord = all.count == 1 ? String(localized: "1 stack") : String(localized: "\(all.count) stacks")
        guard services > 0 else { return stackWord }
        return services == 1 ? String(localized: "\(stackWord) · 1 service running") : String(localized: "\(stackWord) · \(services) services running")
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if stacks.isEmpty && searchText.isEmpty {
            EmptyStateGuide(
                icon: "rectangle.3.group",
                title: "No Stacks",
                message: "A stack is a whole app made of several containers, described by one Compose file. Drop a Compose file here to launch it.",
                primaryLabel: "Launch Stack…",
                primaryIcon: "plus",
                primaryAction: { pickComposeFile() },
                shortcuts: [
                    KeyboardHint(label: "Launch a Compose stack", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if stacks.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func relaunch(_ stack: Stack) {
        guard !stack.configFiles.isEmpty else { return }
        do {
            launchProject = try ComposeProject.load(from: stack.configFiles)
        } catch {
            store.issue = .plain(title: String(localized: "Couldn’t Read the Compose File"), reason: error.localizedDescription)
        }
    }

    private func openComposeFile(_ stack: Stack) {
        guard let configFile = stack.configFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting([configFile])
    }

    private func pickComposeFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = String(localized: "Choose a Compose file, such as compose.yaml")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openCompose(url)
    }

    private func openCompose(_ url: URL) {
        do {
            launchProject = try ComposeProject.load(from: url)
        } catch {
            store.issue = .plain(title: String(localized: "Couldn’t Read the Compose File"), reason: error.localizedDescription)
        }
    }

    private var deletionBinding: Binding<Bool> {
        Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
    }

}

private struct StackRow: View {
    let stack: Stack
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(ContainerStatsStore.self) private var stats

    private func row(isRoomy: Bool) -> some View {
        HStack(spacing: 12) {
            SymbolTile("rectangle.3.group", color: .indigo, isDimmed: !stack.containers.contains(where: store.looksRunning))
            VStack(alignment: .leading, spacing: 2) {
                Text(stack.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(stack.containers.compactMap(\.serviceName).joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            if isRoomy {
                Text(liveStats ?? "")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .padding(.trailing, 4)
            }
            StackStateBadge(stack: stack).frame(width: 110, alignment: .leading)
            HStack(spacing: 0) {
                if !startable.isEmpty {
                    Button { Task { await store.start(startable) } } label: { Image(systemName: "play.fill").frame(width: 24) }
                        .help(stack.runningCount == 0 ? "Start All" : "Start What’s Stopped")
                }
                if stack.containers.contains(where: store.looksRunning) {
                    Button { Task { await store.stop(store.stoppableIDs(of: stack.containers)) } } label: { Image(systemName: "stop.fill").frame(width: 24) }
                        .help("Stop All")
                }
            }
            .frame(width: 48, alignment: .trailing)
        }
    }

    var body: some View {
        RoomyRow(content: row)
            .buttonStyle(.borderless)
            .padding(.vertical, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(stack.name)
            .accessibilityValue(servicesSummary)
            .accessibilityActions {
                if !startable.isEmpty { Button("Start") { Task { await store.start(startable) } } }
                if stack.runningCount > 0 { Button("Stop") { Task { await store.stop(store.stoppableIDs(of: stack.containers)) } } }
            }
    }

    private var startable: [String] { appModel.startableIDs(of: stack) }

    private var servicesSummary: String {
        stack.totalCount == 1
            ? String(localized: "\(stack.runningCount) of 1 service running")
            : String(localized: "\(stack.runningCount) of \(stack.totalCount) services running")
    }

    private var liveStats: String? {
        let running = stack.runningIDs
        guard !running.isEmpty else { return nil }
        let memBytes = stats.totalMemory(for: running)
        guard memBytes > 0 else { return nil }
        let cpu = CPUText.whole(stats.totalCPU(for: running))
        return "\(cpu) · \(ByteCountFormatStyle(style: .memory).format(Int64(memBytes)))"
    }
}
