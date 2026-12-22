import AppKit
import Observation

@Observable
@MainActor
final class Navigator {
    var area: Area? = UserDefaults.standard.string(forKey: "area").flatMap(Area.init) ?? .containers {
        didSet { UserDefaults.standard.set(area?.rawValue, forKey: "area") }
    }
    // Kept here, so an area is as you left it when you come back.
    var containerSelection: Set<String> = []
    var containerTab = InspectorTab.details
    var volumeSelection: Set<String> = []
    var networkSelection: Set<String> = []
    var imageSelection: Set<String> = []
    var machineSelection: Set<String> = []
    var clusterSelection: Set<String> = []
    /// Set to have the Images area look for something to download.
    var downloadQuery: String?
    var isQuickOpenShown = false
    var stackSelection: String?
    /// Set to have the Stacks area ask for a compose file.
    var wantsComposeFile = false
    /// Set to have the Containers area open the migration from Docker.
    var wantsMigration = false

    /// Leaving an area closes its sheet and loses what was entered there, so menus and shortcuts wait until it’s done.
    func open(_ area: Area) -> Bool {
        guard !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else {
            NSSound.beep()
            return false
        }
        self.area = area
        return true
    }

    func showContainer(_ id: String, tab: InspectorTab? = nil) {
        if let tab {
            containerTab = tab
            UserDefaults.standard.set(true, forKey: "showsInspector")
        }
        containerSelection = [id]
        area = .containers
    }
}

@Observable
@MainActor
final class AppModel {
    let system = SystemController()
    let containers = ContainerStore()
    let stats = ContainerStatsStore()
    // Kept here rather than in their views, so that an area shows what it knows at once when it is opened again.
    let images = ImageStore()
    let networks = NetworkStore()
    let volumes = VolumeStore()
    let machines = MachineStore()
    let clusters = ClusterStore()
    let registries = RegistryStore()
    var builderIsRunning: Bool?
    let health = HealthMonitor()
    let restarts = RestartSupervisor()
    let installer: ContainerInstaller
    let updater = AppUpdater()
    let navigator = Navigator()
    let downloads = ImageDownloads()
    private(set) var dockerAvailability: DockerAvailability = .notInstalled

    /// What is being exported, imported, or cleaned up right now.
    private(set) var activities: [String] = []
    private var hasLaunched = false
    private var pollTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var previousStates: [String: String] = [:]
    private var wasDaemonRunning = false
    private var hasSeenDaemonState = false
    private var seenStartCount = 0
    private var hasProcessedContainers = false
    private let hostsFiles = HostsFiles()

    init() {
        installer = ContainerInstaller(system: system)
        UserDefaults.standard.register(defaults: [
            "notifyExits": true,
            "notifyDaemon": true,
            "notifyUpdates": true,
            "autoDownloadUpdates": true,
            "startSystemOnOpen": true,
            "showsInspector": true,
            "pollInterval": PollInterval.standard.rawValue,
        ])
    }

    /// The work that belongs to the launch, however often the window is opened again.
    func launch() async {
        guard !hasLaunched else { return }
        hasLaunched = true
        Notifier.handleClicks { [weak self] containerID in
            guard let self else { return }
            if let containerID, !NSApp.windows.contains(where: { $0.attachedSheet != nil }) { navigator.showContainer(containerID, tab: .logs) }
            MainWindow.show()
        }
        await system.refresh()
        await startSystemIfWanted()
        startPolling()
        startUpdateCycle()
        await refreshDockerAvailability()
    }

    var runningContainers: [Container] {
        daemonRunning ? containers.containers.filter { $0.status?.state == "running" } : []
    }

    var runningCount: Int { runningContainers.count }

    var daemonRunning: Bool {
        if case .running = system.state { return true }
        return false
    }

    /// One probe at launch — the migration entry points only appear when Docker exists, and
    /// there is no reason to keep polling someone else's daemon.
    func refreshDockerAvailability() async {
        dockerAvailability = await DockerCLI().availability()
    }

