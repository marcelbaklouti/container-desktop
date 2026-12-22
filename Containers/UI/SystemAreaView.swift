import SwiftUI

struct SystemAreaView: View {
    @Environment(SystemController.self) private var system
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerInstaller.self) private var installer
    @State private var dnsStore = DNSStore()
    @State private var showAddDNS = false
    @State private var pendingDNSRemoval: String?
    @State private var confirmingStop = false
    @State private var confirmingRestart = false
    @State private var confirmingUpdate = false
    @State private var showCleanUp = false
    @State private var showDefaults = false
    @State private var showLogs = false

    private var busyLabel: LocalizedStringKey? {
        switch system.transition {
        case .starting: return "Starting…"
        case .stopping: return "Stopping…"
        case .restarting: return "Restarting…"
        case nil: return nil
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        WorkingButton("Restart", while: "Restarting…", isWorking: system.transition == .restarting) {
                            if appModel.runningCount > 0 { confirmingRestart = true } else { restart() }
                        }
                        Button("Stop…") { confirmingStop = true }
                    }
                    .disabled(busyLabel != nil)
                } label: {
                    HStack(spacing: 12) {
                        SymbolTile("shippingbox.fill", color: .blue, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Container System").font(.headline)
                            StatusBadge(text: busyLabel ?? "Running", tint: busyLabel == nil ? .green : .orange, isBusy: busyLabel != nil)
                        }
                    }
                }
                versionRow
                if let warning = system.versionWarning {
                    Label { Text(warning) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
            }

            Section("Storage") {
                StorageBar(usage: system.diskUsage)
                LabeledContent {
                    Button("Free Up Space…") { showCleanUp = true }
                } label: {
                    if let reclaimable = system.diskUsage?.reclaimableBytes {
                        Text(reclaimable > 0 ? "\(ByteCountFormatStyle(style: .file).format(Int64(reclaimable))) isn’t being used" : "Everything is in use")
                    } else {
                        Text("Adding up…").foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                LabeledContent {
                    Button("Edit…") { showDefaults = true }
                } label: {
                    Text("Defaults")
                    Text("CPU and memory for new containers, builds, and machines")
                }
                LabeledContent {
                    Button("Show…") { showLogs = true }
                } label: {
                    Text("System log")
                    Text("For finding out why something went wrong")
                }
            }

            Section {
                ForEach(dnsStore.domains, id: \.self) { domain in
                    HStack {
                        Text(domain)
                        Spacer()
                        RemoveButton("Delete Domain \(domain)") { pendingDNSRemoval = domain }
                    }
                }
                LabeledContent {
                    Button("Add…") { showAddDNS = true }
                } label: {
                    Text(dnsStore.domains.isEmpty ? "No domains" : "Another domain").foregroundStyle(.secondary)
                }
                if let dnsError = dnsStore.errorMessage {
                    Label(dnsError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } header: {
                Text("Local Domains")
            } footer: {
                Text("Choose a domain such as “test” when you run a container named web, and it opens at web.test on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("System")
        .task { await dnsStore.refresh() }
        .task { await installer.checkForUpdates() }
        .refreshCommand { await refresh() }
        .sheet(isPresented: $showCleanUp) { CleanUpSheet() }
        .sheet(isPresented: $showDefaults) { RuntimeDefaultsSheet() }
        .sheet(isPresented: $showLogs) { SystemLogsView() }
        .sheet(isPresented: $showAddDNS) { AddDNSDomainSheet(store: dnsStore) }
        .confirmationDialog("Delete this local domain?", isPresented: dnsRemovalBinding, presenting: pendingDNSRemoval) { domain in
            Button("Delete", role: .destructive) { Task { await dnsStore.remove(domain: domain) } }
        } message: { domain in
            Text("Containers can no longer be opened under “\(domain)”. macOS asks for your password.")
        }
        .confirmationDialog("Stop the container system?", isPresented: $confirmingStop) {
            Button("Stop", role: .destructive) { Task { await appModel.stopSystem() } }
        } message: {
            Text(appModel.runningCount == 0 ? "Nothing can run until you start it again." : "All running containers stop with it.")
        }
        .confirmationDialog("Restart the container system?", isPresented: $confirmingRestart) {
            Button("Restart") { restart() }
        } message: {
            Text("Running containers stop, and start again afterward.")
        }
        .confirmationDialog("Update container to \(installer.targetVersion)?", isPresented: $confirmingUpdate) {
            Button("Stop and Update") { Task { await appModel.updateRuntime() } }
        } message: {
            Text("The container system has to stop during the update, so running containers are stopped, and started again afterward.")
        }
    }

    /// One row for the version and its update, whatever is going on, so the sections below never move.
    private var versionRow: some View {
        LabeledContent {
            switch installer.phase {
            case let .downloading(fraction):
                ProgressView(value: fraction).frame(width: 140)
            case .checking, .verifying, .installing:
                ProgressView().controlSize(.small)
            default:
                if installer.isUpdateAvailable {
                    Button("Update…") { confirmingUpdate = true }.buttonStyle(.glassProminent)
                }
            }
        } label: {
            Text("Version \(system.status?.serverVersion ?? system.cliVersion ?? "")")
            Text(updateStatus).foregroundStyle(updateFailed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        }
    }

    private var updateFailed: Bool {
        if case .failed = installer.phase { true } else { false }
    }

    private var updateStatus: String {
        switch installer.phase {
        case let .downloading(fraction): String(localized: "Downloading… \(fraction.formatted(.percent.precision(.fractionLength(0))))")
        case let .failed(message): message
        case .checking, .verifying, .installing: installer.phaseDescription
        default:
            if installer.isUpdateAvailable {
                String(localized: "Version \(installer.targetVersion) is available")
            } else if installer.latestVersion != nil {
                String(localized: "This is the newest version")
            } else {
                String(localized: "Looking for a newer version…")
            }
        }
    }

    private var dnsRemovalBinding: Binding<Bool> {
        Binding(get: { pendingDNSRemoval != nil }, set: { if !$0 { pendingDNSRemoval = nil } })
    }

    private func refresh() async {
        await system.refresh()
        await dnsStore.refresh()
        await installer.checkForUpdates()
    }

    private func restart() {
        Task { await appModel.restartSystem() }
    }
}

/// What takes up space, as one bar like in System Settings › Storage.
private struct StorageBar: View {
    let usage: DiskUsage?

    private struct Part: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let bytes: Int?
        let color: Color
    }

    private var parts: [Part] {
        [
            Part(id: "images", title: "Images", bytes: usage?.images.sizeInBytes, color: .blue),
            Part(id: "containers", title: "Containers", bytes: usage?.containers.sizeInBytes, color: .green),
            Part(id: "volumes", title: "Volumes", bytes: usage?.volumes.sizeInBytes, color: .indigo),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Used") {
                Text(size(usage?.totalBytes)).monospacedDigit()
            }
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(parts) { part in
                        if let bytes = part.bytes, bytes > 0 {
                            Rectangle()
                                .fill(part.color.gradient)
                                .frame(width: max(4, (proxy.size.width - 4) * Double(bytes) / Double(max(usage?.totalBytes ?? 1, 1))))
                        }
                    }
                }
            }
            .frame(height: 18)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 6))
            .accessibilityHidden(true)
            HStack(spacing: 18) {
                ForEach(parts) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(part.title)
                        Text(size(part.bytes)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.callout)
        }
        .padding(.vertical, 2)
    }

    private func size(_ bytes: Int?) -> String {
        bytes.map { Int64($0).formatted(.byteCount(style: .file, spellsOutZero: false)) } ?? "–"
    }
}

struct AddDNSDomainSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: DNSStore

    @State private var domain = ""
    @State private var localhost = ""
    @State private var isWorking = false

    var body: some View {
        TitledSheet(Text("Add Local Domain")) {
            Form {
                Section {
                    TextField("Domain", text: $domain, prompt: Text("test"))
                    TextField("IP address", text: $localhost, prompt: Text("optional"))
                } footer: {
                    Text("macOS asks for your password to add the domain.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            .errorBar(store.errorMessage)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isWorking) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Add", while: "Adding…", isWorking: isWorking) {
                        Task {
                            isWorking = true
                            let added = await store.add(domain: domain, localhost: localhost)
                            isWorking = false
                            if added { dismiss() }
                        }
                    }
                    .disabled(domain.isEmpty || isWorking)
                }
            }
        }
        .frame(width: 440, height: 290)
    }
}
