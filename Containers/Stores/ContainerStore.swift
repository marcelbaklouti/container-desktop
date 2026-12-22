import Foundation
import Observation

nonisolated enum ContainerTransition: Sendable, Equatable {
    case starting
    case stopping
    case restarting

    /// A container still runs when its restart begins, so that only counts once it was started again.
    func isSatisfied(by state: String, hasStarted: Bool) -> Bool {
        switch self {
        case .starting: state == "running"
        case .restarting: state == "running" && hasStarted
        case .stopping: state != "running"
        }
    }
}

@Observable
@MainActor
final class ContainerStore {
    private(set) var containers: [Container] = []
    private(set) var hasLoaded = false
    var issue: RuntimeIssue?
    private(set) var recentlyManaged: Set<String> = []
    private(set) var pendingTransitions: [String: ContainerTransition] = [:]
    private var transitionDeadlines: [String: ContinuousClock.Instant] = [:]
    /// Containers whose start succeeded. When one isn’t running a moment later, it ended on its own, which its state explains.
    private var startedIDs: Set<String> = []
    /// Stopped by the user while still starting or restarting, so the start that is to follow no longer happens.
    private var stopRequests: Set<String> = []

    private let client: any RuntimeClient
    private let transitionTimeout: Duration

    init(client: any RuntimeClient = ContainerCLI(), transitionTimeout: Duration = .seconds(30)) {
        self.client = client
        self.transitionTimeout = transitionTimeout
    }

