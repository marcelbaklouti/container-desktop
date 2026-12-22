import Foundation
import Observation

@Observable
@MainActor
final class ComposeLauncher {
    enum Phase: Equatable {
        case waiting
        case pulling(CommandProgress?)
        case building(CommandProgress?)
        case waitingFor(String)
        case starting
        case running
        case completed
        case failed(String)
    }

    enum Preparation: Equatable {
        case none
        case checkingBuilder
        case startingBuilder(CommandProgress?)
        case ready
        case failed(String)
    }

    struct Options: Equatable {
        var pullsNewerImages = false
        var rebuildsImages = false
        /// Containers of services that are no longer in the file.
        var removedContainers: [String] = []
    }

    struct ServiceProgress: Identifiable {
        let id: String
        let name: String
        var phase: Phase
    }

    private(set) var progress: [ServiceProgress] = []
    private(set) var preparation: Preparation = .none
    private(set) var isLaunching = false
    private(set) var finished = false
    private(set) var isCancelled = false

    private var cancelStep: (() -> Void)?

    private let client: any RuntimeClient

    init(client: any RuntimeClient = ContainerCLI()) {
        self.client = client
    }

    var runningCount: Int {
        progress.count { $0.phase == .running || $0.phase == .completed }
    }

    var failedCount: Int {
        progress.reduce(0) { count, item in
            if case .failed = item.phase { return count + 1 }
            return count
        }
    }

    /// Ends a download, build, or wait at once. A container that is being replaced is finished first, so none gets lost.
    func cancel() {
        guard isLaunching else { return }
        isCancelled = true
        cancelStep?()
    }

    private func cancellable<Value: Sendable>(_ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        guard !isCancelled else { throw CancellationError() }
        let step = Task { try await operation() }
        cancelStep = { step.cancel() }
        defer { cancelStep = nil }
        return try await step.value
    }

    /// `retrying` starts only what failed before and leaves the rest running.
    func launch(_ project: ComposeProject, options: Options = Options(), retrying: Bool = false) async {
        guard !isLaunching else { return }
        let kept = retrying ? progress.filter { $0.phase == .running || $0.phase == .completed } : []
        isLaunching = true
        finished = false
        isCancelled = false
        preparation = .none
        defer {
            isLaunching = false
            finished = !isCancelled
        }

        let order = project.runOrder()
        progress = order.map { service in
            kept.first { $0.id == service.name } ?? ServiceProgress(id: service.name, name: service.name, phase: .waiting)
        }
        let isKept = { (service: ComposeService) in kept.contains { $0.id == service.name } }

        var context = ComposeRunContext()
        context.defaultCPUs = UserDefaults.standard.string(forKey: "defaultCPUs") ?? ""
        context.defaultMemory = UserDefaults.standard.string(forKey: "defaultMemory") ?? ""
        if UserDefaults.standard.bool(forKey: "defaultsToMacTimeZone") { context.defaultTimeZone = TimeZone.current.identifier }
        var newVolumes: Set<String> = []
        do {
            context.grantFiles = try writeGrants(of: project)
            context.volumeNames = try await createVolumes(of: project, created: &newVolumes)
            try await createNetworks(of: project)
        } catch {
            for index in progress.indices where !isKept(order[index]) { progress[index].phase = .failed(Self.message(for: error)) }
            return
        }

        let localReferences = Set(await client.localImages().map(\.configuration.name))
        let toBuild = Set(order.filter { service in
            !isKept(service) && service.build != nil && (options.rebuildsImages || service.pullPolicy == .build || !hasLocalImage(service, project: project, references: localReferences))
        }.map(\.name))
        if !toBuild.isEmpty { try? await cancellable { await self.prepareBuilder() } }
        let toPull = order.filter { service in
            guard !isKept(service), service.build == nil, service.pullPolicy != .never else { return false }
            return options.pullsNewerImages || service.pullPolicy == .always || !hasLocalImage(service, project: project, references: localReferences)
        }
        let platforms = (try? await cancellable { await self.pullImages(toPull, project: project, references: localReferences) }) ?? [:]

        for index in order.indices {
            if isCancelled { break }
            if case .failed = progress[index].phase { continue }
            if isKept(order[index]) { continue }
            var service = order[index]
            if service.platform == nil { service.platform = platforms[service.name] ?? nil }
            do {
                try requireDependencies(of: service)
                guard service.image != nil || service.build != nil else {
                    throw ComposeError(message: String(localized: "The service has neither an image nor a build configuration."))
                }
                if toBuild.contains(service.name) {
                    if case let .failed(reason) = preparation { throw ComposeError(message: reason) }
                    progress[index].phase = .building(nil)
                    let build = service, grantFiles = context.grantFiles
                    try await cancellable {
                        try await self.runBuild(for: build, in: project, grantFiles: grantFiles, ignoringCache: options.rebuildsImages, at: index)
                    }
                }
                let waiting = service
                try await cancellable { try await self.waitForDependencies(of: waiting, in: project, at: index) }
                progress[index].phase = .starting
                try await start(service, in: project, context: context, newVolumes: &newVolumes)
                progress[index].phase = .running
            } catch {
                progress[index].phase = isCancelled ? .waiting : .failed(Self.message(for: error))
            }
        }
        // A volume no service got to use would count as existing next time and never get the image’s files.
        for volume in newVolumes { _ = try? await client.data(for: ["volume", "delete", volume]) }
        guard !isCancelled else { return }
        for id in options.removedContainers {
            _ = try? await client.data(for: ["stop", id])
            _ = try? await client.data(for: ["delete", id])
        }
        await reportEarlyExits(of: order, in: project)
    }

