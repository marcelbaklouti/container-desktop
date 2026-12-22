import Foundation
import Observation

nonisolated struct MigrationFailure: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

nonisolated private struct DockerDiskUsage: Decodable, Sendable {
    nonisolated struct VolumeEntry: Decodable, Sendable {
        let name: String
        let size: String?

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case size = "Size"
        }
    }

    let volumes: [VolumeEntry]?

    enum CodingKeys: String, CodingKey {
        case volumes = "Volumes"
    }
}

@Observable
@MainActor
final class DockerMigrator {
    enum Phase: Equatable {
        case waiting
        case transferringImage
        case copyingVolume(String)
        case creating
        case switchingOver
        case done
        case skipped(String)
        case failed(String)
    }

    struct Item: Identifiable {
        let id: String
        let name: String
        /// Nil for a volume that no container uses.
        let image: String?
        let project: String?
        var phase: Phase
        var notes: [String]
    }

    nonisolated static let migrationLabelKey = "desktop.container.migrated-from"
    nonisolated static let helperImage = "alpine:3"

    private(set) var availability: DockerAvailability = .notInstalled
    private(set) var candidates: [DockerContainer] = []
    private(set) var volumeSizes: [String: String] = [:]
    private(set) var loadError: String?
    private(set) var items: [Item] = []
    private(set) var isMigrating = false
    private(set) var finished = false
    var stopOriginals = true

    private let docker: DockerCLI
    private let client: any RuntimeClient
    private(set) var cancelRequested = false
    /// Volumes copied by this run. Containers that share one don’t copy it twice.
    private var copiedVolumes: Set<String> = []

    init(client: any RuntimeClient = ContainerCLI(), docker: DockerCLI = DockerCLI()) {
        self.client = client
        self.docker = docker
    }

    var doneCount: Int {
        items.filter { $0.phase == .done }.count
    }

    var failedCount: Int {
        items.reduce(0) { count, item in
            if case .failed = item.phase { return count + 1 }
            return count
        }
    }

    var skippedCount: Int { items.count - doneCount - failedCount }

    /// Volumes with a name that no container uses. They hold data that is easy to forget before Docker is removed.
    var looseVolumes: [String] {
        let used = Set(candidates.flatMap(\.namedVolumeMounts).compactMap(\.name))
        return volumeSizes.keys.filter { !used.contains($0) && $0.wholeMatch(of: /[0-9a-f]{64}/) == nil }.sorted()
    }

    func cancel() {
        cancelRequested = true
    }

    func loadCandidates() async {
        availability = await docker.availability()
        guard availability == .ready else {
            candidates = []
            return
        }
        loadError = nil
        do {
            await loadVolumeSizes()
            let output = try await docker.data(for: ["ps", "-aq"])
            let ids = String(decoding: output, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
                .map(String.init)
            guard !ids.isEmpty else {
                candidates = []
                return
            }
            candidates = try await docker.decode([DockerContainer].self, from: ["inspect"] + ids)
                .sorted { $0.displayName < $1.displayName }
        } catch {
            candidates = []
            loadError = Self.message(for: error)
        }
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case let failure as MigrationFailure: failure.message
        case let error as DockerError: error.localizedMessage
        default: (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        }
    }

    func migrate(_ containers: [DockerContainer], volumes: [String] = []) async {
        guard !isMigrating, !(containers.isEmpty && volumes.isEmpty) else { return }
        let selected = StartOrder.sorted(containers) { $0.config.labels ?? [:] }
        isMigrating = true
        finished = false
        cancelRequested = false
        copiedVolumes = []
        items = selected.map { Item(id: $0.id, name: $0.displayName, image: $0.config.image, project: $0.project, phase: .waiting, notes: []) }
            + volumes.map { Item(id: "volume:\($0)", name: $0, image: nil, project: nil, phase: .waiting, notes: []) }

        let existing = (try? await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])) ?? []
        var localReferences = Set(((try? await client.decode([ContainerImage].self, from: ["image", "ls", "--format", "json"])) ?? []).map(\.configuration.name))