    /// `surfacingErrors` is only set by an explicit user refresh; the background poll leaves
    /// `issue` untouched so a transient read failure can't re-present (or clobber) the
    /// modal alert every few seconds.
    func refresh(surfacingErrors: Bool = false) async {
        do {
            let updated = try await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])
                .filter { !$0.isInternal }
            if updated != containers {
                containers = updated
            }
            if surfacingErrors { issue = nil }
        } catch {
            if surfacingErrors { issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Refresh Containers"))) }
        }
        reconcileTransitions()
        hasLoaded = true
    }

    /// The defaults that come with a container’s image, to tell them apart from what the person set.
    func imageDefaults(for container: Container) async -> ImageRuntimeConfig? {
        let digest = container.configuration.image.descriptor.digest
        if let known = imageDefaults[digest] { return known }
        let arguments = ["image", "inspect", container.configuration.image.reference]
        let defaults = (try? await client.decode([ContainerImage].self, from: arguments))?.first?.runtimeConfig
        imageDefaults[digest] = defaults
        return defaults
    }

    /// An image never changes under its digest.
    @ObservationIgnored private var imageDefaults: [String: ImageRuntimeConfig] = [:]

    /// Optimistic lifecycle state: rows show Starting…/Stopping… immediately, and the badge
    /// settles once the poll observes the target state (or the 30s deadline passes).
    private func beginTransition(_ id: String, _ transition: ContainerTransition) {
        startedIDs.remove(id)
        pendingTransitions[id] = transition
        extendDeadline(id)
    }

    private func extendDeadline(_ id: String) {
        guard pendingTransitions[id] != nil, !startedIDs.contains(id) else { return }
        transitionDeadlines[id] = .now + transitionTimeout
    }

    private func clearTransition(_ id: String) {
        startedIDs.remove(id)
        pendingTransitions.removeValue(forKey: id)
        transitionDeadlines.removeValue(forKey: id)
    }

    private func reconcileTransitions() {
        guard !pendingTransitions.isEmpty else { return }
        let statesByID = Dictionary(uniqueKeysWithValues: containers.map { ($0.id, $0.status?.state ?? "stopped") })
        for (id, transition) in pendingTransitions {
            guard let state = statesByID[id] else {
                clearTransition(id)
                continue
            }
            if transition.isSatisfied(by: state, hasStarted: startedIDs.contains(id)) {
                clearTransition(id)
            } else if let deadline = transitionDeadlines[id], deadline < ContinuousClock.now {
                let endedOnItsOwn = startedIDs.contains(id)
                clearTransition(id)
                guard !endedOnItsOwn else { continue }
                issue = .plain(
                    title: String(localized: "“\(id)” Isn’t Answering"),
                    reason: transition == .stopping
                        ? String(localized: "It’s taking too long to stop. Choose Force Stop to end it now.")
                        : String(localized: "It’s taking too long to start. Its logs may say why.")
                )
            }
        }
    }

    private func markStarted(_ id: String) {
        guard pendingTransitions[id] != nil else { return }
        startedIDs.insert(id)
        transitionDeadlines[id] = min(transitionDeadlines[id] ?? .now, .now + .seconds(2))
    }

    /// What others depend on starts first, and stops last.
    private func inStartOrder(_ ids: [String]) -> [String] {
        let known = StartOrder.sorted(containers.filter { ids.contains($0.id) }) { $0.configuration.labels }.map(\.id)
        return known + ids.filter { !known.contains($0) }
    }

    func poll(every interval: Duration) async {
        while !Task.isCancelled {
            await refresh()
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
        }
    }

    /// A container that restarts keeps looking as it did, instead of changing to a stopped one and back.
    func looksRunning(_ container: Container) -> Bool {
        container.isRunning || pendingTransitions[container.id] == .restarting
    }

    /// What Stop ends: all that runs or is about to.
    func stoppableIDs(of containers: [Container]) -> [String] {
        containers.filter { container in
            switch pendingTransitions[container.id] {
            case .starting, .restarting: true
            case .stopping: false
            case nil: container.isRunning
            }
        }.map(\.id)
    }

    func start(_ container: Container) async {
        stopRequests.remove(container.id)
        beginTransition(container.id, .starting)
        await perform(["start", container.id], transitioning: [container.id], context: .generic(actionTitle: String(localized: "Couldn’t Start the Container")))
    }

    func stop(_ container: Container) async {
        markManaged(container.id)
        stopRequests.insert(container.id)
        beginTransition(container.id, .stopping)
        await perform(["stop", container.id], transitioning: [container.id], context: .generic(actionTitle: String(localized: "Couldn’t Stop the Container")))
    }

    func kill(_ container: Container) async {
        markManaged(container.id)
        beginTransition(container.id, .stopping)
        await perform(["kill", container.id], transitioning: [container.id], context: .generic(actionTitle: String(localized: "Couldn’t Stop the Container")))
    }

    func delete(_ container: Container) async {
        await perform(["delete", container.id], context: .deleteContainer(id: container.id))
    }

    func prune() async {
        await perform(["prune"], context: .generic(actionTitle: String(localized: "Couldn’t Delete the Stopped Containers")))
    }

    func markManaged(_ id: String) { recentlyManaged.insert(id) }

    func consumeManaged(_ id: String) -> Bool {
        recentlyManaged.remove(id) != nil
    }

    /// Runs a container the way Docker would: new volumes start with the image’s own files, and
    /// containers on the same network find each other by name. Returns the container’s name.
    @discardableResult
    func run(_ requested: RunConfiguration) async throws -> String {
        var configuration = requested
        if configuration.name.isEmpty {
            configuration.name = RunConfiguration.suggestedName(forImage: configuration.image, existing: Set(containers.map(\.id)))
        }
        try await fillNewVolumes(of: configuration)
        var hostsFile: String?
        let mountsHosts = configuration.volumes.contains { $0.text.contains(":/etc/hosts") }
        if configuration.network != "none", !mountsHosts {
            hostsFile = try HostsFiles.create(
                serviceNames: [configuration.name] + RunConfiguration.list(configuration.aliases),
                networks: [configuration.network.isEmpty ? "default" : configuration.network],
                project: configuration.project.isEmpty ? nil : configuration.project,
                extraHosts: configuration.extraHosts.map(\.text),
                among: containers
            )
        }
        _ = try await client.data(for: configuration.arguments(hostsFile: hostsFile))
        await refresh()
        return configuration.name
    }

    private func fillNewVolumes(of configuration: RunConfiguration) async throws {
        let mounts = configuration.volumes.map { $0.text.split(separator: ":").map(String.init) }
            .filter { $0.count > 1 && !ComposePath.isLocal($0[0]) }
        guard !mounts.isEmpty else { return }
        var existing = Set(try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]).map(\.id))
        let missing = mounts.filter { existing.insert($0[0]).inserted }
        guard !missing.isEmpty else { return }
        var platform = configuration.platform == .intel ? "linux/amd64" : nil
        let reference = ImageName.withDefaultTag(configuration.image)
        let isLocal = await client.localImages().contains { ImageName.short($0.configuration.name) == ImageName.short(reference) }
        if !isLocal { platform = try await client.pullImage(configuration.image, platform: platform) }
        for mount in missing {
            _ = try await client.data(for: ["volume", "create", mount[0]])
            try await client.fillNewVolume(mount[0], fromImage: configuration.image, at: mount[1], platform: platform)
        }
    }

    func commit(_ container: Container, to reference: String) async throws {
        _ = try await client.data(for: ["commit", container.id, reference])
    }

    /// Gives space freed inside a running container back to the Mac.
    func reclaimSpace(_ container: Container) async throws {
        _ = try await client.data(for: ["clean", container.id])
    }

    /// Deletes a stack with everything that was created for it. Its volumes hold data, so they only
    /// go when asked.
    func deleteStack(_ stack: Stack, includingVolumes: Bool) async {
        await stop(stoppableIDs(of: stack.containers))
        await delete(stack.memberIDs)
        guard issue == nil else { return }
        let belongs = { (labels: [String: String]) in labels[Container.projectLabelKey] == stack.name }
        do {
            for network in try await client.decode([Network].self, from: ["network", "ls", "--format", "json"]) where belongs(network.configuration.labels) {
                _ = try await client.data(for: ["network", "delete", network.id])
            }
            if includingVolumes {
                for volume in try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]) where belongs(volume.configuration.labels) {
                    _ = try await client.data(for: ["volume", "delete", volume.id])
                }
            }
        } catch {
            issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Delete All of the Stack")))
        }
    }

    func export(_ container: Container, to url: URL) async throws {
        _ = try await client.data(for: ["export", container.id, "--output", url.path])
    }

    func restart(_ container: Container) async {
        markManaged(container.id)
        stopRequests.remove(container.id)
        beginTransition(container.id, .restarting)
        let context = IssueMapper.Context.generic(actionTitle: String(localized: "Couldn’t Restart the Container"))
        await perform(["stop", container.id], transitioning: [container.id], context: context)
        guard !stopRequests.contains(container.id) else { return }
        beginTransition(container.id, .restarting)
        await perform(["start", container.id], transitioning: [container.id], context: context)
    }

    // Bulk actions for multi-select and Compose groups: run all, refresh once, surface the first error.
    func start(_ ids: [String]) async {
        stopRequests.subtract(ids)
        ids.forEach { beginTransition($0, .starting) }
        await performBulk(inStartOrder(ids).map { ["start", $0] }) { _ in
            .generic(actionTitle: String(localized: "Couldn’t Start the Container"))
        }
    }
    func delete(_ ids: [String]) async {
        await performBulk(ids.map { ["delete", $0] }) { .deleteContainer(id: $0) }
    }
    func stop(_ ids: [String]) async {
        stopRequests.formUnion(ids)
        ids.forEach { markManaged($0); beginTransition($0, .stopping) }
        await performBulk(inStartOrder(ids).reversed().map { ["stop", $0] }) { _ in
            .generic(actionTitle: String(localized: "Couldn’t Stop the Container"))
        }
    }
    func restart(_ ids: [String]) async {
        stopRequests.subtract(ids)
        ids.forEach { markManaged($0); beginTransition($0, .restarting) }
        await performBulk(inStartOrder(ids).reversed().map { ["stop", $0] } + inStartOrder(ids).map { ["start", $0] }) { _ in
            .generic(actionTitle: String(localized: "Couldn’t Restart the Container"))
        }
    }

    private func performBulk(_ commands: [[String]], context: (String) -> IssueMapper.Context) async {
        var firstIssue: RuntimeIssue?
        for command in commands {
            if command.first == "start", let id = command.last, stopRequests.contains(id) { continue }
            // Each has the whole time to itself, however many there are.
            commands.compactMap(\.last).forEach(extendDeadline)
            do {
                _ = try await client.data(for: command)
                if command.first == "start", let id = command.last { markStarted(id) }
            } catch {
                if let id = command.last { clearTransition(id) }
                if firstIssue == nil {
                    firstIssue = IssueMapper.issue(for: error, context: context(command.last ?? ""))
                }
            }
        }
        if let firstIssue { issue = firstIssue }
        await refresh()
    }

    private func perform(_ arguments: [String], transitioning ids: [String] = [], context: IssueMapper.Context) async {
        do {
            _ = try await client.data(for: arguments)
            if arguments.first == "start" { ids.forEach(markStarted) }
            await refresh()
        } catch {
            ids.forEach { clearTransition($0) }
            issue = IssueMapper.issue(for: error, context: context)
        }
    }
}