    private static func message(for error: any Error) -> String {
        (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
    }

    // MARK: Project resources

    private func writeGrants(of project: ComposeProject) throws -> [String: String] {
        var sources = Dictionary(project.enabledServices.flatMap(\.grants).map { ($0.name, $0.source) }, uniquingKeysWith: { first, _ in first })
        for name in project.enabledServices.flatMap({ $0.build?.secrets ?? [] }) { sources["secrets/\(name)"] = project.secrets[name] }
        let directory = AppSupport.directory.appending(path: "Stacks/\(project.name)", directoryHint: .isDirectory)
        var paths: [String: String] = [:]
        for (name, source) in sources {
            switch source {
            case let .file(path):
                guard FileManager.default.fileExists(atPath: path) else {
                    throw ComposeError(message: String(localized: "The file \(path) for “\(name)” doesn’t exist."))
                }
                paths[name] = path
            case let .content(content):
                let file = directory.appending(path: name.replacing("/", with: "-"))
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try Data(content.utf8).write(to: file)
                paths[name] = file.path
            }
        }
        return paths
    }

    private func createVolumes(of project: ComposeProject, created: inout Set<String>) async throws -> [String: String] {
        let used = project.usedVolumes
        guard !used.isEmpty else { return [:] }
        let existing = (try? await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"])) ?? []
        let names = Set(existing.map(\.id))
        var result: [String: String] = [:]
        for volume in used {
            if volume.isExternal {
                guard names.contains(volume.name) else {
                    throw ComposeError(message: String(localized: "The external volume “\(volume.name)” doesn’t exist. Create it first."))
                }
            } else if !names.contains(volume.name) {
                // Stacks launched before 1.8.0 used the name without the project; keep their data.
                if let earlier = existing.first(where: { $0.id == volume.key }), earlier.configuration.labels[Container.projectLabelKey] == nil,
                   volume.name == "\(project.name)_\(volume.key)" {
                    result[volume.key] = earlier.id
                    continue
                }
                var labels = volume.labels
                labels[Container.projectLabelKey] = project.name
                labels["com.docker.compose.volume"] = volume.key
                try await createToleratingExisting(["volume", "create"] + Self.labelArguments(labels) + [volume.name])
                created.insert(volume.name)
            }
            result[volume.key] = volume.name
        }
        return result
    }

    private func createNetworks(of project: ComposeProject) async throws {
        for network in project.usedNetworks {
            if network.isExternal {
                let existing = (try? await client.decode([Network].self, from: ["network", "ls", "--format", "json"])) ?? []
                guard existing.contains(where: { $0.id == network.name }) else {
                    throw ComposeError(message: String(localized: "The external network “\(network.name)” doesn’t exist. Create it first."))
                }
                continue
            }
            var arguments = ["network", "create"] + Self.labelArguments([Container.projectLabelKey: project.name, "com.docker.compose.network": network.key])
            if network.isInternal { arguments.append("--internal") }
            for subnet in network.subnets { arguments += [subnet.contains(":") ? "--subnet-v6" : "--subnet", subnet] }
            try await createToleratingExisting(arguments + [network.name])
        }
    }

    private static func labelArguments(_ labels: [String: String]) -> [String] {
        labels.sorted { $0.key < $1.key }.flatMap { ["--label", "\($0.key)=\($0.value)"] }
    }

    // MARK: Images

    /// Pulls every missing image at once and returns the platform of those that only exist for Intel.
    private func pullImages(_ services: [ComposeService], project: ComposeProject, references: Set<String>) async -> [String: String?] {
        for service in services { setPhase(.pulling(nil), for: service.name) }
        let client = client
        return await withTaskGroup(of: (ComposeService, Result<String?, any Error>).self) { group in
            for service in services {
                guard let image = service.image else { continue }
                group.addTask {
                    do { return (service, .success(try await client.pullImage(image, platform: service.platform) { progress in
                        await self.setPhase(.pulling(progress), for: service.name)
                    })) }
                    catch { return (service, .failure(error)) }
                }
            }
            var platforms: [String: String?] = [:]
            for await (service, result) in group {
                switch result {
                case let .success(platform):
                    platforms[service.name] = platform
                    setPhase(.waiting, for: service.name)
                case let .failure(error):
                    // A failed pull only matters when there is no local copy to run instead.
                    let hasCopy = hasLocalImage(service, project: project, references: references)
                    setPhase(hasCopy || isCancelled ? .waiting : .failed(Self.message(for: error)), for: service.name)
                }
            }
            return platforms
        }
    }

    private func setPhase(_ phase: Phase, for name: String) {
        guard let index = progress.firstIndex(where: { $0.id == name }) else { return }
        progress[index].phase = phase
    }

    // MARK: Starting

    private func requireDependencies(of service: ComposeService) throws {
        for dependency in service.dependsOn where dependency.isRequired {
            if case .failed? = progress.first(where: { $0.id == dependency.service })?.phase {
                throw ComposeError(message: String(localized: "Didn’t start — \(dependency.service) failed."))
            }
        }
    }

    private func waitForDependencies(of service: ComposeService, in project: ComposeProject, at index: Int) async throws {
        for dependency in service.dependsOn {
            guard let target = project.enabledServices.first(where: { $0.name == dependency.service }) else { continue }
            let id = target.containerIdentifier(in: project)
            switch dependency.condition {
            case .started: continue
            case .healthy:
                guard let check = target.healthCheck else { continue }
                progress[index].phase = .waitingFor(dependency.service)
                if await !HealthProbe.waitUntilHealthy(check, in: id, client: client), dependency.isRequired {
                    throw ComposeError(message: String(localized: "Didn’t start — \(dependency.service) isn’t healthy. Check its logs."))
                }
            case .completed:
                progress[index].phase = .waitingFor(dependency.service)
                while try await containers().first(where: { $0.id == id })?.isRunning == true { try await Task.sleep(for: .seconds(1)) }
                if let exit = await ContainerExit.read(id, client: client), exit.code != 0, dependency.isRequired {
                    throw ComposeError(message: String(localized: "Didn’t start — \(dependency.service) ended with exit code \(exit.code)."))
                }
            }
        }
    }

    private func containers() async throws -> [Container] {
        try await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])
    }

