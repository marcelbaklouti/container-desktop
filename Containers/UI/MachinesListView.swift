import SwiftUI

struct MachinesListView: View {
    @Environment(AppModel.self) private var appModel
    @State private var searchText = ""
    @State private var showCreate = false
    @State private var reconfiguring: Machine?
    @State private var shellMachine: Machine?
    @State private var pendingDeletion: [Machine] = []

    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue

    private var store: MachineStore { appModel.machines }

    private var selection: Set<String> {
        get { appModel.navigator.machineSelection }
        nonmutating set { appModel.navigator.machineSelection = newValue }
    }

    var body: some View {
        decoratedList
            .navigationTitle("Machines")
            .areaSearch(text: $searchText, prompt: "Filter machines")
            .itemInspector(hasSelection: !selection.isEmpty) { inspectorContent }
            .toolbar { toolbarContent }
            .task(id: pollIntervalRaw) { await store.poll(every: (PollInterval(rawValue: pollIntervalRaw) ?? .standard).secondary) }
            .newItemCommand("New Machine…") { showCreate = true }
            .refreshCommand { await store.refresh(surfacingErrors: true) }
        .onChange(of: store.machines, initial: true) { _, items in
            guard store.hasLoaded else { return }
            let trimmed = selection.intersection(Set(items.map(\.id)))
            if trimmed != selection { selection = trimmed }
        }
        .sheet(isPresented: $showCreate) { CreateMachineSheet(store: store) { selection = [$0] } }
        .sheet(item: $reconfiguring) { machine in ReconfigureMachineSheet(store: store, machine: machine) }
        .sheet(item: $shellMachine) { machine in MachineTerminalSheet(machineID: machine.id) }
        .confirmationDialog(pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first?.id ?? "")”?" : "Delete \(pendingDeletion.count) machines?", isPresented: deletionBinding) {
            Button("Delete", role: .destructive) {
                let ids = pendingDeletion.map(\.id)
                pendingDeletion = []
                Task { await store.delete(ids) }
            }
        } message: {
            Text("Everything installed and stored in \(pendingDeletion.count == 1 ? "it" : "them") is deleted for good. Your home folder on this Mac isn’t touched.")
        }
        .issueAlert(issueBinding) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    private var decoratedList: some View {
        List(selection: Bindable(appModel.navigator).machineSelection) {
            ForEach(filteredMachines) { machine in
                MachineRow(machine: machine, state: state(of: machine))
                    .tag(machine.id)
            }
        }
        .showsSelection(selection, hasLoaded: store.hasLoaded)
        .itemMenu(isEmpty: selection.isEmpty) { machineMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            machineMenu(ids)
        }
        .onDeleteCommand {
            let selected = store.machines.filter { selection.contains($0.id) }
            if !selected.isEmpty { pendingDeletion = selected }
        }
        .listAnimation(store.machines, hasLoaded: store.hasLoaded)
        .overlay { emptyState }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button { showCreate = true } label: { Label("Create Machine", systemImage: "plus") }
                .help("Create Machine…")
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if selection.count == 1, let id = selection.first, let selected = store.machines.first(where: { $0.id == id }) {
            VStack(spacing: 0) {
                DetailHeader(title: selected.id, subtitle: selected.ipAddress ?? "") {
                    SymbolTile("server.rack", color: .gray, size: 56)
                } status: {
                    state(of: selected).badge
                } actions: {
                    Button { shellMachine = selected } label: { Label("Open Shell", systemImage: "terminal") }
                    Button { reconfiguring = selected } label: { Label("Edit…", systemImage: "gearshape") }
                    Button { Task { selected.isRunning ? await store.stop(selected) : await store.start(selected) } } label: {
                        ZStack {
                            Label("Start", systemImage: "play.fill").opacity(selected.isRunning ? 0 : 1).accessibilityHidden(selected.isRunning)
                            Label("Stop", systemImage: "stop.fill").opacity(selected.isRunning ? 1 : 0).accessibilityHidden(!selected.isRunning)
                        }
                    }
                    .disabled(state(of: selected).isBusy)
                }
                MachineDetailView(machine: selected, store: store)
                    .id(selected.id)
            }
        } else if selection.count > 1 {
            ContentUnavailableView("\(selection.count) Selected", systemImage: "server.rack", description: Text("Select a single machine to inspect it."))
        }
    }