    /// Checks for an app update on launch and daily after that: notify once per version, stage
    /// the download in the background when allowed, and wait for the user to restart — nothing
    /// ever quits the app on its own.
    func startUpdateCycle() {
        guard updateTask == nil else { return }
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.runUpdatePass()
                try? await Task.sleep(for: .seconds(24 * 3600))
            }
        }
    }

    private func runUpdatePass() async {
        await updater.checkForUpdates()
        guard updater.isUpdateAvailable, let version = updater.latestVersion else { return }
        let defaults = UserDefaults.standard
        let notify = defaults.bool(forKey: "notifyUpdates")
        let autoDownload = defaults.bool(forKey: "autoDownloadUpdates")

        if autoDownload, case .idle = updater.phase {
            await updater.stageUpdate()
        }

        guard notify else { return }
        if case .readyToInstall(let staged) = updater.phase {
            if defaults.string(forKey: "notifiedStagedVersion") != staged {
                defaults.set(staged, forKey: "notifiedStagedVersion")
                Notifier.post(
                    title: String(localized: "Update ready to install"),
                    body: String(localized: "Restart Container Desktop to update to \(staged).")
                )
            }
        } else if defaults.string(forKey: "notifiedAvailableVersion") != version {
            defaults.set(version, forKey: "notifiedAvailableVersion")
            Notifier.post(
                title: String(localized: "Update available"),
                body: String(localized: "Container Desktop \(version) is available to download.")
            )
        }
    }

    /// Starts a stopped system when the app opens, unless that would be its first start: that one
    /// downloads a Linux kernel, which is for the person to begin.
    func startSystemIfWanted() async {
        guard system.state == .daemonStopped, UserDefaults.standard.bool(forKey: "startSystemOnOpen"), SystemController.hasInstalledKernel else { return }
        try? await system.start()
    }

    func startSystem() async {
        do { try await system.start() } catch {
            containers.issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Start the Container System")))
        }
    }

    func stopSystem() async {
        runningContainers.map(\.id).forEach(containers.markManaged)
        do { try await system.stop() } catch {
            containers.issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Stop the Container System")))
        }
    }

    /// Runs something that takes a while and shows it in the sidebar. A file it wrote is revealed in the Finder.
    func track(_ title: String, failure: String, revealing file: URL? = nil, _ operation: () async throws -> Void) async {
        activities.append(title)
        do {
            try await operation()
            if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        } catch {
            containers.issue = IssueMapper.issue(for: error, context: .generic(actionTitle: failure))
        }
        if let index = activities.firstIndex(of: title) { activities.remove(at: index) }
    }

    /// The services worth starting. One whose work is done stays as it is, unless the whole stack is stopped.
    func startableIDs(of stack: Stack) -> [String] {
        let settled = stack.stoppedIDs.filter { containers.pendingTransitions[$0] == nil }
        return stack.runningCount > 0 ? settled.filter { restarts.exits[$0]?.isFinished != true } : settled
    }

    func restartSystem() async {
        await system.restarting {
            await keepingContainersRunning {
                do {
                    try await system.stop()
                    try await system.start()
                } catch {
                    containers.issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Restart the Container System")))
                }
            }
        }
    }

    func updateRuntime() async {
        await keepingContainersRunning { await installer.installOrUpdate() }
    }

    /// Starts the containers that were running again after `operation` stopped the system.
    private func keepingContainersRunning(_ operation: () async -> Void) async {
        let ids = runningContainers.map(\.id)
        ids.forEach(containers.markManaged)
        await operation()
        guard daemonRunning, !ids.isEmpty else { return }
        await containers.start(ids)
        // The storage that is in use was added up while they were stopped.
        await system.refresh()
    }

    /// Ends a container that keeps failing and being restarted.
    func stopRestarting(_ ids: [String]) async {
        ids.forEach(restarts.cancel)
        await containers.stop(ids)
    }

    func perform(_ remedy: RuntimeIssue.Remedy) async {
        switch remedy {
        case let .stopContainers(ids):
            await containers.stop(ids)
        case let .stopAndDeleteContainer(id):
            await containers.stop([id])
            await containers.delete([id])
        case let .revealContainers(ids):
            navigator.area = .containers
            if !ids.isEmpty { navigator.containerSelection = Set(ids) }
        case .startDaemon:
            await startSystem()
        case .none:
            break
        }
    }

    /// The interval is re-read from defaults every tick so a Settings change applies immediately
    /// without restarting the task.
    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                await self.containers.refresh()
                if tick.isMultiple(of: 3) { await self.system.refresh() }
                await self.processTransitions()
                tick += 1
                do { try await Task.sleep(for: PollInterval.current().containers) } catch { return }
            }
        }
    }

    private func processTransitions() async {
        if UserDefaults.standard.bool(forKey: "notifyDaemon"), wasDaemonRunning, !daemonRunning, system.transition == nil, !system.wasStoppedHere, !installer.isBusy {
            Notifier.post(
                title: String(localized: "The container system stopped"),
                body: String(localized: "Your containers aren’t running. Open Container Desktop to start it again.")
            )
        }
        let daemonJustStarted = daemonRunning && (!wasDaemonRunning && hasSeenDaemonState || system.startCount != seenStartCount)
        if case .unknown = system.state {} else { hasSeenDaemonState = true }
        wasDaemonRunning = daemonRunning

        // Without a reachable daemon the list is stale, and nothing in it can be acted on.
        guard daemonRunning, system.transition == nil, containers.hasLoaded else { return }
        seenStartCount = system.startCount
        if daemonJustStarted { await containers.refresh() }
        let list = containers.containers
        hostsFiles.sync(list)
        health.update(list)
        await restarts.recordExits(list)

        if !hasProcessedContainers || daemonJustStarted {
            let isFirstPass = !hasProcessedContainers
            hasProcessedContainers = true
            previousStates = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.status?.state ?? "stopped") })
            if daemonJustStarted {
                let ids = restarts.containersToResume(list)
                Task { await restarts.resume(ids) }
            } else if isFirstPass {
                for container in list where !container.isRunning && container.restartPolicy != .never {
                    restarts.containerExited(container) { _, _ in }
                }
            }
            return
        }

        let notifyExits = UserDefaults.standard.bool(forKey: "notifyExits")
        for container in list {
            let id = container.id
            if container.isRunning {
                _ = containers.consumeManaged(id)
            } else if previousStates[id] == "running" {
                if containers.consumeManaged(id) {
                    restarts.cancel(id)
                    continue
                }
                restarts.containerExited(container) { exit, willRestart in
                    guard notifyExits, exit?.wasRequested != true, exit?.code != 0 || willRestart else { return }
                    let code = exit.map { String(localized: " with exit code \($0.code)") } ?? ""
                    Notifier.post(
                        title: willRestart ? String(localized: "“\(id)” is being restarted") : String(localized: "“\(id)” stopped"),
                        body: exit?.explanation ?? String(localized: "It ended\(code)."),
                        containerID: id
                    )
                }
            }
        }
        previousStates = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.status?.state ?? "stopped") })
        restarts.remember(list)
    }
}
