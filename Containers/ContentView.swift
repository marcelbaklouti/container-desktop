import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SystemController.self) private var system
    @Environment(ContainerStatsStore.self) private var stats

    var body: some View {
        @Bindable var navigator = appModel.navigator
        NavigationSplitView {
            List(selection: $navigator.area) {
                Section("Resources") {
                    ForEach(Area.resources) { area in
                        Label(area.titleKey, systemImage: area.systemImage)
                            .badge(badge(for: area))
                            .tag(area)
                    }
                }
                Section("Tools") {
                    ForEach(Area.tools) { area in
                        Label(area.titleKey, systemImage: area.systemImage).tag(area)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(appModel.activities, id: \.self) { activity in
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small).accessibilityHidden(true)
                            Text(activity).font(.callout).lineLimit(1).help(activity)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    }
                    SidebarStatus()
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .navigationTitle("Container Desktop")
        } detail: {
            detail
        }
        // With the widest inspector on top this is the 960 points of a small window. A larger minimum makes an inspector
        // that slides in push the list and the sidebar out of the window until it is open.
        .frame(minWidth: 580, minHeight: 600)
        .issueAlert(Binding(get: { appModel.containers.issue }, set: { appModel.containers.issue = $0 })) { remedy in
            Task { await appModel.perform(remedy) }
        }
        .sheet(isPresented: $navigator.isQuickOpenShown) { QuickOpenSheet() }
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
    }

    private func badge(for area: Area) -> Int {
        switch area {
        case .containers: appModel.runningCount
        case .images: appModel.downloads.items.count { $0.run.isRunning }
        default: 0
        }
    }

    @ViewBuilder
    private var detail: some View {
        if system.state == .unknown {
            ProgressView()
                .controlSize(.large)
        } else if appModel.daemonRunning || system.transition == .restarting {
            AreaDetailView(area: appModel.navigator.area ?? .containers)
        } else {
            RuntimeUnavailableView()
        }
    }
}

/// Whether the container system runs is worth knowing from every area, so it stays at the foot of the sidebar.
private struct SidebarStatus: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SystemController.self) private var system
    @Environment(ContainerStatsStore.self) private var stats

    var body: some View {
        Button { appModel.navigator.area = .system } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill((system.transition != nil ? Color.orange : appModel.daemonRunning ? .green : .gray).gradient)
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout.weight(.medium))
                    Text(usage)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Show the Container System")
        .accessibilityElement(children: .combine)
    }

    private var title: LocalizedStringKey {
        switch system.transition {
        case .starting: return "Starting…"
        case .stopping: return "Stopping…"
        case .restarting: return "Restarting…"
        case nil: return appModel.daemonRunning ? "System Running" : "System Stopped"
        }
    }

    private var usage: String {
        let running = appModel.runningContainers.map(\.id)
        let memory = stats.totalMemory(for: running)
        guard appModel.daemonRunning, !running.isEmpty else { return String(localized: "Nothing is running") }
        guard memory > 0 else { return running.count == 1 ? String(localized: "1 container") : String(localized: "\(running.count) containers") }
        let cpu = CPUText.whole(stats.totalCPU(for: running))
        return String(localized: "\(cpu) CPU · \(ByteCountFormatStyle(style: .memory).format(Int64(memory)))")
    }
}

#Preview {
    let model = AppModel()
    ContentView()
        .environment(model)
        .environment(model.system)
        .environment(model.stats)
}