    @ViewBuilder
    private func machineMenu(_ ids: Set<String>) -> some View {
        let selected = store.machines.filter { ids.contains($0.id) }
        if selected.count == 1, let machine = selected.first {
            Button { shellMachine = machine } label: { Label("Open Shell", systemImage: "terminal") }
            if !machine.isDefault {
                Button { Task { await store.setDefault(machine) } } label: { Label("Set as Default", systemImage: "checkmark.circle") }
            }
            Button { reconfiguring = machine } label: { Label("Edit…", systemImage: "gearshape") }
        }
        let stopped = selected.filter { !$0.isRunning && !store.pendingStarts.contains($0.id) }
        if !stopped.isEmpty {
            Button {
                Task { for machine in stopped { await store.start(machine) } }
            } label: { Label(stopped.count == 1 ? "Start" : "Start \(stopped.count)", systemImage: "play.fill") }
        }
        let running = selected.filter { $0.isRunning && !store.pendingStops.contains($0.id) }
        if !running.isEmpty {
            Button {
                Task { for machine in running { await store.stop(machine) } }
            } label: { Label(running.count == 1 ? "Stop" : "Stop \(running.count)", systemImage: "stop.fill") }
        }
        if !selected.isEmpty {
            Divider()
            DeleteMenuButton(selected.count == 1 ? String(localized: "Delete…") : String(localized: "Delete \(selected.count)…")) { pendingDeletion = selected }
        }
    }

    private func state(of machine: Machine) -> MachineState {
        MachineState(status: machine.status, isStopping: store.pendingStops.contains(machine.id), isStarting: store.pendingStarts.contains(machine.id), isDeleting: store.pendingDeletions.contains(machine.id))
    }