    /// Re-creates the container so relaunching is repeatable — only once its image is ready, so a
    /// failed build or pull leaves the previous one running.
    private func start(_ service: ComposeService, in project: ComposeProject, context: ComposeRunContext, newVolumes: inout Set<String>) async throws {
        let identifier = service.containerIdentifier(in: project)
        let existing = (try? await containers()) ?? []
        if let other = existing.first(where: { $0.id == identifier }), other.project != project.name {
            throw ComposeError(message: String(localized: "Another container is already named “\(identifier)”. Delete it, or change container_name in the Compose file."))
        }
        for mount in service.mounts {
            if case let .bind(path) = mount.source, !FileManager.default.fileExists(atPath: path) {
                try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            }
            guard let key = project.volumeKey(of: mount, in: service), let volume = context.volumeNames[key], newVolumes.contains(volume) else { continue }
            if mount.copiesImageContent, let image = service.imageTag(in: project) {
                try await client.fillNewVolume(volume, fromImage: image, at: mount.target, platform: service.platform)
            }
            newVolumes.remove(volume)
        }
        for previous in existing where previous.project == project.name && (previous.serviceName == service.name || previous.id == identifier) {
            _ = try? await client.data(for: ["stop", previous.id])
            _ = try? await client.data(for: ["delete", previous.id])
        }

        var context = context
        if !service.isNetworkDisabled, !service.mounts.contains(where: { $0.target == "/etc/hosts" }) {
            let networks = service.networks.compactMap { attachment in project.networks.first { $0.key == attachment.network }?.name }
            context.hostsFile = try HostsFiles.create(
                serviceNames: [identifier, service.name] + service.networks.flatMap(\.aliases) + [service.hostname].compactMap(\.self),
                networks: networks, project: project.name, extraHosts: service.extraHosts,
                among: existing.filter { $0.project != project.name || $0.serviceName != service.name }
            )
        }
        _ = try await client.data(for: project.runArguments(for: service, context: context))
    }

