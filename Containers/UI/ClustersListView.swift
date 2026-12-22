import SwiftUI
import AppKit

struct ClustersListView: View {
    @Environment(AppModel.self) private var appModel
    @State private var showCreate = false
    @State private var pendingDeletion: [KubernetesCluster] = []

    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue

    private var store: ClusterStore { appModel.clusters }

    private var selection: Set<String> {
        get { appModel.navigator.clusterSelection }
        nonmutating set { appModel.navigator.clusterSelection = newValue }
    }

    var body: some View {
        List(store.clusters, selection: Bindable(appModel.navigator).clusterSelection) { cluster in
            ClusterRow(cluster: cluster, isDeleting: store.deleting.contains(cluster.id))
        }
        .itemMenu(isEmpty: selection.isEmpty) { menu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in menu(ids) }
        .onDeleteCommand { pendingDeletion = clusters(selection) }
        .listAnimation(store.clusters, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
        .navigationTitle("Kubernetes")
        .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
        .toolbar { toolbarContent }
        .task(id: pollIntervalRaw) { await store.poll(every: (PollInterval(rawValue: pollIntervalRaw) ?? .standard).secondary) }
        .newItemCommand("New Cluster…") { if !store.isUnsupported { showCreate = true } }
        .refreshCommand { await store.refresh(surfacingErrors: true) }
        .onChange(of: store.clusters, initial: true) { _, items in
            guard store.hasLoaded else { return }
            let trimmed = selection.intersection(Set(items.map(\.id)))
            if trimmed != selection { selection = trimmed }
        }
        .sheet(isPresented: $showCreate) { CreateClusterSheet(store: store) }
        .confirmationDialog(
            pendingDeletion.count == 1 ? "Delete the “\(pendingDeletion.first?.id ?? "")” cluster?" : "Delete \(pendingDeletion.count) clusters?",
            isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
        ) {
            Button("Delete", role: .destructive) {
                let names = pendingDeletion.map(\.configuration.name)
                pendingDeletion = []
                Task { await store.delete(names) }
            }
        } message: {
            Text("This permanently deletes its nodes and everything deployed to them, and removes it from your kubectl configuration.")
        }
        .issueAlert(Binding(get: { store.issue }, set: { store.issue = $0 })) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    private func clusters(_ ids: Set<String>) -> [KubernetesCluster] {
        store.clusters.filter { ids.contains($0.id) }
    }

    @ViewBuilder
    private func menu(_ ids: Set<String>) -> some View {
        let selected = clusters(ids)
        if selected.count == 1, let cluster = selected.first {
            Button { copy(cluster.kubectlCommand) } label: { Label("Copy kubectl Command", systemImage: "doc.on.doc") }
            if cluster.isRunning {
                Button { Task { await store.writeKubeconfig(for: cluster) } } label: { Label("Update kubectl Configuration", systemImage: "key") }
            }
            Divider()
        }
        if !selected.isEmpty {
            DeleteMenuButton(selected.count == 1 ? String(localized: "Delete…") : String(localized: "Delete \(selected.count)…")) { pendingDeletion = selected }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button { showCreate = true } label: { Label("Create Cluster", systemImage: "plus") }
                .help("Create Cluster…")
                .disabled(store.isUnsupported)
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if let cluster = clusters(selection).first, selection.count == 1 {
            VStack(spacing: 0) {
                DetailHeader(title: cluster.configuration.name, subtitle: "Kubernetes \(cluster.configuration.kubernetesVersion)") {
                    SymbolTile(Area.kubernetes.systemImage, color: .blue, size: 56)
                } status: {
                    ClusterStateBadge(state: cluster.status.state)
                } actions: {
                    Button { copy(cluster.kubectlCommand) } label: { Label("Copy kubectl Command", systemImage: "doc.on.doc") }
                    Button(role: .destructive) { pendingDeletion = [cluster] } label: { Label("Delete…", systemImage: "trash") }
                }
                ClusterDetailView(cluster: cluster)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.isUnsupported {
            ContentUnavailableView(
                "Needs a Newer Runtime", systemImage: Area.kubernetes.systemImage,
                description: Text("Kubernetes clusters need container 1.8 or later. You can update it in System.")
            )
        } else if store.clusters.isEmpty {
            EmptyStateGuide(
                icon: Area.kubernetes.systemImage,
                title: "No Clusters",
                message: "Run a real Kubernetes cluster on your Mac to try deployments before they reach production. It’s added to kubectl for you.",
                primaryLabel: "Create a Cluster",
                primaryAction: { showCreate = true },
                shortcuts: [
                    KeyboardHint(label: "Create a cluster", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                ]
            )
        }
    }
}

private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

private struct ClusterRow: View {
    let cluster: KubernetesCluster
    let isDeleting: Bool

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(Area.kubernetes.systemImage, color: .blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(cluster.configuration.name).font(.headline)
                Text(cluster.configuration.nodes.count == 1 ? "Kubernetes \(cluster.configuration.kubernetesVersion) · 1 node" : "Kubernetes \(cluster.configuration.kubernetesVersion) · \(cluster.configuration.nodes.count) nodes")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            ClusterStateBadge(state: cluster.status.state, isDeleting: isDeleting)
                .frame(width: 104, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct ClusterStateBadge: View {
    let state: String
    var isDeleting = false

    var body: some View { badge }

    private var badge: StatusBadge {
        switch state {
        case _ where isDeleting: StatusBadge(text: "Deleting…", tint: .orange, isBusy: true)
        case "running": StatusBadge(text: "Running", tint: .green)
        case "degraded": StatusBadge(text: "Partly Running", tint: .orange)
        default: StatusBadge(text: "Stopped", tint: .gray)
        }
    }
}

private struct ClusterDetailView: View {
    let cluster: KubernetesCluster

    var body: some View {
        Form {
            Section {
                if let created = cluster.configuration.creationDate {
                    DateRow("Created", created)
                }
                LabeledContent("Uses local images", value: cluster.configuration.sharedImageStore == true ? String(localized: "Yes") : String(localized: "No"))
            } footer: {
                if !cluster.isRunning {
                    Text("A stopped cluster can’t be started again. Delete it and create a new one.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section("kubectl") {
                HStack {
                    Text(cluster.kubectlCommand).font(.callout.monospaced()).textSelection(.enabled)
                    Spacer()
                    Button { copy(cluster.kubectlCommand) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .help("Copy Command")
                        .accessibilityLabel("Copy Command")
                }
            }
            Section("Nodes") {
                ForEach(cluster.configuration.nodes, id: \.name) { node in
                    let status = cluster.status.nodes.first { $0.name == node.name }
                    LabeledContent {
                        ClusterStateBadge(state: status?.status ?? "stopped")
                    } label: {
                        Text(node.name)
                        Text(([node.roles.joined(separator: ", ")] + (status?.addresses ?? [])).joined(separator: " · "))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }
}

private struct CreateClusterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: ClusterStore

    @State private var options = ClusterOptions()
    @State private var run = CommandRun()

    var body: some View {
        TitledSheet(Text("Create Cluster")) {
            Form {
                Section {
                    NameField(name: $options.name, prompt: Text(verbatim: "cluster-dev"), problem: ItemName.item.problem(with: options.name, existing: run.isRunning ? [] : Set(store.clusters.map(\.id))))
                    Stepper("Worker nodes: \(options.workers)", value: $options.workers, in: 0...8)
                    CPUPicker(title: "CPU per node", selection: $options.cpus)
                    MemoryPicker(title: "Memory per node", selection: $options.memory)
                    TextField("Node image", text: $options.nodeImage, prompt: Text("optional, e.g. kindest/node:v1.34.11"))
                } footer: {
                    Text("Creating a cluster adds it to ~/.kube/config. The first one downloads the Kubernetes node image.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Use images from this Mac", isOn: $options.sharesImages)
                } footer: {
                    Text("Pods can run images you built or downloaded here without a registry. Anything with root on a node can then read all of your local images.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(run.isRunning)
            .progressBar(run, startingTitle: "Creating the Cluster…", finishedTitle: "Created")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if run.isRunning {
                        Button("Stop") { run.cancel() }
                    } else {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await create() } }
                        .buttonStyle(.glassProminent)
                        .disabled(!options.isValid || store.clusters.contains { $0.id == options.name } || run.isRunning)
                }
            }
        }
        .frame(width: 560, height: 520)
        .interactiveDismissDisabled(run.isRunning)
    }

    private func create() async {
        let succeeded = await run.run(options.arguments)
        await store.refresh()
        if succeeded { dismiss() }
    }
}
