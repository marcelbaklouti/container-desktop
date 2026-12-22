import SwiftUI

struct ComposeLaunchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @State private var project: ComposeProject
    /// What the stack consisted of when the sheet opened.
    @State private var existing: [Container] = []
    @State private var launcher = ComposeLauncher()
    @State private var options = ComposeLauncher.Options()
    @State private var showsDetails = false

    init(project: ComposeProject) {
        _project = State(initialValue: project)
    }

    var body: some View {
        TitledSheet(Text(existing.isEmpty ? "Launch Stack" : "Relaunch Stack")) {
            Form {
                header
                Section {
                    ForEach(rows) { row in
                        ComposeServiceRow(row: row, service: project.services.first { $0.name == row.id }, showLogs: logsAction(for: row))
                    }
                }
                optionsSection.disabled(launcher.isLaunching || launcher.finished)
                if !project.notices.isEmpty { noticesSection }
                detailsSection
            }
            .formStyle(.grouped)
            .appAnimation(launcher.progress.map(\.phase))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if launcher.finished {
                        if launcher.failedCount > 0 { Button("Try Again") { Task { await launch(retrying: true) } } }
                    } else {
                        WorkingButton("Cancel", while: "Stopping…", isWorking: launcher.isCancelled) {
                            if launcher.isLaunching { launcher.cancel() } else { dismiss() }
                        }
                        .disabled(launcher.isCancelled)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if launcher.finished {
                        Button("Done") { dismiss() }
                    } else {
                        WorkingButton(existing.isEmpty ? "Launch" : "Relaunch", while: "Launching…", isWorking: launcher.isLaunching) { Task { await launch() } }
                            .disabled(launcher.isLaunching || rows.isEmpty)
                    }
                }
            }
        }
        .frame(width: 560, height: 520)
        .interactiveDismissDisabled(launcher.isLaunching)
        .onAppear {
            guard existing.isEmpty else { return }
            existing = store.containers.filter { $0.project == project.name }
            let services = Set(existing.compactMap(\.serviceName))
            for service in project.services where services.contains(service.name) { project.activeProfiles.formUnion(service.profiles) }
        }
    }

    /// Containers of services that were taken out of the file since the last launch.
    private var orphans: [Container] {
        let names = Set(project.services.map(\.name))
        return existing.filter { container in container.serviceName.map { !names.contains($0) } ?? false }
    }

    private func logsAction(for row: ComposeLauncher.ServiceProgress) -> (() -> Void)? {
        guard case .failed = row.phase, let id = project.services.first(where: { $0.name == row.id })?.containerIdentifier(in: project),
              store.containers.contains(where: { $0.id == id }) else { return nil }
        return {
            appModel.navigator.showContainer(id, tab: .logs)
            dismiss()
        }
    }

    private func launch(retrying: Bool = false) async {
        await launcher.launch(project, options: options, retrying: retrying)
        await store.refresh()
        if launcher.isCancelled { dismiss() }
    }

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                SymbolTile("rectangle.3.group", color: .indigo, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(.title3.weight(.semibold))
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(summaryColor)
                        .contentTransition(.numericText())
                        .textSelection(.enabled)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private var optionsSection: some View {
        Section {
            ForEach(project.profiles, id: \.self) { profile in
                Toggle("Include the “\(profile)” profile", isOn: profileBinding(profile))
            }
            Toggle("Download newer images", isOn: $options.pullsNewerImages)
            if project.enabledServices.contains(where: { $0.build != nil }) {
                Toggle("Rebuild images", isOn: $options.rebuildsImages)
            }
            if !orphans.isEmpty {
                Toggle(isOn: Binding(get: { !options.removedContainers.isEmpty }, set: { options.removedContainers = $0 ? orphans.map(\.id) : [] })) {
                    Text(orphans.count == 1 ? "Delete 1 service that’s no longer in the file" : "Delete \(orphans.count) services that are no longer in the file")
                    Text(orphans.compactMap(\.serviceName).formatted(.list(type: .and)))
                }
            }
        } footer: {
            if !existing.isEmpty {
                Text("Replaces the containers this stack already has. Everything written inside them is lost; volumes keep their data.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var noticesSection: some View {
        Section("Works Differently Here") {
            ForEach(project.notices) { notice in
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.message).fixedSize(horizontal: false, vertical: true)
                    Text(notice.service.map { "\($0) · \(notice.setting)" } ?? notice.setting)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var detailsSection: some View {
        Section("Details", isExpanded: $showsDetails) {
            if let file = project.configFiles.first {
                LabeledContent("Compose File") {
                    Text(file.path).lineLimit(1).truncationMode(.head).textSelection(.enabled)
                }
            }
            LabeledContent("Networks", value: project.usedNetworks.map(\.name).formatted(.list(type: .and)))
            if !project.usedVolumes.isEmpty {
                LabeledContent("Volumes", value: project.usedVolumes.map(\.name).formatted(.list(type: .and)))
            }
        }
    }

    private var rows: [ComposeLauncher.ServiceProgress] {
        launcher.progress.isEmpty
            ? project.runOrder().map { ComposeLauncher.ServiceProgress(id: $0.name, name: $0.name, phase: .waiting) }
            : launcher.progress
    }

    private func profileBinding(_ profile: String) -> Binding<Bool> {
        Binding(
            get: { project.activeProfiles.contains(profile) },
            set: { if $0 { project.activeProfiles.insert(profile) } else { project.activeProfiles.remove(profile) } }
        )
    }

    private var summary: String {
        if launcher.finished {
            return launcher.failedCount == 0
                ? String(localized: "Everything is running")
                : String(localized: "\(launcher.runningCount) ready · \(launcher.failedCount) failed")
        }
        switch launcher.preparation {
        case .none, .ready: break
        case .checkingBuilder: return String(localized: "Getting ready to build…")
        case let .startingBuilder(progress): return [String(localized: "Getting ready to build…"), progress?.detail].compactMap(\.self).joined(separator: " ")
        case let .failed(message): return message
        }
        if launcher.isLaunching { return String(localized: "\(launcher.runningCount) of \(rows.count) ready") }
        return rows.count == 1 ? String(localized: "1 service") : String(localized: "\(rows.count) services")
    }

    private var summaryColor: Color {
        if case .failed = launcher.preparation { return .red }
        guard launcher.finished else { return .secondary }
        return launcher.failedCount == 0 ? .green : .orange
    }
}

/// A step’s name, its details, and a bar when the step says how far it is.
private struct StepProgress: View {
    let title: LocalizedStringKey
    let progress: CommandProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(progress?.detail ?? "")
                    .font(.callout.monospacedDigit())
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(.secondary)
            ProgressView(value: progress?.fraction).progressViewStyle(.linear).appAnimation(progress?.fraction)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ComposeServiceRow: View {
    let row: ComposeLauncher.ServiceProgress
    let service: ComposeService?
    let showLogs: (() -> Void)?
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ImageTile(reference: service?.image ?? row.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.headline)
                ZStack(alignment: .topLeading) {
                    // Keeps room for the bar of a download, so the services below stay put when one starts or ends.
                    StepProgress(title: "Downloading", progress: CommandProgress(title: "", fraction: 0)).hidden()
                    detail.transition(NearbyTransition())
                }
            }
            Spacer(minLength: 8)
            // The states lie on top of each other, or the old one would push the new one aside while they change places.
            ZStack(alignment: .trailing) { trailing.transition(NearbyTransition()) }.frame(minHeight: 30)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.name)
        .accessibilityValue(statusText ?? "")
    }

    @ViewBuilder
    private var detail: some View {
        switch row.phase {
        case let .pulling(progress):
            StepProgress(title: progress.map { LocalizedStringKey($0.title) } ?? "Downloading", progress: progress)
        case let .building(progress):
            StepProgress(title: progress.map { LocalizedStringKey($0.title) } ?? "Building", progress: progress)
        case let .failed(message):
            Text(message)
                .font(.callout)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        default:
            Text(service?.image.map(ImageName.short) ?? String(localized: "Built on this Mac"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch row.phase {
        case .waiting:
            Text(hostPorts.map(String.init).formatted(.list(type: .and)))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        case .pulling, .building:
            EmptyView()
        case .waitingFor, .starting:
            HStack(spacing: 10) {
                Text(statusText ?? "").font(.callout).foregroundStyle(.secondary)
                ProgressView().controlSize(.small)
            }
        case .running:
            HStack(spacing: 10) {
                if let webPort {
                    Button { if let url = URL(string: "http://localhost:\(webPort)") { openURL(url) } } label: {
                        Image(systemName: "safari")
                    }
                    .buttonStyle(.borderless)
                    .help("Open localhost:\(String(webPort)) in Your Browser")
                    .accessibilityLabel("Open localhost:\(String(webPort)) in Your Browser")
                }
                StatusBadge(text: "Running", tint: .green)
            }
        case .completed:
            StatusBadge(text: "Finished", tint: .blue)
        case .failed:
            HStack(spacing: 10) {
                if let showLogs { Button("Logs", action: showLogs).accessibilityLabel("Show the logs of \(row.name)") }
                StatusBadge(text: "Failed", tint: .red)
            }
        }
    }

    private var ports: [(host: Int, container: Int)] {
        (service?.ports ?? []).compactMap { text in
            let item = TextItem(text: text)
            guard let host = item.hostPort.split(separator: ":").last.flatMap({ Int($0) }),
                  let container = item.containerPort.split(separator: "/").first.flatMap({ Int($0) }) else { return nil }
            return (host, container)
        }
    }

    private var hostPorts: [Int] { ports.map(\.host) }

    private var webPort: Int? { ports.first { WebPort.isLikely($0.container) }?.host }

    private var statusText: String? {
        switch row.phase {
        case .waiting: nil
        case .building: String(localized: "Building")
        case .pulling: String(localized: "Downloading")
        case .starting: String(localized: "Starting…")
        case let .waitingFor(name): String(localized: "Waiting for \(name)…")
        case .running: String(localized: "Running")
        case .completed: String(localized: "Finished")
        case .failed: String(localized: "Failed")
        }
    }
}