    private var filteredMachines: [Machine] {
        store.machines.filter { searchText.isEmpty || $0.id.localizedCaseInsensitiveContains(searchText) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.machines.isEmpty {
            EmptyStateGuide(
                icon: "server.rack",
                title: "No Machines",
                message: "A machine is a full Linux system that keeps its changes, with your home folder inside. Use one for tools that only run on Linux. Containers don’t need it.",
                primaryLabel: "Create a Machine",
                primaryAction: { showCreate = true },
                shortcuts: [
                    KeyboardHint(label: "Create a machine", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if filteredMachines.isEmpty, !searchText.isEmpty {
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

struct MachineState {
    let status: String
    let isStopping: Bool
    let isStarting: Bool
    let isDeleting: Bool

    var isBusy: Bool { isDeleting || isStopping || isStarting || status == "starting" || status == "stopping" }

    var label: String {
        if isDeleting { return String(localized: "Deleting…") }
        if isStopping || status == "stopping" { return String(localized: "Stopping…") }
        if isStarting || status == "starting" { return String(localized: "Starting…") }
        switch status {
        case "running": return String(localized: "Running")
        case "stopped": return String(localized: "Stopped")
        default: return status.capitalized
        }
    }

    var badge: StatusBadge {
        StatusBadge(text: LocalizedStringKey(label), tint: isBusy ? .orange : status == "running" ? .green : .gray, isBusy: isBusy)
    }
}

struct MachineRow: View {
    let machine: Machine
    let state: MachineState

    private func row(isRoomy: Bool) -> some View {
        HStack(spacing: 12) {
            SymbolTile("server.rack", color: .gray)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(machine.id).font(.headline).lineLimit(1).truncationMode(.middle).help(machine.id)
                    if machine.isDefault { TagLabel("Default") }
                }
                Text("\(machine.cpus.formatted(.number.grouping(.never))) CPU · \(ByteCountFormatStyle(style: .memory).format(Int64(machine.memory)))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if isRoomy, let ip = machine.ipAddress {
                Text(ip).font(.caption.monospaced()).foregroundStyle(.secondary).fixedSize()
            }
            state.badge
                .frame(width: 104, alignment: .leading)
                .layoutPriority(1)
        }
    }

    var body: some View {
        RoomyRow(content: row)
            .padding(.vertical, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(machine.id)
            .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let mem = ByteCountFormatStyle(style: .memory).format(Int64(machine.memory))
        return ([state.label] + (machine.isDefault ? [String(localized: "Default")] : []) + ["\(machine.cpus) CPU", mem]).joined(separator: ", ")
    }
}

struct MachineDetailView: View {
    let machine: Machine
    let store: MachineStore
    @State private var details: MachineDetails?

    var body: some View {
        Form {
            Section {
                LabeledContent("Image") { Text(verbatim: details?.image.map { ImageName.short($0.reference) } ?? " ") }
                LabeledContent("Signs in as") { Text(verbatim: details?.userSetup?.username ?? " ") }
                LabeledContent("Home folder") { Text(verbatim: details?.homeMount.map(MachineDetails.homeAccessLabel) ?? " ") }
                LabeledContent("Default", value: machine.isDefault ? String(localized: "Yes") : String(localized: "No"))
                if let createdDate = machine.createdDate {
                    DateRow("Created", createdDate)
                }
            }
            Section("Resources") {
                LabeledContent("CPU", value: machine.cpus.formatted())
                LabeledContent("Memory") { Text(Int64(machine.memory), format: .byteCount(style: .memory)) }
                if let diskSize = machine.diskSize {
                    LabeledContent("Disk") { Text(Int64(diskSize), format: .byteCount(style: .file)) }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
        .task(id: machine) { details = await store.details(of: machine.id) }
    }
}

struct CreateMachineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: MachineStore
    let onCreate: (String) -> Void

    @State private var image = "alpine:3.22"
    @State private var name = ""
    @State private var cpus = ""
    @State private var memory = ""
    @State private var homeMount = "rw"
    @State private var setDefault = false
    @State private var run = CommandRun()

    var body: some View {
        TitledSheet(Text("Create Machine")) {
            Form {
                Section {
                    TextField("Image", text: $image, prompt: Text("alpine:3.22"))
                    NameField(name: $name, prompt: Text(verbatim: suggestedName), problem: problem)
                }
                Section("Resources") {
                    CPUPicker(selection: $cpus)
                    MemoryPicker(selection: $memory, automatic: "Half of this Mac’s")
                    Picker("Home folder", selection: $homeMount) {
                        Text("Read/write").tag("rw")
                        Text("Read-only").tag("ro")
                        Text("None").tag("none")
                    }
                }
                Section {
                    Toggle(isOn: $setDefault) {
                        Text("Set as default")
                        Text("Commands in Terminal use it when they don’t name a machine")
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(run.isRunning)
            .progressBar(run, startingTitle: "Creating the Machine…", finishedTitle: "Created")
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
                        .disabled(image.isEmpty || problem != nil || run.isRunning)
                }
            }
        }
        .frame(width: 480, height: 480)
        .interactiveDismissDisabled(run.isRunning)
    }

    private var problem: String? { ItemName.machine.problem(with: name, existing: run.isRunning ? [] : Set(store.machines.map(\.id))) }
    private var suggestedName: String { ItemName.suggestedMachineName(forImage: image, existing: Set(store.machines.map(\.id))) }

    private func create() async {
        if name.isEmpty { name = suggestedName }
        let arguments = MachineStore.createArguments(image: image, name: name, cpus: cpus, memory: memory, homeMount: homeMount, setDefault: setDefault)
        let succeeded = await run.run(arguments)
        await store.refresh()
        if succeeded {
            onCreate(name)
            dismiss()
        }
    }
}

struct ReconfigureMachineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: MachineStore
    let machine: Machine

    @State private var cpus: String
    @State private var memory: String
    @State private var homeMount = ""
    @State private var savedHomeMount = ""
    @State private var isSaving = false
    @State private var error: String?

    init(store: MachineStore, machine: Machine) {
        self.store = store
        self.machine = machine
        _cpus = State(initialValue: String(machine.cpus))
        _memory = State(initialValue: MemoryText.compact(machine.memory))
    }

    private var newCPUs: String { cpus == String(machine.cpus) ? "" : cpus }
    private var newMemory: String { memory == MemoryText.compact(machine.memory) ? "" : memory }

    var body: some View {
        TitledSheet(Text("Edit \(machine.id)")) {
            Form {
                Section {
                    CPUPicker(selection: $cpus, automatic: nil)
                    MemoryPicker(selection: $memory, automatic: nil)
                    Picker("Home folder", selection: $homeMount) {
                        if homeMount.isEmpty { Text(verbatim: " ").tag("") }
                        Text("Read/write").tag("rw")
                        Text("Read-only").tag("ro")
                        Text("None").tag("none")
                    }
                } footer: {
                    Text(machine.isRunning ? "Changes apply once you stop and start the machine." : "Changes apply when the machine starts.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(isSaving)
            .task {
                savedHomeMount = await store.details(of: machine.id)?.homeMount ?? ""
                if homeMount.isEmpty { homeMount = savedHomeMount }
            }
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Save", while: "Saving…", isWorking: isSaving) { Task { await save() } }
                        .disabled(isSaving || (newCPUs.isEmpty && newMemory.isEmpty && homeMount == savedHomeMount))
                }
            }
        }
        .frame(width: 460, height: 360)
        .interactiveDismissDisabled(isSaving)
    }

    private func save() async {
        isSaving = true
        error = nil
        do {
            try await store.reconfigure(machine, cpus: newCPUs, memory: newMemory, homeMount: homeMount == savedHomeMount ? "" : homeMount)
            dismiss()
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isSaving = false
        }
    }
}
