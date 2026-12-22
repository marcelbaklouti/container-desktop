import SwiftUI

struct ContainerInspector: View {
    let container: Container
    @Binding var tab: InspectorTab
    @Environment(ContainerStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(title: container.id, subtitle: ImageName.short(container.configuration.image.reference)) {
                ImageTile(reference: container.configuration.image.reference, isDimmed: !store.looksRunning(container), size: 56)
            } status: {
                ContainerStateBadge(container: container)
            } actions: {
                ContainerHeaderActions(container: container)
            }
            .overlay(alignment: .topTrailing) {
                Button("Open in New Window", systemImage: "macwindow.on.rectangle") { openWindow(id: "container", value: container.id) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Open in New Window")
                    .padding(16)
            }
            InspectorTabPicker(tab: $tab)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            Divider()
            ContainerTabContent(container: container, tab: tab)
        }
    }
}

private struct InspectorTabPicker: View {
    @Binding var tab: InspectorTab

    var body: some View {
        Picker("View", selection: $tab) {
            ForEach(InspectorTab.allCases) { tab in
                Text(tab.title).tag(tab)
            }
        }
        .tabsPickerStyle()
        .labelsHidden()
    }
}

private struct ContainerTabContent: View {
    let container: Container
    let tab: InspectorTab
    @Environment(ContainerStore.self) private var store

    var body: some View {
        Group {
            switch tab {
            case .details:
                ContainerDetailView(container: container)
            case .logs:
                ContainerLogsView(containerID: container.id, isRunning: container.status?.state == "running")
            case .stats:
                if container.isRunning {
                    ContainerStatsView(containerID: container.id).id(container.id)
                } else {
                    notRunning("chart.xyaxis.line", "Start the container to see its CPU and memory use.")
                }
            case .files:
                if container.isRunning {
                    FileBrowserView(files: ContainerFiles(client: ContainerCLI(), containerID: container.id, root: "/"), createdAt: DateText.date(container.configuration.creationDate))
                        .id(container.id)
                } else {
                    notRunning("folder", "Start the container to browse its files.")
                }
            case .terminal:
                if container.status?.state == "running" {
                    ShellView.container(container.id).id(container.id)
                } else {
                    notRunning("terminal", "Start the container to open a shell.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func notRunning(_ symbol: String, _ advice: LocalizedStringKey) -> some View {
        if store.looksRunning(container) {
            ProgressView("Restarting…")
        } else {
            ContentUnavailableView("Container Not Running", systemImage: symbol, description: Text(advice))
        }
    }
}

/// A container in a window of its own, with room for its logs, files and terminal.
struct ContainerWindow: View {
    let containerID: String
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @State private var tab: InspectorTab?

    private var container: Container? { store.containers.first { $0.id == containerID } }

    private var subtitle: String {
        guard let container else { return store.hasLoaded ? String(localized: "Deleted") : "" }
        let state = ContainerStateBadge.state(of: container, appModel: appModel, transition: store.pendingTransitions[container.id]).text
        return "\(state) · \(ImageName.short(container.configuration.image.reference))"
    }

    private var shownTab: Binding<InspectorTab> {
        Binding(get: { tab ?? appModel.navigator.containerTab }, set: { tab = $0 })
    }

    var body: some View {
        Group {
            if let container {
                ContainerTabContent(container: container, tab: shownTab.wrappedValue)
            } else if store.hasLoaded {
                ContentUnavailableView("Container Not Found", systemImage: "shippingbox", description: Text("“\(containerID)” was deleted."))
            } else {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(containerID)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .principal) { InspectorTabPicker(tab: shownTab).frame(width: 340).disabled(container == nil) }
            ToolbarItemGroup(placement: .primaryAction) { if let container { ContainerHeaderActions(container: container, isTrailing: true) } }
        }
        .frame(minWidth: 700, minHeight: 420)
        // It opens on the tab shown in the main window and stays there when that one moves on.
        .onAppear { tab = tab ?? appModel.navigator.containerTab }
    }
}

private struct ContainerHeaderActions: View {
    let container: Container
    /// Start and Stop share the outer end, so that no other button slides under the pointer as they swap.
    var isTrailing = false
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        if isTrailing {
            openButton
            restartButton
            stateButton
        } else {
            stateButton
            restartButton
            openButton
        }
    }

    private var stateButton: some View {
        Group {
            if appModel.restarts.isRestarting(container.id) {
                Button { Task { await appModel.stopRestarting([container.id]) } } label: { Label("Stop Restarting", systemImage: "stop.fill") }.help("Stop Restarting")
            } else if store.looksRunning(container) {
                Button { Task { await store.stop(container) } } label: { Label("Stop", systemImage: "stop.fill") }.help("Stop")
            } else {
                Button { Task { await store.start(container) } } label: { Label("Start", systemImage: "play.fill") }.help("Start")
            }
        }
        .disabled(store.pendingTransitions[container.id] != nil)
    }

    @ViewBuilder
    private var restartButton: some View {
        if store.looksRunning(container), !appModel.restarts.isRestarting(container.id) {
            Button { Task { await store.restart(container) } } label: { Label("Restart", systemImage: "arrow.clockwise") }.help("Restart")
                .disabled(store.pendingTransitions[container.id] != nil)
        }
    }

    @ViewBuilder
    private var openButton: some View {
        if store.looksRunning(container), let address = container.webAddress {
            Button { openURL(address) } label: { Label("Open", systemImage: "safari") }
                .help("Open \(address.host() ?? ""):\(String(address.port ?? 80)) in Your Browser")
        }
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case details
    case logs
    case stats
    case files
    case terminal

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .details: "Details"
        case .logs: "Logs"
        case .stats: "Stats"
        case .files: "Files"
        case .terminal: "Terminal"
        }
    }
}
