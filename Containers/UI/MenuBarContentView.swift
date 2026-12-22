import SwiftUI
import AppKit

struct MenuBarContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SystemController.self) private var system
    @Environment(ContainerStore.self) private var store
    @Environment(ContainerStatsStore.self) private var stats
    @Environment(\.openURL) private var openURL
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            issueRow
            updateRow
            Divider()
            footer
        }
        .frame(width: 340)
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
    }

    /// What went wrong with something started here, since the main window may be closed.
    @ViewBuilder
    private var issueRow: some View {
        if let issue = store.issue {
            Divider()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.title).font(.callout.weight(.medium))
                    Text(issue.reason).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                }
                Spacer(minLength: 0)
                Button { store.issue = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss")
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var updateRow: some View {
        switch appModel.updater.phase {
        case .readyToInstall(let version):
            Divider()
            HStack(spacing: 8) {
                Label("Update available — \(version)", systemImage: "arrow.down.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restart to Update") {
                    Task { await appModel.updater.installStagedUpdate() }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        case .downloading(let fraction):
            Divider()
            HStack(spacing: 8) {
                ProgressView(value: fraction)
                Text("Downloading update…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        default:
            EmptyView()
        }
    }

    private var running: [Container] {
        appModel.runningContainers.sorted { $0.id < $1.id }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(system.transition != nil ? Color.orange : appModel.daemonRunning ? .green : .secondary)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Container Desktop").font(.headline)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .appAnimation(statusText)
            }
            Spacer()
            systemMenu
        }
        .padding(12)
    }

    private var statusText: String {
        switch system.transition {
        case .starting: return String(localized: "Starting the container system…")
        case .stopping: return String(localized: "Stopping the container system…")
        case .restarting: return String(localized: "Restarting the container system…")
        case nil: break
        }
        switch system.state {
        case .running:
            let running = appModel.runningContainers.map(\.id)
            guard !running.isEmpty else { return String(localized: "No running containers") }
            let memBytes = stats.totalMemory(for: running)
            guard memBytes > 0 else { return String(localized: "\(running.count) running") }
            let cpu = CPUText.whole(stats.totalCPU(for: running))
            let mem = ByteCountFormatStyle(style: .memory).format(Int64(memBytes))
            return "\(running.count) running · \(cpu) · \(mem)"
        case .daemonStopped: return String(localized: "Container system stopped")
        case .binaryMissing: return String(localized: "The container tool isn’t installed")
        case .unknown: return String(localized: "Checking…")
        }
    }

    @ViewBuilder
    private var systemMenu: some View {
        if system.transition != nil {
            ProgressView().controlSize(.small).frame(width: 20, height: 20)
        } else {
            Menu {
                if appModel.daemonRunning {
                    ForEach(stoppedStacks, id: \.name) { stack in
                        Button("Start \(stack.name)") { Task { await store.start(stack.ids) } }
                    }
                    ForEach(stoppedContainers) { container in
                        Button("Start \(container.id)") { Task { await store.start(container) } }
                    }
                    if !stoppedStacks.isEmpty || !stoppedContainers.isEmpty { Divider() }
                    Button(stopTitle) { Task { await appModel.stopSystem() } }
                }
                SettingsLink { Text("Settings…") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More Actions")
            .accessibilityLabel("More")
        }
    }

    private var stopTitle: String {
        switch running.count {
        case 0: String(localized: "Stop Container System")
        case 1: String(localized: "Stop Container System and 1 Container")
        default: String(localized: "Stop Container System and \(running.count) Containers")
        }
    }

    private var stoppedStacks: [(name: String, ids: [String])] {
        Stack.stacks(from: store.containers).map { ($0.name, appModel.startableIDs(of: $0)) }.filter { !$0.1.isEmpty }
    }

    private var stoppedContainers: [Container] {
        store.containers.filter { !$0.isRunning && $0.project == nil && appModel.restarts.exits[$0.id]?.isFinished != true }
    }

    @ViewBuilder
    private var content: some View {
        if !appModel.daemonRunning {
            VStack(spacing: 10) {
                if system.transition == .starting || system.transition == .restarting {
                    ProgressView()
                        .controlSize(.small)
                    Text(statusText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if system.state == .binaryMissing {
                    Text("Container Desktop needs Apple’s container tool.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Install…") { MainWindow.show() }
                        .buttonStyle(.borderedProminent)
                } else if system.state == .daemonStopped {
                    Text("Start the container system to use your containers.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Start") { Task { await appModel.startSystem() } }
                        .buttonStyle(.borderedProminent)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .padding(.horizontal, 12)
        } else if running.isEmpty {
            Label("No running containers", systemImage: "shippingbox")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 18)
        } else {
            // ScrollView has no intrinsic height, so inside the self-sizing MenuBarExtra(.window)
            // it collapses to zero — measure the content and bound the height explicitly.
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(runningGroups, id: \.id) { group in
                        if let title = group.title {
                            stackHeader(title: title, containers: group.containers)
                        }
                        ForEach(group.containers) { container in
                            MenuBarContainerRow(container: container, store: store, openURL: openURL)
                            if container.id != group.containers.last?.id { Divider().padding(.leading, 48) }
                        }
                        if group.id != runningGroups.last?.id { Divider() }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .frame(height: min(listHeight, 320))
        }
    }

    private struct RunningGroup: Identifiable {
        let id: String
        let title: String?
        let containers: [Container]
    }

    private var runningGroups: [RunningGroup] {
        let grouped = Dictionary(grouping: running) { $0.project ?? "" }
        var groups: [RunningGroup] = []
        for project in grouped.keys.filter({ !$0.isEmpty }).sorted() {
            groups.append(RunningGroup(id: project, title: project, containers: grouped[project] ?? []))
        }
        if let standalone = grouped[""], !standalone.isEmpty {
            groups.append(RunningGroup(id: "__standalone__", title: nil, containers: standalone))
        }
        return groups
    }

    @ViewBuilder
    private func stackHeader(title: String, containers: [Container]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.3.group")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                Task { await store.stop(containers.map(\.id)) }
            } label: {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help("Stop all in \(title)")
            .accessibilityLabel("Stop all in \(title)")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var footer: some View {
        HStack {
            Button("Open Container Desktop") { MainWindow.show() }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .padding(12)
    }
}

private struct MenuBarContainerRow: View {
    let container: Container
    let store: ContainerStore
    let openURL: OpenURLAction
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStatsStore.self) private var stats

    private var isUnhealthy: Bool { appModel.health.states[container.id] == .unhealthy }

    private var subtitle: String {
        if isUnhealthy { return String(localized: "Not Responding") }
        let image = ImageName.short(container.configuration.image.reference)
        guard let cpu = stats.cpu(for: container.id) else { return image }
        let cpuText = CPUText.whole(cpu)
        guard let mem = stats.memory(for: container.id) else { return "\(image) · \(cpuText)" }
        return "\(image) · \(cpuText) · \(ByteCountFormatStyle(style: .memory).format(Int64(mem)))"
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if appModel.navigator.open(.containers) { appModel.navigator.showContainer(container.id) }
                MainWindow.show()
            } label: {
                HStack(spacing: 10) {
                    ImageTile(reference: container.configuration.image.reference, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(container.nameInStack).font(.callout.weight(.medium))
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(isUnhealthy ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show \(container.id) in Container Desktop")
            let isBusy = store.pendingTransitions[container.id] != nil
            HStack(spacing: 10) {
                if let port = container.configuration.publishedPorts.first(where: { WebPort.isLikely($0.containerPort) }) {
                    Button {
                        if let url = URL(string: "http://localhost:\(port.hostPort)") { openURL(url) }
                    } label: {
                        Image(systemName: "safari")
                    }
                    .buttonStyle(.borderless)
                    .help("Open localhost:\(String(port.hostPort))")
                    .accessibilityLabel("Open port \(String(port.hostPort)) in browser")
                }
                Button {
                    Task { await store.restart(container) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Restart")
                .accessibilityLabel("Restart \(container.id)")
                Button {
                    Task { await store.stop(container) }
                } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.borderless)
                .help("Stop")
                .accessibilityLabel("Stop \(container.id)")
            }
            .opacity(isBusy ? 0 : 1)
            .disabled(isBusy)
            .accessibilityHidden(isBusy)
            .overlay(alignment: .trailing) {
                if isBusy { ProgressView().controlSize(.small).accessibilityLabel(transitionLabel) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var transitionLabel: String {
        switch store.pendingTransitions[container.id] {
        case .starting: String(localized: "Starting \(container.id)")
        case .stopping: String(localized: "Stopping \(container.id)")
        case .restarting: String(localized: "Restarting \(container.id)")
        case nil: ""
        }
    }
}