        for index in items.indices {
            if cancelRequested {
                for rest in index..<items.count where items[rest].phase == .waiting {
                    items[rest].phase = .skipped(String(localized: "Cancelled"))
                }
                break
            }
            do {
                if index < selected.count {
                    try await migrateOne(selected[index], at: index, existing: existing, localReferences: &localReferences)
                } else {
                    try await copyVolumes([items[index].name], at: index, localReferences: &localReferences)
                    items[index].phase = .done
                }
            } catch is CancellationError {
                items[index].phase = .skipped(String(localized: "Cancelled"))
            } catch {
                items[index].phase = .failed(Self.message(for: error))
            }
        }

        isMigrating = false
        finished = true
    }

    private func migrateOne(_ container: DockerContainer, at index: Int, existing: [Container], localReferences: inout Set<String>) async throws {
        let name = container.displayName

        if let match = existing.first(where: { $0.id == name }) {
            if match.configuration.labels[Self.migrationLabelKey] == "docker" {
                items[index].phase = .skipped(String(localized: "Already migrated"))
            } else {
                items[index].phase = .failed(String(localized: "A container named “\(name)” already exists here."))
            }
            return
        }

        let imageInfo = try? await docker.decode([DockerImage].self, from: ["image", "inspect", container.config.image]).first

        items[index].phase = .transferringImage
        try await ensureImage(container.config.image, info: imageInfo, at: index, localReferences: &localReferences)

        let volumes = container.namedVolumeMounts.compactMap(\.name)
        try await checkForConflicts(volumes)
        if !volumes.isEmpty { try await ensureHelperImages(localReferences: &localReferences) }
        guard !cancelRequested else { throw CancellationError() }

        // Data is only complete once nothing writes to it anymore, so the original stops before the copy.
        let movesOver = container.isRunning && stopOriginals
        if movesOver {
            items[index].phase = .switchingOver
            _ = try await docker.data(for: ["stop", container.id])
        }
        let alreadyCopied = copiedVolumes
        var isCreated = false
        do {
            try await copyVolumes(volumes, at: index, localReferences: &localReferences)
            try await create(container, imageInfo: imageInfo, existing: existing, at: index)
            isCreated = true
            if movesOver {
                items[index].phase = .switchingOver
                _ = try await client.data(for: ["start", name])
            }
        } catch {
            // Leaves nothing half done behind, so trying again starts clean, and Docker runs as before.
            if isCreated { _ = try? await client.data(for: ["delete", "--force", name]) }
            for volume in copiedVolumes.subtracting(alreadyCopied) { _ = try? await client.data(for: ["volume", "delete", volume]) }
            copiedVolumes = alreadyCopied
            if movesOver {
                _ = try? await docker.data(for: ["start", container.id])
                items[index].notes.append(String(localized: "The original runs in Docker again."))
            }
            throw error
        }

        if movesOver {
            try? await Task.sleep(for: .seconds(1))
            let current = try? await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])
            if current?.first(where: { $0.id == name })?.isRunning == false {
                items[index].notes.append(String(localized: "It ended right after it started. Its logs say why."))
            }
        } else if container.isRunning {
            items[index].notes.append(String(localized: "Not started yet, because the original still runs in Docker. Stop that one, then start this one."))
        }
        items[index].phase = .done
    }

    private func create(_ container: DockerContainer, imageInfo: DockerImage?, existing: [Container], at index: Int) async throws {
        items[index].phase = .creating
        let project = container.project
        for network in container.customNetworks {
            let labels = project.map { ["--label", "\(Container.projectLabelKey)=\($0)"] } ?? []
            do {
                _ = try await client.data(for: ["network", "create"] + labels + [network])
            } catch let RuntimeError.commandFailed(_, _, message) where message.localizedCaseInsensitiveContains("already exists") {}
        }
        let current = (try? await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])) ?? existing
        let hostsFile = container.hostConfig.networkMode == "none" ? nil : try HostsFiles.create(
            serviceNames: [container.displayName] + container.networkAliases,
            networks: container.customNetworks.isEmpty ? ["default"] : container.customNetworks,
            project: project, extraHosts: container.extraHosts, among: current
        )
        let plan = Self.createArguments(for: container, imageDefaults: imageInfo, hostsFile: hostsFile)
        items[index].notes.append(contentsOf: plan.notes)
        do {
            _ = try await client.data(for: plan.arguments)
        } catch let RuntimeError.commandFailed(_, _, message) where message.contains("invalid label format") {
            let essential = Self.createArguments(for: container, imageDefaults: imageInfo, essentialLabelsOnly: true, hostsFile: hostsFile)
            _ = try await client.data(for: essential.arguments)
            items[index].notes.append(String(localized: "Some of its labels couldn’t be kept."))
        }
    }

    private func ensureImage(_ reference: String, info: DockerImage?, at index: Int, localReferences: inout Set<String>) async throws {
        if Self.imageIsPresent(reference, in: localReferences) {
            return
        }
        if let size = info?.size {
            try ensureScratchCapacity(bytes: size)
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("DockerMigration", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let tar = scratch.appendingPathComponent("image.tar")

        var transferred = false
        if (try? await docker.data(for: ["save", reference, "-o", tar.path])) != nil {
            do {
                _ = try await client.data(for: ["image", "load", "-i", tar.path])
                transferred = true
            } catch {
                if (try? await client.data(for: ["image", "load", "--force", "-i", tar.path])) != nil {
                    transferred = true
                }
            }
        }

        if !transferred {
            guard info?.isRegistryResolvable == true else {
                throw MigrationFailure(String(localized: "The image “\(reference)” exists only in Docker and couldn’t be copied."))
            }
            try await client.pullImage(reference)
            items[index].notes.append(String(localized: "The image was downloaded again."))
        }
        localReferences.insert(Self.canonicalReference(reference))
    }

    /// A volume that is already here may hold newer data, so nothing is ever copied over it.
    private func checkForConflicts(_ names: [String]) async throws {
        guard !names.isEmpty else { return }
        let existing = try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"])
        for name in names where !copiedVolumes.contains(name) && existing.contains(where: { $0.id == name }) {
            throw MigrationFailure(String(localized: "A volume named “\(name)” already exists here, and its data stays untouched. Delete it first if you want Docker’s data instead."))
        }
    }

    private func copyVolumes(_ names: [String], at index: Int, localReferences: inout Set<String>) async throws {
        try await checkForConflicts(names)
        for name in names where !copiedVolumes.contains(name) {
            guard !cancelRequested else { throw CancellationError() }
            try await ensureHelperImages(localReferences: &localReferences)
            items[index].phase = .copyingVolume(name)
            _ = try await client.data(for: ["volume", "create", name])
            do {
                try await copyVolume(name, at: index)
                copiedVolumes.insert(name)
            } catch {
                _ = try? await client.data(for: ["volume", "delete", name])
                throw error
            }
        }
    }

    private func copyVolume(_ name: String, at index: Int) async throws {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("DockerMigration", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        _ = try await docker.data(for: [
            "run", "--rm",
            "-v", "\(name):/src:ro",
            "-v", "\(scratch.path):/out",
            Self.helperImage,
            "tar", "-cf", "/out/volume.tar", "-C", "/src", ".",
        ])
        let tar = scratch.appendingPathComponent("volume.tar")
        let copiedBytes = (try? FileManager.default.attributesOfItem(atPath: tar.path)[.size] as? Int) ?? nil
        _ = try await client.data(for: [
            "run", "--rm",
            "-v", "\(name):/dst",
            "-v", "\(scratch.path):/tar",
            "--",
            Self.helperImage,
            "/bin/sh", "-c", "rmdir /dst/lost+found 2>/dev/null; tar -xf /tar/volume.tar -C /dst",
        ])
        if let copiedBytes {
            let formatted = ByteCountFormatStyle(style: .file).format(Int64(copiedBytes))
            items[index].notes.append(String(localized: "Copied volume “\(name)” (\(formatted))."))
        }
    }

    private func ensureHelperImages(localReferences: inout Set<String>) async throws {
        try await ensureHelperImage(localReferences: &localReferences)
        try await ensureDockerHelperImage()
    }

    private func ensureHelperImage(localReferences: inout Set<String>) async throws {
        guard !Self.imageIsPresent(Self.helperImage, in: localReferences) else { return }
        _ = try await client.data(for: ["image", "pull", Self.helperImage])
        localReferences.insert(Self.canonicalReference(Self.helperImage))
    }

    private func ensureDockerHelperImage() async throws {
        if (try? await docker.data(for: ["image", "inspect", Self.helperImage])) != nil { return }
        _ = try await docker.data(for: ["pull", Self.helperImage])
    }

    private func ensureScratchCapacity(bytes: Int) throws {
        let values = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let available = values?.volumeAvailableCapacityForImportantUsage else { return }
        let required = Int64(bytes) + 500_000_000
        if available < required {
            let needed = ByteCountFormatStyle(style: .file).format(required)
            throw MigrationFailure(String(localized: "There isn’t enough free disk space. The copy needs about \(needed) for a moment."))
        }
    }

    private func loadVolumeSizes() async {
        guard let usage = try? await docker.decode(DockerDiskUsage.self, from: ["system", "df", "-v", "--format", "json"]) else { return }
        volumeSizes = Dictionary(uniqueKeysWithValues: (usage.volumes ?? []).compactMap { entry in
            entry.size.map { (entry.name, DockerSize.localized($0)) }
        })
    }

    /// Docker Desktop reports bind sources as paths inside its Linux VM, where the Mac's
    /// filesystem is mounted at /host_mnt — strip that prefix to get back to the host path.
    nonisolated static func normalizedHostPath(_ source: String) -> String {
        source.hasPrefix("/host_mnt/") ? String(source.dropFirst("/host_mnt".count)) : source
    }

    /// Apple's runtime canonicalizes references on load (`alpine:latest` becomes
    /// `docker.io/library/alpine:latest`), so presence checks normalize the same way.
    nonisolated static func canonicalReference(_ reference: String) -> String {
        let withTag = ImageName.withDefaultTag(reference)
        let firstSegment = withTag.split(separator: "/").first.map(String.init) ?? withTag
        let hasRegistry = firstSegment.contains(".") || firstSegment.contains(":") || firstSegment == "localhost"
        if !withTag.contains("/") { return "docker.io/library/\(withTag)" }
        if !hasRegistry { return "docker.io/\(withTag)" }
        return withTag
    }

    nonisolated static func imageIsPresent(_ reference: String, in references: Set<String>) -> Bool {
        let canonical = canonicalReference(reference)
        return references.contains(reference) || references.contains(canonical)
    }

    nonisolated static func createArguments(for container: DockerContainer, imageDefaults: DockerImage?, essentialLabelsOnly: Bool = false, hostsFile: String? = nil) -> (arguments: [String], notes: [String]) {
        var args = ["create", "--name", container.displayName]
        var notes: [String] = []

        let defaultEnvironment = Set(imageDefaults?.config.env ?? [])
        for pair in container.config.env ?? [] where !defaultEnvironment.contains(pair) {
            args += ["-e", pair]
        }

        for (spec, bindings) in (container.hostConfig.portBindings ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let bindings, !bindings.isEmpty else { continue }
            let parts = spec.split(separator: "/", maxSplits: 1)
            let containerPort = String(parts.first ?? "")
            let proto = parts.count > 1 ? String(parts[1]) : "tcp"
            for binding in bindings {
                guard let hostPort = binding.hostPort, !hostPort.isEmpty else { continue }
                var mapping = ""
                if let ip = binding.hostIP, !ip.isEmpty, ip != "0.0.0.0", ip != "::" {
                    mapping += "\(ip):"
                }
                mapping += "\(hostPort):\(containerPort)"
                if proto == "udp" { mapping += "/udp" }
                args += ["-p", mapping]
            }
        }

        for mount in container.mounts {
            switch mount.type {
            case "volume":
                guard let volumeName = mount.name else { continue }
                var spec = "\(volumeName):\(mount.destination)"
                if mount.rw == false { spec += ":ro" }
                args += ["-v", spec]
            case "bind":
                guard let source = mount.source else { continue }
                let hostPath = normalizedHostPath(source)
                guard FileManager.default.fileExists(atPath: hostPath) else {
                    notes.append(String(localized: "Bind mount to \(mount.destination) was skipped — \(hostPath) doesn’t exist on this Mac."))
                    continue
                }
                var spec = "\(hostPath):\(mount.destination)"
                if mount.rw == false { spec += ":ro" }
                args += ["-v", spec]
            case "tmpfs":
                args += ["--tmpfs", mount.destination]
            default:
                notes.append(String(localized: "Mount “\(mount.destination)” of type \(mount.type) wasn’t carried over."))
            }
        }

        let imageWorkingDir = imageDefaults?.config.workingDir ?? ""
        if let workingDir = container.config.workingDir, !workingDir.isEmpty, workingDir != imageWorkingDir {
            args += ["--workdir", workingDir]
        }
        let imageUser = imageDefaults?.config.user ?? ""
        if let user = container.config.user, !user.isEmpty, user != imageUser {
            args += ["--user", user]
        }

        let imageEntrypoint = imageDefaults?.config.entrypoint ?? []
        let entrypoint = container.config.entrypoint ?? []
        var entrypointOverridden = false
        if !entrypoint.isEmpty, entrypoint != imageEntrypoint {
            args += ["--entrypoint", entrypoint[0]]
            entrypointOverridden = true
        }

        if let nano = container.hostConfig.nanoCPUs, nano > 0 {
            let cpus = max(1, Int((Double(nano) / 1_000_000_000).rounded()))
            args += ["--cpus", String(cpus)]
        }
        if let memory = container.hostConfig.memory, memory > 0 {
            args += ["--memory", String(max(memory, MemoryText.minimumBytes))]
            if memory < MemoryText.minimumBytes {
                notes.append(String(localized: "The memory limit was raised to 200 MB, the least a container can have here."))
            }
        }

        let imageLabels = imageDefaults?.config.labels ?? [:]
        let essentialKeys = [Container.projectLabelKey, "com.docker.compose.service"]
        for (key, value) in (container.config.labels ?? [:]).sorted(by: { $0.key < $1.key }) where imageLabels[key] != value {
            if essentialLabelsOnly && !essentialKeys.contains(key) { continue }
            args += ["--label", "\(key)=\(value)"]
        }
        args += ["--label", "\(migrationLabelKey)=docker"]

        for (key, value) in behaviorLabels(for: container) { args += ["--label", "\(key)=\(value)"] }

        switch container.hostConfig.networkMode ?? "" {
        case "none": args += ["--network", "none"]
        case "host":
            notes.append(String(localized: "Containers can’t share the Mac’s network. Publish the ports you need, and reach the Mac at host.docker.internal."))
        default:
            for network in container.customNetworks { args += ["--network", network] }
        }
        if let hostsFile { args += ["-v", "\(hostsFile):/etc/hosts"] }
        for capability in container.hostConfig.capAdd ?? [] { args += ["--cap-add", capability] }
        for capability in container.hostConfig.capDrop ?? [] { args += ["--cap-drop", capability] }
        if container.hostConfig.initProcess == true { args.append("--init") }
        if container.hostConfig.readonlyRootfs == true { args.append("--read-only") }
        if let size = container.hostConfig.shmSize, size > 0, size != 67_108_864 { args += ["--shm-size", String(size)] }
        if container.hostConfig.privileged == true {
            args += ["--cap-add", "ALL"]
            notes.append(String(localized: "Each container already runs in its own virtual machine. It gets every capability, but no access to Mac devices."))
        }

        args += RegistryScheme.arguments(forReference: container.config.image)
        args.append("--")
        args.append(container.config.image)

        let imageCmd = imageDefaults?.config.cmd ?? []
        let cmd = container.config.cmd ?? []
        if entrypointOverridden { args += entrypoint.dropFirst() }
        if !cmd.isEmpty, entrypointOverridden || cmd != imageCmd {
            args += cmd
        }

        return (args, notes)
    }

    nonisolated private static func behaviorLabels(for container: DockerContainer) -> [(String, String)] {
        var labels: [(String, String)] = []
        let policy = container.hostConfig.restartPolicy?.policy ?? .never
        if policy != .never { labels.append((BehaviorLabel.restartPolicy, policy.text)) }
        if let check = container.config.healthcheck?.healthCheck { labels.append((BehaviorLabel.healthCheck, check.label)) }
        if !container.networkAliases.isEmpty { labels.append((BehaviorLabel.aliases, container.networkAliases.joined(separator: ","))) }
        if !container.extraHosts.isEmpty { labels.append((BehaviorLabel.extraHosts, container.extraHosts.joined(separator: ","))) }
        return labels
    }
}
