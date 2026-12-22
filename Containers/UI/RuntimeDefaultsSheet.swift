import SwiftUI

struct RuntimeDefaultsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel

    @State private var store = RuntimeDefaultsStore()
    @State private var original: Draft?
    @State private var draft = Draft()
    @State private var isSaving = false

    private struct Draft: Equatable {
        var cpus = ""
        var memory = ""
        var buildCPUs = ""
        var buildMemory = ""
        var rosetta = true
        var registry = ""
        var domain = ""
        var subnet = ""
        var subnetV6 = ""

        init() {}

        init(_ properties: RuntimeProperties) {
            cpus = properties.container?.cpus.map(String.init) ?? ""
            memory = properties.container?.memory ?? ""
            buildCPUs = properties.build?.cpus.map(String.init) ?? ""
            buildMemory = properties.build?.memory ?? ""
            rosetta = properties.build?.rosetta ?? true
            registry = properties.registry?.domain ?? ""
            domain = properties.dns?.domain ?? ""
            subnet = properties.network?.subnet ?? ""
            subnetV6 = properties.network?.subnetv6 ?? ""
        }
    }

    var body: some View {
        TitledSheet(Text("Defaults")) {
            Form {
                Section("New Containers") {
                    CPUPicker(selection: $draft.cpus)
                    MemoryPicker(selection: $draft.memory)
                }
                Section("Image Builds") {
                    CPUPicker(selection: $draft.buildCPUs)
                    MemoryPicker(selection: $draft.buildMemory)
                    Toggle("Use Rosetta for Intel builds", isOn: $draft.rosetta)
                }
                Section {
                    TextField("Default registry", text: $draft.registry, prompt: Text(verbatim: "docker.io"))
                    TextField("Local domain", text: $draft.domain, prompt: Text("optional, e.g. test"))
                    TextField("IPv4 subnet", text: $draft.subnet, prompt: Text("optional, e.g. 192.168.100.0/24"))
                    TextField("IPv6 subnet", text: $draft.subnetV6, prompt: Text("optional, e.g. fd00:abcd::/64"))
                } header: {
                    Text("Network")
                } footer: {
                    Text("Saved in ~/.config/container/config.toml, so the command line uses the same defaults. The container system restarts to apply them, and running containers are started again afterward.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .errorBar(store.errorMessage)
            .disabled(original == nil || isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Save and Restart", while: "Restarting…", isWorking: isSaving) { Task { await save() } }
                        .disabled(original == nil || original == draft || isSaving)
                }
            }
        }
        .frame(width: 540, height: 500)
        .interactiveDismissDisabled(isSaving)
        .task {
            await store.load()
            if let properties = store.properties {
                draft = Draft(properties)
                original = draft
            }
        }
    }

    private func save() async {
        guard let original else { return }
        isSaving = true
        defer { isSaving = false }
        let draft = draft
        let saved = await store.save { file in
            func text(_ path: KeyPath<Draft, String>, _ key: String, _ section: String, number: Bool = false) {
                guard draft[keyPath: path] != original[keyPath: path] else { return }
                let value = draft[keyPath: path].trimmingCharacters(in: .whitespaces)
                let converted: RuntimeConfigFile.Value? = value.isEmpty ? nil : number ? Int(value).map { .number($0) } : .text(value)
                file.set(key, in: section, to: converted)
            }
            text(\.cpus, "cpus", "container", number: true)
            text(\.memory, "memory", "container")
            text(\.buildCPUs, "cpus", "build", number: true)
            text(\.buildMemory, "memory", "build")
            if draft.rosetta != original.rosetta { file.set("rosetta", in: "build", to: .flag(draft.rosetta)) }
            text(\.registry, "domain", "registry")
            text(\.domain, "domain", "dns")
            text(\.subnet, "subnet", "network")
            text(\.subnetV6, "subnetv6", "network")
        }
        guard saved else { return }
        await appModel.restartSystem()
        dismiss()
    }
}
