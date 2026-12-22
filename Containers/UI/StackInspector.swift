import SwiftUI

struct StackInspector: View {
    let stack: Stack
    var onDelete: () -> Void = {}
    var onRelaunch: () -> Void = {}
    var onOpenComposeFile: () -> Void = {}
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @State private var tab: StackTab = .services

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(title: stack.name, subtitle: stack.containers.compactMap(\.serviceName).joined(separator: ", ")) {
                SymbolTile("rectangle.3.group", color: .indigo, isDimmed: !stack.containers.contains(where: store.looksRunning), size: 56)
            } status: {
                StackStateBadge(stack: stack)
            } actions: {
                let startable = appModel.startableIDs(of: stack)
                let stoppable = store.stoppableIDs(of: stack.containers)
                if !stack.runningIDs.isEmpty || !stoppable.isEmpty {
                    Button { Task { await store.stop(stoppable) } } label: { Label("Stop", systemImage: "stop.fill") }
                    Button { Task { await store.restart(stack.runningIDs) } } label: { Label("Restart", systemImage: "arrow.clockwise") }
                        .disabled(stack.runningIDs.contains { store.pendingTransitions[$0] != nil } || stack.runningIDs.isEmpty)
                }
                // Comes and goes when a service stops by itself, so it stands where it moves none of the others.
                if !startable.isEmpty {
                    Button { Task { await store.start(startable) } } label: { Label("Start", systemImage: "play.fill") }
                }
                if stack.configFile != nil {
                    Spacer(minLength: 0)
                    Button(action: onRelaunch) { Label("Relaunch…", systemImage: "arrow.triangle.2.circlepath") }
                        .labelStyle(.iconOnly)
                        .help("Relaunch to apply changes to the Compose file…")
                }
            }
            Picker("View", selection: $tab) {
                ForEach(StackTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .tabsPickerStyle()
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider()

            switch tab {
            case .services:
                StackServicesView(stack: stack)
            case .logs:
                StackLogsView(stack: stack)
            case .details:
                StackDetailsView(stack: stack, onDelete: onDelete, onOpenComposeFile: onOpenComposeFile)
            }
        }
    }
}

enum StackTab: String, CaseIterable, Identifiable {
    case services
    case logs
    case details

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .services: "Services"
        case .logs: "Logs"
        case .details: "Details"
        }
    }
}

private struct StackServicesView: View {
    let stack: Stack
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                ForEach(stack.containers) { container in
                    serviceRow(container)
                        .contextMenu { serviceMenu(container) }
                }
            }
        }
    }

    @ViewBuilder
    private func serviceRow(_ container: Container) -> some View {
        let transition = store.pendingTransitions[container.id]
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                ImageTile(reference: container.configuration.image.reference, isDimmed: !store.looksRunning(container), size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(container.serviceName ?? container.id)
                        .font(.callout.weight(.semibold))
                    Text(ImageName.short(container.configuration.image.reference))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                ContainerStateBadge(container: container).frame(width: 104, alignment: .leading)
                HStack(spacing: 10) {
                    if transition != nil {
                        EmptyView()
                    } else if container.status?.state == "running" {
                        Button { Task { await store.restart(container) } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless)
                            .help("Restart \(container.serviceName ?? container.id)")
                            .accessibilityLabel("Restart \(container.serviceName ?? container.id)")
                        Button { Task { await store.stop(container) } } label: { Image(systemName: "stop.fill") }
                            .buttonStyle(.borderless)
                            .help("Stop \(container.serviceName ?? container.id)")
                            .accessibilityLabel("Stop \(container.serviceName ?? container.id)")
                    } else {
                        Button { Task { await store.start(container) } } label: { Image(systemName: "play.fill") }
                            .buttonStyle(.borderless)
                            .help("Start \(container.serviceName ?? container.id)")
                            .accessibilityLabel("Start \(container.serviceName ?? container.id)")
                    }
                }
                .frame(width: 40, alignment: .trailing)
            }
            if !container.configuration.publishedPorts.isEmpty {
                HStack(spacing: 8) {
                    ForEach(container.configuration.publishedPorts, id: \.self) { port in
                        if WebPort.isLikely(port.containerPort) {
                            Button("localhost:\(String(port.hostPort))") {
                                if let url = URL(string: "http://localhost:\(port.hostPort)") { openURL(url) }
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        } else {
                            Text("localhost:\(String(port.hostPort))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .lineLimit(1)
                .padding(.leading, 36)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(container.serviceName ?? container.id)
    }

    @ViewBuilder
    private func serviceMenu(_ container: Container) -> some View {
        if container.status?.state == "running" {
            Button { Task { await store.kill(container) } } label: { Label("Force Stop", systemImage: "bolt.fill") }
        }
        Button {
            appModel.navigator.showContainer(container.id)
        } label: {
            Label("Show in Containers", systemImage: "shippingbox")
        }
    }
}

private struct StackDetailsView: View {
    let stack: Stack
    let onDelete: () -> Void
    let onOpenComposeFile: () -> Void
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Form {
            Section {
                if let created = stack.containers.map(\.configuration.creationDate).min() {
                    DateRow("Created", created)
                }
                if let configFile = stack.configFile {
                    LabeledContent {
                        Button("Show in Finder", action: onOpenComposeFile)
                    } label: {
                        Text("Compose file")
                        Text((configFile.path as NSString).abbreviatingWithTildeInPath)
                    }
                }
            }
            if !networks.isEmpty { links("Networks", to: .networks, networks) }
            if !volumes.isEmpty { links("Volumes", to: .volumes, volumes) }
            Section {
                Button("Delete Stack…", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }

    private func links(_ title: LocalizedStringKey, to area: Area, _ names: [String]) -> some View {
        Section(title) {
            ForEach(names, id: \.self) { name in
                LabeledContent(name) {
                    Button("Show") {
                        appModel.navigator.area = area
                        if area == .volumes { appModel.navigator.volumeSelection = [name] } else { appModel.navigator.networkSelection = [name] }
                    }
                    .buttonStyle(.link)
                }
            }
        }
    }

    private var networks: [String] {
        Array(Set(stack.containers.flatMap { $0.configuration.networks.map(\.network) })).sorted()
    }

    private var volumes: [String] {
        Array(Set(stack.containers.flatMap { container in
            container.configuration.mounts.compactMap { $0.type.volume?.name }
        })).sorted()
    }
}

struct StackStateBadge: View {
    let stack: Stack
    @Environment(AppModel.self) private var appModel

    private var transition: ContainerTransition? {
        let current = stack.containers.compactMap { appModel.containers.pendingTransitions[$0.id] }
        return [.restarting, .stopping, .starting].first(where: current.contains)
    }

    var body: some View { badge }

    /// One badge that changes its words, rather than one badge per state, so it can fade from one to the next.
    private var badge: StatusBadge {
        switch transition {
        case .restarting: StatusBadge(text: "Restarting…", tint: .blue, isBusy: true)
        case .stopping: StatusBadge(text: "Stopping…", tint: .orange, isBusy: true)
        case .starting: StatusBadge(text: "Starting…", tint: .blue, isBusy: true)
        case nil:
            switch stack.aggregateState(finished: Set(appModel.restarts.exits.filter(\.value.isFinished).keys)) {
            case .running: StatusBadge(text: "Running", tint: .green)
            case let .partial(running, expected): StatusBadge(text: "\(running) of \(expected) running", tint: .orange)
            case .stopped: StatusBadge(text: "Stopped", tint: .gray)
            }
        }
    }
}
