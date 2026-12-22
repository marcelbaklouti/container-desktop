import SwiftUI

struct NetworksListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var containerStore
    @State private var searchText = ""
    @State private var showCreate = false
    @State private var pendingDeletion: [Network] = []
    @State private var confirmingPrune = false

    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue

    private var store: NetworkStore { appModel.networks }

    private var selection: Set<String> {
        get { appModel.navigator.networkSelection }
        nonmutating set { appModel.navigator.networkSelection = newValue }
    }

    var body: some View {
        decoratedList
            .navigationTitle("Networks")
            .areaSearch(text: $searchText, prompt: "Filter networks")
            .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
            .toolbar { toolbarContent }
            .task(id: pollIntervalRaw) { await store.poll(every: (PollInterval(rawValue: pollIntervalRaw) ?? .standard).secondary) }
            .newItemCommand("New Network…") { showCreate = true }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
        .onChange(of: store.networks, initial: true) { _, items in
            guard store.hasLoaded else { return }
            let trimmed = selection.intersection(Set(items.map(\.id)))
            if trimmed != selection { selection = trimmed }
        }
        .sheet(isPresented: $showCreate) { CreateNetworkSheet(store: store) }
        .confirmationDialog(pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first?.id ?? "")”?" : "Delete \(pendingDeletion.count) networks?", isPresented: deletionBinding) {
            Button("Delete", role: .destructive) {
                let ids = pendingDeletion.map(\.id)
                let attached = Dictionary(uniqueKeysWithValues: pendingDeletion.map { ($0.id, containersAttached($0)) })
                pendingDeletion = []
                Task { await store.delete(ids, attachedContainers: attached) }
            }
        } message: {
            if pendingDeletion.contains(where: { $0.configuration.labels.keys.contains { $0.hasPrefix("com.docker.compose.") } }) {
                Text("No data is lost. A stack creates its networks again when you relaunch it.")
            } else {
                Text("No data is lost.")
            }
        }
        .confirmationDialog("Delete all unused networks?", isPresented: $confirmingPrune) {
            Button("Delete Unused Networks", role: .destructive) { Task { await store.prune() } }
        } message: {
            Text("This deletes every network that no container is attached to. No data is lost.")
        }
        .issueAlert(issueBinding) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    private func containersAttached(_ network: Network) -> [String] {
        UsageIndex.containersAttached(network.configuration.name, in: containerStore.containers).map(\.id)
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).networkSelection) {
            ForEach(filteredNetworks) { network in
                NetworkRow(network: network, memberCount: containersAttached(network).count)
                    .tag(network.id)
                    .swipeActions(edge: .trailing) { deleteButton(network) }
            }
        }
        .showsSelection(selection, hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection.isEmpty) { networkMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            networkMenu(ids)
        }
        .onDeleteCommand {
            let selected = store.networks.filter { selection.contains($0.id) && !$0.isBuiltin }
            if !selected.isEmpty { askToDelete(selected) }
        }
        .listAnimation(store.networks, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button { showCreate = true } label: { Label("Create Network", systemImage: "plus") }
                .help("Create Network…")
        }
        ToolbarItem {
            Menu {
                Button(role: .destructive) { confirmingPrune = true } label: { Label("Delete Unused Networks…", systemImage: "trash") }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .help("More Actions")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if selection.count == 1, let id = selection.first, let selected = store.networks.first(where: { $0.id == id }) {
            VStack(spacing: 0) {
                DetailHeader(title: selected.configuration.name, subtitle: selected.isBuiltin ? String(localized: "Built-in") : "") {
                    SymbolTile("network", color: .blue, size: 56)
                } status: {
                } actions: {
                    if !selected.isBuiltin {
                        Button(role: .destructive) { askToDelete([selected]) } label: { Label("Delete…", systemImage: "trash") }
                    }
                }
                NetworkDetailView(network: selected)
            }
        } else if selection.count > 1 {
            ContentUnavailableView("\(selection.count) Selected", systemImage: "network", description: Text("Select a single network to inspect it."))
        }
    }

    @ViewBuilder
    private func deleteButton(_ network: Network) -> some View {
        if !network.isBuiltin {
            Button(role: .destructive) { askToDelete([network]) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private func networkMenu(_ ids: Set<String>) -> some View {
        let deletable = store.networks.filter { ids.contains($0.id) && !$0.isBuiltin }
        if !deletable.isEmpty {
            DeleteMenuButton(deletable.count == 1 ? String(localized: "Delete…") : String(localized: "Delete \(deletable.count)…")) { askToDelete(deletable) }
        }
    }

    private var filteredNetworks: [Network] {
        store.networks.filter { searchText.isEmpty || $0.configuration.name.localizedCaseInsensitiveContains(searchText) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.networks.isEmpty {
            EmptyStateGuide(
                icon: "network",
                title: "No Networks",
                message: "A network lets containers find and talk to each other by name. Put related containers on the same one to connect them.",
                primaryLabel: "Create a Network",
                primaryAction: { showCreate = true },
                shortcuts: [
                    KeyboardHint(label: "Create a network", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if filteredNetworks.isEmpty, !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    /// One that is in use can't go, so say that instead of asking.
    private func askToDelete(_ items: [Network]) {
        if items.count == 1, let item = items.first, case let users = containersAttached(item), !users.isEmpty {
            store.issue = .networkInUse(item.configuration.name, attachedTo: users)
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

struct NetworkRow: View {
    let network: Network
    let memberCount: Int

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile("network", color: .blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(network.configuration.name).font(.headline)
                Text(members)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if network.isBuiltin { TagLabel("Built-in") }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(network.configuration.name)
        .accessibilityValue(network.isBuiltin ? String(localized: "\(members), built-in") : members)
    }

    private var members: String {
        switch memberCount {
        case 0: String(localized: "No containers")
        case 1: String(localized: "1 container")
        default: String(localized: "\(memberCount) containers")
        }
    }
}

struct NetworkDetailView: View {
    let network: Network
    @Environment(ContainerStore.self) private var containerStore

    var body: some View {
        Form {
            Section("Containers") {
                let members = UsageIndex.containersAttached(network.configuration.name, in: containerStore.containers)
                if members.isEmpty {
                    Text("No containers").foregroundStyle(.secondary)
                } else {
                    ForEach(members) { ContainerLink(container: $0) }
                }
            }
            Section {
                DateRow("Created", network.configuration.creationDate)
                LabeledContent("Internet access", value: network.configuration.mode == "hostOnly" ? String(localized: "No, private") : String(localized: "Yes"))
            }
            if let status = network.status {
                Section("Addressing") {
                    if let subnet = status.ipv4Subnet { LabeledContent("IPv4 subnet", value: subnet) }
                    if let gateway = status.ipv4Gateway { LabeledContent("IPv4 gateway", value: gateway) }
                    if let v6 = status.ipv6Subnet { LabeledContent("IPv6 subnet", value: v6) }
                }
            }
            if !network.configuration.labels.isEmpty {
                Section("Labels") {
                    ForEach(network.configuration.labels.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                        LabeledContent(key, value: value)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }
}

struct CreateNetworkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let store: NetworkStore

    @State private var name = ""
    @State private var subnet = ""
    @State private var subnetV6 = ""
    @State private var internalOnly = false
    @State private var isCreating = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text("Create Network")) {
            Form {
                Section {
                    NameField(name: $name, prompt: Text("my-network"), problem: problem)
                    TextField("Subnet", text: $subnet, prompt: Text("Chosen for you"))
                    TextField("IPv6 subnet", text: $subnetV6, prompt: Text("Chosen for you"))
                    Toggle(isOn: $internalOnly) {
                        Text("Private")
                        Text("Containers reach each other and this Mac, but not the internet")
                    }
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
        .frame(width: 440, height: 380)
        .interactiveDismissDisabled(isCreating)
    }

    private var problem: String? { ItemName.network.problem(with: name, existing: isCreating ? [] : Set(store.networks.map(\.id))) }

    private func create() async {
        isCreating = true
        error = nil
        do {
            try await store.create(name: name, subnet: subnet, subnetV6: subnetV6, internalOnly: internalOnly)
            dismiss()
            appModel.navigator.networkSelection = [name]
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isCreating = false
        }
    }
}
