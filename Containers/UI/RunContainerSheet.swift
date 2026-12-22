import SwiftUI

struct RunContainerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    let store: ContainerStore
    @State private var footnotes: [String]
    @State private var config: RunConfiguration
    @State private var advancedExpanded = false
    @State private var isRunning = false
    @State private var error: String?
    @State private var download = CommandRun()
    @State private var localImages: [String] = []
    @State private var exposedPorts: [String: [Int]] = [:]
    @State private var networks: [String] = []
    @State private var volumes: [String] = []
    @State private var takenPorts: [String: Int] = [:]
    @State private var dnsDomains: [String] = []
    @AppStorage("defaultCPUs") private var defaultCPUs = ""
    @AppStorage("defaultMemory") private var defaultMemory = ""
    @AppStorage("defaultsToMacTimeZone") private var defaultsToMacTimeZone = false
    private let isCopy: Bool

    init(store: ContainerStore, configuration: RunConfiguration = RunConfiguration(), footnotes: [String] = [], isCopy: Bool = false) {
        self.store = store
        self.isCopy = isCopy
        _footnotes = State(initialValue: footnotes)
        _config = State(initialValue: configuration)
    }

    var body: some View {
        TitledSheet(Text("Run Container")) {
            Form {
                Section {
                    HStack {
                        ImageTile(reference: config.image)
                        TextField("Image", text: $config.image, prompt: Text("nginx, postgres:17, or a docker run command"))
                        Menu("Images on This Mac", systemImage: "chevron.down") {
                            ForEach(localImages, id: \.self) { name in
                                Button(name) { config.image = name }
                            }
                        }
                        .labelStyle(.iconOnly)
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Images on This Mac")
                        .disabled(localImages.isEmpty)
                    }
                    NameField(name: $config.name, prompt: Text(verbatim: suggestedName), problem: nameProblem)
                    if let known = KnownImage.matching(config.image), config.acceptsSuggestions {
                        HStack {
                            Label("\(known.title) works best with a few settings.", systemImage: "wand.and.stars")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Fill In") { config.apply(known) }
                        }
                    } else if let ports = exposedPorts[ImageName.withDefaultTag(ImageName.short(config.image))], !ports.isEmpty, config.acceptsSuggestions {
                        HStack {
                            Label("This image listens on \(ports.count == 1 ? "port" : "ports") \(ports.map(String.init).formatted(.list(type: .and))).", systemImage: "wand.and.stars")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Fill In") { config.publish(ports) }
                        }
                    }
                }

                if !footnotes.isEmpty {
                    Section {
                        ForEach(footnotes, id: \.self) { note in
                            Label(note, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Section("Ports") {
                    ForEach($config.ports) { $port in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                TextField("On this Mac", text: $port.hostPort, prompt: Text("8080"))
                                Image(systemName: "arrow.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                                TextField("In the container", text: $port.containerPort, prompt: Text("80"))
                                    .labelsHidden()
                                RemoveButton("Remove Port") { config.ports.removeAll { $0.id == port.id } }
                            }
                            if let free = takenPorts[port.hostPort] {
                                HStack {
                                    Label {
                                        Text("Something on this Mac already uses port \(port.hostPort).")
                                    } icon: {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                    }
                                    Button("Use \(String(free))") { port.hostPort = String(free) }.buttonStyle(.link)
                                }
                                .font(.callout)
                            }
                            if port.isHalfPort { validationCaption("Fill in both ports, or remove the row.") }
                        }
                    }
                    addButton("Add Port") { config.ports.append(TextItem()) }
                }

                Section("Storage") {
                    ForEach($config.volumes) { $volume in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                TextField("Volume or folder", text: $volume.volumeSource, prompt: Text("my-data"))
                                Menu("Choose", systemImage: "folder") {
                                    Button("Folder on This Mac…") { if let path = chooseFolder() { volume.volumeSource = path } }
                                    if !volumes.isEmpty {
                                        Section("Volumes") {
                                            ForEach(volumes, id: \.self) { name in
                                                Button(name) { volume.volumeSource = name }
                                            }
                                        }
                                    }
                                }
                                .labelStyle(.iconOnly)
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                Image(systemName: "arrow.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                                TextField("Path in the container", text: $volume.volumeTarget, prompt: Text("/data"))
                                    .labelsHidden()
                                RemoveButton("Remove Volume") { config.volumes.removeAll { $0.id == volume.id } }
                            }
                            volumeNote($volume)
                        }
                    }
                    addButton("Add Volume or Folder") { config.volumes.append(TextItem()) }
                }

                Section("Environment") {
                    ForEach($config.environment) { $variable in
                        HStack {
                            TextField("Name", text: $variable.key, prompt: Text("NAME")).labelsHidden()
                            TextField("Value", text: $variable.value, prompt: Text("Value")).labelsHidden()
                            RemoveButton("Remove Variable") { config.environment.removeAll { $0.id == variable.id } }
                        }
                        if variable.key.isEmpty, !variable.value.isEmpty { validationCaption("Give this variable a name, or remove it.") }
                    }
                    addButton("Add Variable") { config.environment.append(KeyValue()) }
                }

                Section("Behavior") {
                    Toggle("Delete the container when it stops", isOn: $config.removeOnExit)
                    Picker(selection: $config.restartPolicy) {
                        Text("Never").tag(RestartPolicy.never)
                        Text("When it fails").tag(RestartPolicy.onFailure(maximumRetries: nil))
                        if case let .onFailure(retries?) = config.restartPolicy {
                            Text("When it fails, \(retries)× at most").tag(config.restartPolicy)
                        }
                        Text("Unless stopped").tag(RestartPolicy.unlessStopped)
                        Text("Always").tag(RestartPolicy.always)
                    } label: {
                        Text("Restart")
                        Text("Works while Container Desktop is open, also in the menu bar")
                    }
                    .disabled(config.removeOnExit)
                    Toggle(isOn: $config.usesMacTimeZone) {
                        Text("Use this Mac’s time zone")
                        Text("Containers use UTC otherwise, also in their logs. Works if the image knows time zones, as most do")
                    }
                    TextField("Health check", text: $config.healthCommand, prompt: Text("optional, e.g. pg_isready"))
                    if config.healthCheck != nil {
                        TextField("Check every (seconds)", value: healthInterval, format: .number)
                    }
                }

                Section("Resources and Network") {
                    CPUPicker(selection: $config.cpus)
                    MemoryPicker(selection: $config.memory)
                    Picker("Network", selection: $config.network) {
                        Text("Default").tag("")
                        ForEach(networkChoices, id: \.self) { Text($0).tag($0) }
                        Text("None").tag("none")
                    }
                    if !dnsDomains.isEmpty {
                        Picker("Local domain", selection: $config.dnsDomain) {
                            Text("None").tag("")
                            ForEach(dnsDomains, id: \.self) { domain in
                                Text(domain).tag(domain)
                            }
                        }
                    }
                }

                Section("Advanced", isExpanded: $advancedExpanded) {
                    TextField("Command", text: $config.command, prompt: Text("The image’s own"))
                    TextField("Project", text: $config.project, prompt: Text("Groups containers in the list"))
                    Toggle("Read-only file system", isOn: $config.readOnly)
                    TextField("Entrypoint", text: $config.entrypoint, prompt: Text("e.g. /bin/sh"))
                    TextField("User", text: $config.user, prompt: Text("name or uid:gid"))
                    if !config.user.isEmpty && !RunConfiguration.isValidUser(config.user) {
                        validationCaption("Use letters, numbers, or uid:gid.")
                    }
                    TextField("Working folder", text: $config.workingDirectory, prompt: Text("/app"))
                    if !config.workingDirectory.isEmpty && !config.workingDirectory.hasPrefix("/") {
                        validationCaption("Container paths start with /.")
                    }

                    ForEach($config.labels) { $label in
                        HStack {
                            TextField("Label", text: $label.key)
                            TextField("Value", text: $label.value)
                            RemoveButton("Remove Label") { config.labels.removeAll { $0.id == label.id } }
                        }
                    }
                    if config.labels.contains(where: { $0.key == Container.projectLabelKey }) {
                        validationCaption("Use the Project field above.")
                    }
                    addButton("Add Label") { config.labels.append(KeyValue()) }

                    ForEach($config.tmpfs) { $path in
                        HStack {
                            TextField("/tmp/cache", text: $path.text)
                            RemoveButton("Remove tmpfs Path") { config.tmpfs.removeAll { $0.id == path.id } }
                        }
                    }
                    addButton("Add tmpfs Path") { config.tmpfs.append(TextItem()) }

                    TextField("Other names on the network", text: $config.aliases, prompt: Text("e.g. db, cache"))
                    TextField("DNS servers", text: $config.dnsServers, prompt: Text("e.g. 1.1.1.1"))
                    ForEach($config.extraHosts) { $host in
                        HStack {
                            TextField("name=address", text: $host.text)
                            RemoveButton("Remove Host") { config.extraHosts.removeAll { $0.id == host.id } }
                        }
                    }
                    addButton("Add Host") { config.extraHosts.append(TextItem()) }

                    TextField("Shared memory", text: $config.sharedMemory, prompt: Text("e.g. 256M"))
                    ForEach($config.ulimits) { $limit in
                        HStack {
                            TextField("nofile=1024:2048", text: $limit.text)
                            RemoveButton("Remove Limit") { config.ulimits.removeAll { $0.id == limit.id } }
                        }
                    }
                    addButton("Add Limit") { config.ulimits.append(TextItem()) }
                    TextField("Added capabilities", text: $config.addedCapabilities, prompt: Text("e.g. NET_ADMIN"))
                    TextField("Dropped capabilities", text: $config.droppedCapabilities, prompt: Text("e.g. ALL"))
                    Toggle("Run an init process", isOn: $config.usesInit)

                    Picker("Platform", selection: $config.platform) {
                        Text("Apple Silicon (arm64)").tag(RunPlatform.appleSilicon)
                        Text("Intel (amd64)").tag(RunPlatform.intel)
                    }
                    if config.platform == .intel {
                        Toggle(isOn: $config.rosetta) {
                            Text("Run with Rosetta")
                            Text("Translates Intel images so they run at near-native speed")
                        }
                    }

                    Toggle(isOn: $config.forwardSSHAgent) {
                        Text("Use this Mac’s SSH keys")
                        Text("For example to clone private repositories, without copying the keys into the container")
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isRunning)
            .errorBar(error)
            .progressBar(shownDownload, startingTitle: "Connecting…", finishedTitle: "Starting the Container…")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if download.isRunning {
                        Button("Stop") { download.cancel() }
                    } else {
                        Button("Cancel") { dismiss() }.disabled(isRunning)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Run", while: "Starting…", isWorking: isRunning) {
                        Task { await run() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(config.image.isEmpty || isRunning || !config.isValid || nameProblem != nil)
                }
            }
        } accessory: {
            Button("Paste Command", systemImage: "doc.on.clipboard") { pasteCommand() }
                .help("Fill in this sheet from a docker run command on the clipboard")
                .disabled(isRunning)
        }
        .onAppear {
            if !isCopy { applyDefaults() }
            if config.hasAdvancedValues { advancedExpanded = true }
        }
        .onChange(of: config.image) { _, text in
            if DockerRunCommand.looksLikeCommand(text) { importCommand(text) }
        }
        .task { await loadChoices() }
        .task(id: config.ports) { findTakenPorts() }
        .frame(width: 600, height: 480)
        .interactiveDismissDisabled(isRunning)
    }

    /// An error of the download is shown by the error bar with everything else that can go wrong.
    private var shownDownload: CommandRun? { download.error == nil && isRunning ? download : nil }

    private var nameProblem: String? {
        ItemName.item.problem(with: config.name, existing: isRunning ? [] : Set(store.containers.map(\.id)))
    }

    private var suggestedName: String {
        config.image.isEmpty ? "" : RunConfiguration.suggestedName(forImage: config.image, existing: Set(store.containers.map(\.id)))
    }

    private var networkChoices: [String] {
        let known = networks.filter { $0 != "default" }
        return config.network.isEmpty || config.network == "none" || known.contains(config.network) ? known : known + [config.network]
    }

    private var healthInterval: Binding<Double> {
        Binding(get: { config.healthCheck?.interval ?? 30 }, set: { value in config.updateHealthCheck { $0.interval = max(value, 1) } })
    }

    private func pasteCommand() {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        if DockerRunCommand.looksLikeCommand(text) {
            importCommand(text)
        } else {
            error = String(localized: "The clipboard doesn’t hold a docker run command.")
        }
    }

    private func importCommand(_ text: String) {
        guard let (configuration, notes) = DockerRunCommand.parse(text) else { return }
        config = configuration
        footnotes = notes
        error = nil
        applyDefaults()
        if config.hasAdvancedValues { advancedExpanded = true }
    }

    private func applyDefaults() {
        if config.cpus.isEmpty { config.cpus = defaultCPUs }
        if config.memory.isEmpty { config.memory = defaultMemory }
        if defaultsToMacTimeZone, !config.environment.contains(where: { $0.key == "TZ" }) { config.usesMacTimeZone = true }
    }

    /// What to know before an existing volume is used again, since its data wins over the settings above.
    @ViewBuilder
    private func volumeNote(_ volume: Binding<TextItem>) -> some View {
        let source = volume.wrappedValue.volumeSource
        if volume.wrappedValue.isHalfVolume {
            validationCaption(source.isEmpty ? "Name a volume or choose a folder, or remove the row." : "Enter the path in the container, or remove the row.")
        } else if volumes.contains(source) {
            let user = UsageIndex.containersMounting(source, in: store.containers).first(where: \.isRunning)
            HStack(alignment: .firstTextBaseline) {
                Group {
                if let user {
                    Label("“\(user.id)” is using this volume. Only one running container can.", systemImage: "exclamationmark.triangle.fill")
                } else if config.environment.contains(where: { $0.key.localizedCaseInsensitiveContains("password") }) {
                    Label("This volume already has data. A database in it keeps its old password.", systemImage: "info.circle")
                } else {
                    Label("This volume already exists. The container uses the data in it.", systemImage: "info.circle")
                }
                }
                .foregroundStyle(.secondary)
                Button("Use “\(freeVolumeName(from: source))”") { volume.wrappedValue.volumeSource = freeVolumeName(from: source) }
                    .buttonStyle(.link)
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func freeVolumeName(from name: String) -> String {
        var number = 2
        while volumes.contains("\(name)-\(number)") { number += 1 }
        return "\(name)-\(number)"
    }

    private func validationCaption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.red)
    }

    private func addButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
        }
    }

    private func chooseFolder() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = String(localized: "Choose a folder to share with the container")
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func loadChoices() async {
        let dns = DNSStore()
        let client = ContainerCLI()
        async let images = client.localImages()
        async let foundNetworks = try? client.decode([Network].self, from: ["network", "ls", "--format", "json"])
        async let foundVolumes = try? client.decode([Volume].self, from: ["volume", "ls", "--format", "json"])
        await dns.refresh()
        dnsDomains = dns.domains
        let foundImages = await images
        localImages = foundImages.map { ImageName.short($0.configuration.name) }.sorted()
        exposedPorts = Dictionary(foundImages.map { (ImageName.withDefaultTag(ImageName.short($0.configuration.name)), $0.exposedPorts) }) { first, _ in first }
        networks = await (foundNetworks ?? []).map(\.configuration.name).sorted()
        volumes = await (foundVolumes ?? []).map(\.configuration.name).sorted()
    }

    private func findTakenPorts() {
        takenPorts = [:]
        for port in config.ports {
            guard let number = Int(port.hostPort), number > 0, !LocalPort.isFree(number) else { continue }
            takenPorts[port.hostPort] = LocalPort.next(from: number)
        }
    }

    private func run() async {
        isRunning = true
        error = nil
        defer { isRunning = false }
        config.image = config.image.trimmingCharacters(in: .whitespaces)
        // The suggestion would move on to the next free name as soon as this container exists.
        if config.name.isEmpty { config.name = suggestedName }
        let wanted = ImageName.withDefaultTag(ImageName.short(config.image))
        if !localImages.contains(where: { ImageName.withDefaultTag($0) == wanted }) {
            guard await download.pull(config.image, platform: config.platform == .intel ? .intel : .automatic) else {
                error = download.error
                return
            }
        }
        do {
            let name = try await store.run(config)
            dismiss()
            appModel.navigator.showContainer(name)
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        }
    }
}
