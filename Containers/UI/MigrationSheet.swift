import SwiftUI
import AppKit

struct MigrationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ContainerStore.self) private var containerStore
    @State private var migrator = DockerMigrator()
    @State private var selection: Set<String> = []
    @State private var hasPreselected = false
    @State private var isStartingDocker = false
    @State private var isLoading = true

    var body: some View {
        TitledSheet(Text("Migrate from Docker")) {
            ZStack {
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).transition(NearbyTransition())
                } else if migrator.isMigrating || migrator.finished {
                    progressStage.transition(NearbyTransition())
                } else {
                    selectionStage.transition(NearbyTransition())
                }
            }
            .fades(on: isLoading)
            .fades(on: migrator.isMigrating || migrator.finished)
            .toolbar { toolbarContent }
        }
        .frame(width: 560, height: 480)
        .interactiveDismissDisabled(migrator.isMigrating)
        .task {
            await loadCandidates()
            isLoading = false
        }
        .onChange(of: migrator.finished) { _, finished in
            if finished { Task { await containerStore.refresh() } }
        }
    }

    private func loadCandidates() async {
        await migrator.loadCandidates()
        guard !hasPreselected, migrator.availability == .ready else { return }
        selection = Set(migrator.candidates.filter(\.isRunning).map(\.id))
        hasPreselected = true
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if migrator.isMigrating {
                WorkingButton("Cancel", while: "Stopping…", isWorking: migrator.cancelRequested) { migrator.cancel() }.disabled(migrator.cancelRequested)
            } else if !migrator.finished {
                Button("Cancel") { dismiss() }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if migrator.finished {
                Button("Done") { dismiss() }
            } else {
                WorkingButton("Migrate", while: "Migrating…", isWorking: migrator.isMigrating) {
                    let containers = migrator.candidates.filter { selection.contains($0.id) }
                    let volumes = migrator.looseVolumes.filter { selection.contains("volume:\($0)") }
                    Task { await migrator.migrate(containers, volumes: volumes) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selection.isEmpty || migrator.isMigrating || migrator.availability != .ready)
            }
        }
    }

    @ViewBuilder
    private var selectionStage: some View {
        switch migrator.availability {
        case .notInstalled:
            ContentUnavailableView(
                "Docker Isn’t Installed",
                systemImage: "shippingbox.and.arrow.backward",
                description: Text("Migration copies containers out of a local Docker installation, and there isn’t one on this Mac.")
            )
        case .daemonStopped:
            ContentUnavailableView {
                Label("Docker Isn’t Running", systemImage: "shippingbox.and.arrow.backward")
            } description: {
                Text("Docker has to run while its containers are copied. This list appears as soon as it’s ready.")
            } actions: {
                if isStartingDocker {
                    ProgressView().controlSize(.small)
                } else if let docker = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.docker.docker") {
                    Button("Start Docker") {
                        isStartingDocker = true
                        NSWorkspace.shared.openApplication(at: docker, configuration: NSWorkspace.OpenConfiguration())
                    }
                    .buttonStyle(.glassProminent)
                }
            }
            .task {
                var checks = 0
                while !Task.isCancelled, migrator.availability == .daemonStopped {
                    checks += 1
                    // Docker usually takes seconds. After a minute, the button comes back.
                    if checks.isMultiple(of: 30) { isStartingDocker = false }
                    try? await Task.sleep(for: .seconds(2))
                    await loadCandidates()
                }
            }
        case .ready:
            if let error = migrator.loadError {
                ContentUnavailableView {
                    Label("Couldn’t Read Docker’s Containers", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await loadCandidates() } }
                }
            } else if migrator.candidates.isEmpty, migrator.looseVolumes.isEmpty {
                ContentUnavailableView(
                    "Nothing to Migrate",
                    systemImage: "shippingbox.and.arrow.backward",
                    description: Text("Docker has no containers or volumes on this Mac.")
                )
            } else {
                candidateList
            }
        }
    }

    private var candidateList: some View {
        Form {
            Section {
                Text("Copies the containers you choose with their images, settings, and volume data. Nothing is ever deleted from Docker.")
                    .foregroundStyle(.secondary)
                Toggle(isOn: Bindable(migrator).stopOriginals) {
                    Text("Stop the originals and start the copies here")
                    Text(migrator.stopOriginals
                        ? "Each one stops before its data is copied. If anything goes wrong, it runs in Docker again."
                        : "Data that changes during the copy, such as a running database, can be incomplete.")
                }
            }
            ForEach(candidateGroups, id: \.title) { group in
                Section {
                    ForEach(group.containers) { container in
                        candidateRow(container)
                    }
                } header: {
                    groupHeader(group)
                }
            }
            if !migrator.looseVolumes.isEmpty {
                Section {
                    ForEach(migrator.looseVolumes, id: \.self) { name in
                        Toggle(isOn: selectionBinding("volume:\(name)")) {
                            HStack(spacing: 10) {
                                SymbolTile("externaldrive", color: .gray)
                                Text(name).font(.headline).lineLimit(1).truncationMode(.middle).help(name)
                                Spacer()
                                Text(migrator.volumeSizes[name] ?? "").foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(RowCheckboxStyle())
                    }
                } header: {
                    Text("Volumes Without a Container")
                } footer: {
                    Text("They still hold data, for example from a stack you removed.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private struct GroupMember: Identifiable {
        let id: String
        var isSelected: Bool
    }

    /// A checkbox for the whole stack: checked when every container is selected, mixed when
    /// only some are, and one click selects or clears the entire Compose project.
    private func groupHeader(_ group: CandidateGroup) -> some View {
        let selectedCount = group.containers.count { selection.contains($0.id) }
        return HStack {
            Toggle(sources: groupBinding(group), isOn: \.isSelected) {
                Text(group.title)
            }
            .toggleStyle(.checkbox)
            Spacer()
            Text("\(selectedCount) of \(group.containers.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(nil)
                .monospacedDigit()
        }
    }

    private func groupBinding(_ group: CandidateGroup) -> Binding<[GroupMember]> {
        Binding(
            get: {
                group.containers.map { GroupMember(id: $0.id, isSelected: selection.contains($0.id)) }
            },
            set: { members in
                for member in members {
                    if member.isSelected {
                        selection.insert(member.id)
                    } else {
                        selection.remove(member.id)
                    }
                }
            }
        )
    }

    private func candidateRow(_ container: DockerContainer) -> some View {
        Toggle(isOn: selectionBinding(container.id)) {
            HStack(spacing: 10) {
                ImageTile(reference: container.config.image, isDimmed: !container.isRunning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(container.displayName).font(.headline)
                    Text(candidateDetail(container))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(candidateDetail(container))
                }
                Spacer()
                StatusBadge(
                    text: container.isRunning ? "Running" : "Stopped",
                    tint: container.isRunning ? .green : .gray
                )
            }
        }
        .toggleStyle(RowCheckboxStyle())
    }

    private func candidateDetail(_ container: DockerContainer) -> String {
        var parts = [ImageName.short(container.config.image)]
        let ports = (container.hostConfig.portBindings ?? [:]).values.compactMap { $0?.first?.hostPort.flatMap { Int($0) } }.sorted().map(String.init)
        if let first = ports.first {
            parts.append(ports.count == 1 ? String(localized: "Port \(first)") : String(localized: "Ports \(ports.joined(separator: ", "))"))
        }
        let volumes = container.namedVolumeMounts.compactMap(\.name)
        if !volumes.isEmpty {
            let described = volumes.map { name in
                migrator.volumeSizes[name].map { "\(name) (\($0))" } ?? name
            }
            parts.append(described.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    private struct CandidateGroup {
        let title: String
        let containers: [DockerContainer]
    }

    private var candidateGroups: [CandidateGroup] {
        let grouped = Dictionary(grouping: migrator.candidates) { $0.project ?? "" }
        var groups: [CandidateGroup] = []
        for project in grouped.keys.filter({ !$0.isEmpty }).sorted() {
            groups.append(CandidateGroup(title: project, containers: grouped[project] ?? []))
        }
        if let standalone = grouped[""], !standalone.isEmpty {
            groups.append(CandidateGroup(title: String(localized: "Standalone"), containers: standalone))
        }
        return groups
    }

    private func selectionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { selection.contains(id) },
            set: { included in
                if included { selection.insert(id) } else { selection.remove(id) }
            }
        )
    }

    private var progressStage: some View {
        Form {
            Section {
                ForEach(migrator.items) { item in
                    MigrationItemRow(item: item)
                }
            } header: {
                HStack {
                    Text(migrator.finished ? "Result" : "Migrating")
                    Spacer()
                    Text(progressSummary)
                        .font(.callout)
                        .textCase(nil)
                        .contentTransition(.numericText())
                }
            }
        }
        .formStyle(.grouped)
        .appAnimation(progressAnimationKey)
    }

    private var progressAnimationKey: [DockerMigrator.Phase] {
        migrator.items.map(\.phase)
    }

    private var progressSummary: String {
        let total = migrator.items.count
        if migrator.finished {
            var parts = [String(localized: "\(migrator.doneCount) migrated")]
            if migrator.failedCount > 0 { parts.append(String(localized: "\(migrator.failedCount) failed")) }
            if migrator.skippedCount > 0 { parts.append(String(localized: "\(migrator.skippedCount) skipped")) }
            return parts.joined(separator: " · ")
        }
        return String(localized: "\(migrator.doneCount) of \(total) migrated")
    }
}

private struct MigrationItemRow: View {
    let item: DockerMigrator.Item

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            if let image = item.image { ImageTile(reference: image) } else { SymbolTile("externaldrive", color: .gray) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(item.name).font(.headline)
                    Spacer(minLength: 8)
                    if let project = item.project {
                        Text(project)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ZStack { statusIcon.transition(NearbyTransition()) }
                        .frame(width: 20, height: 20)
                }
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(statusColor)
                if case let .failed(message) = item.phase {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(item.notes, id: \.self) { note in
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        switch item.phase {
        case .waiting: String(localized: "Waiting")
        case .transferringImage: String(localized: "Transferring image…")
        case let .copyingVolume(name): String(localized: "Copying volume “\(name)”…")
        case .creating: String(localized: "Creating container…")
        case .switchingOver: String(localized: "Switching over…")
        case .done: String(localized: "Migrated")
        case let .skipped(reason): reason
        case .failed: String(localized: "Failed")
        }
    }

    private var statusColor: Color {
        switch item.phase {
        case .waiting, .transferringImage, .copyingVolume, .creating, .switchingOver: .secondary
        case .done, .skipped: .secondary
        case .failed: .red
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.phase {
        case .waiting:
            Image(systemName: "circle.dotted").foregroundStyle(.tertiary)
        case .transferringImage, .copyingVolume, .creating, .switchingOver:
            ProgressView().controlSize(.small)
        case .done:
            SuccessMark()
        case .skipped:
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }
}

/// The system's checkbox lines up with the first line of its label. In a row with a tile it belongs in the middle.
private struct RowCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: configuration.$isOn) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            configuration.label
        }
        .contentShape(.rect)
        .onTapGesture { configuration.isOn.toggle() }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}