    /// A container that ends right after it starts looks launched; this shows what really happened.
    private func reportEarlyExits(of order: [ComposeService], in project: ComposeProject) async {
        guard progress.contains(where: { $0.phase == .running }) else { return }
        try? await Task.sleep(for: .seconds(1))
        guard let current = try? await containers() else { return }
        for service in order {
            let id = service.containerIdentifier(in: project)
            guard let index = progress.firstIndex(where: { $0.id == service.name }), progress[index].phase == .running,
                  let container = current.first(where: { $0.id == id }), !container.isRunning else { continue }
            let exit = await ContainerExit.read(id, client: client)
            guard let exit, exit.code != 0 else {
                progress[index].phase = .completed
                continue
            }
            let log = (try? await client.data(for: ["logs", "-n", "5", id])).map { String(decoding: $0, as: UTF8.self) } ?? ""
            let lastLine = log.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
            progress[index].phase = .failed(String(localized: "Ended with exit code \(exit.code). \(lastLine)"))
        }
    }

    /// Builds run only after the builder container is up. Its first start pulls the builder image,
    /// so the stream keeps the preparation row honest instead of looking hung.
    private func prepareBuilder() async {
        preparation = .checkingBuilder
        if (try? await client.builderIsRunning()) == true {
            preparation = .ready
            return
        }
        preparation = .startingBuilder(nil)
        do {
            try await client.run(["builder", "start"]) { progress in
                await self.showBuilderStart(progress)
            }
            preparation = .ready
        } catch {
            preparation = .failed((error as? RuntimeError)?.localizedMessage ?? error.localizedDescription)
        }
    }

    private func runBuild(for service: ComposeService, in project: ComposeProject, grantFiles: [String: String], ignoringCache: Bool, at index: Int) async throws {
        var inlineDockerfile: URL?
        if let content = service.build?.inlineDockerfile {
            let file = FileManager.default.temporaryDirectory.appending(path: "Dockerfile-\(UUID().uuidString)")
            try content.write(to: file, atomically: true, encoding: .utf8)
            inlineDockerfile = file
        }
        defer { if let inlineDockerfile { try? FileManager.default.removeItem(at: inlineDockerfile) } }
        guard let arguments = service.buildArguments(in: project, inlineDockerfile: inlineDockerfile?.path, grantFiles: grantFiles, ignoringCache: ignoringCache) else { return }
        try await client.run(arguments) { progress in
            await self.setPhase(.building(progress), for: service.name)
        }
    }

    private func showBuilderStart(_ progress: CommandProgress) {
        preparation = .startingBuilder(progress)
    }

    private nonisolated func hasLocalImage(_ service: ComposeService, project: ComposeProject, references: Set<String>) -> Bool {
        guard let tag = service.imageTag(in: project) else { return false }
        let withDefaultTag = ImageName.withDefaultTag(tag)
        return references.contains { reference in
            reference == tag || reference == withDefaultTag || reference.hasSuffix("/\(withDefaultTag)")
        }
    }

    /// Creates a project resource, tolerating the "already exists" error so re-launching
    /// a stack is idempotent, but surfacing any other failure (e.g. daemon down).
    private func createToleratingExisting(_ arguments: [String]) async throws {
        do {
            _ = try await client.data(for: arguments)
        } catch let RuntimeError.commandFailed(_, _, message)
            where message.localizedCaseInsensitiveContains("already exists") {
        }
    }
}
