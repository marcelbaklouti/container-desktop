import Foundation

nonisolated struct ComposeBuild: Equatable {
    var context: String
    var dockerfile: String?
    var inlineDockerfile: String?
    var args: [String] = []
    var target: String?
    var platforms: [String] = []
    var secrets: [String] = []
    var forwardsSSH = false
    var noCache = false
    var pullsBaseImages = false
    var labels: [String: String] = [:]
}

nonisolated struct ComposeMount: Equatable {
    nonisolated enum Source: Equatable {
        case volume(String)
        case anonymous
        case bind(String)
        case tmpfs(options: String)
    }

    var source: Source
    var target: String
    var isReadOnly = false
    var copiesImageContent = true
}

nonisolated struct ComposeDependency: Equatable {
    nonisolated enum Condition: String {
        case started = "service_started"
        case healthy = "service_healthy"
        case completed = "service_completed_successfully"
    }

    var service: String
    var condition = Condition.started
    var isRequired = true
}

nonisolated struct ComposeNetworkAttachment: Equatable {
    var network: String
    var aliases: [String] = []
}

/// A secret or config file a service sees at `target`.
nonisolated struct ComposeFileGrant: Equatable {
    nonisolated enum Source: Equatable {
        case file(String)
        case content(String)
    }

    var name: String
    var source: Source
    var target: String
}

nonisolated struct ComposeNotice: Equatable, Hashable, Identifiable {
    var service: String?
    var setting: String
    var message: String

    var id: Self { self }
}

nonisolated enum ComposePullPolicy: Equatable {
    case missing
    case always
    case never
    case build
}

nonisolated struct ComposeService: Equatable, Identifiable {
    let name: String
    var image: String?
    var build: ComposeBuild?
    var pullPolicy = ComposePullPolicy.missing
    var platform: String?
    var containerName: String?
    var hostname: String?
    var command: [String] = []
    var entrypoint: [String]?
    var user: String?
    var workingDirectory: String?
    var environment: [String] = []
    var ports: [String] = []
    var mounts: [ComposeMount] = []
    var grants: [ComposeFileGrant] = []
    var networks: [ComposeNetworkAttachment] = []
    var isNetworkDisabled = false
    var extraHosts: [String] = []
    var dns: [String] = []
    var dnsSearch: [String] = []
    var dnsOptions: [String] = []
    var dependsOn: [ComposeDependency] = []
    var labels: [String: String] = [:]
    var restart = RestartPolicy.never
    var healthCheck: HealthCheck?
    var profiles: [String] = []
    var cpus: Int?
    var memory: Int?
    var sharedMemory: Int?
    var ulimits: [String] = []
    var addedCapabilities: [String] = []
    var droppedCapabilities: [String] = []
    var usesInit = false
    var isReadOnly = false
    var allocatesTerminal = false

    var id: String { name }

    /// Docker’s own naming, so stacks with equally named services never collide.
    func containerIdentifier(in project: ComposeProject) -> String {
        containerName ?? "\(project.name)-\(name)-1"
    }

    /// The reference this service runs: its `image:` when present, otherwise the Compose
    /// convention `<project>-<service>` for the image its `build:` produces.
    func imageTag(in project: ComposeProject) -> String? {
        if let image { return image }
        guard build != nil else { return nil }
        return "\(project.name)-\(name)".lowercased()
    }

    /// `inlineDockerfile` is where the launcher saved a `dockerfile_inline:`, and `grantFiles` where secrets are.
    func buildArguments(in project: ComposeProject, inlineDockerfile: String? = nil, grantFiles: [String: String] = [:], ignoringCache: Bool = false) -> [String]? {
        guard let build, let tag = imageTag(in: project) else { return nil }
        var args = ["build", "--progress", "plain", "-t", tag]
        if let inlineDockerfile {
            args += ["-f", inlineDockerfile]
        } else if let dockerfile = build.dockerfile {
            args += ["-f", ComposePath.resolve(dockerfile, against: URL(fileURLWithPath: build.context, isDirectory: true))]
        }
        for buildArg in build.args { args += ["--build-arg", buildArg] }
        for (key, value) in build.labels.sorted(by: { $0.key < $1.key }) { args += ["--label", "\(key)=\(value)"] }
        for secret in build.secrets {
            if let path = grantFiles["secrets/\(secret)"] { args += ["--secret", "id=\(secret),src=\(path)"] }
        }
        if let target = build.target { args += ["--target", target] }
        for platform in build.platforms.isEmpty ? [platform].compactMap(\.self) : build.platforms { args += ["--platform", platform] }
        if build.forwardsSSH { args += ["--ssh", "default"] }
        if build.noCache || ignoringCache { args.append("--no-cache") }
        if build.pullsBaseImages { args.append("--pull") }
        args.append(build.context)
        return args
    }
}

nonisolated struct ComposeVolume: Equatable {
    let key: String
    var name: String
    var isExternal = false
    var labels: [String: String] = [:]
}

nonisolated struct ComposeNetwork: Equatable {
    let key: String
    var name: String
    var isExternal = false
    var isInternal = false
    var subnets: [String] = []
}

/// What the launcher knows about this Mac when it turns a service into a `container run` command.
nonisolated struct ComposeRunContext {
    var volumeNames: [String: String] = [:]
    var hostsFile: String?
    var grantFiles: [String: String] = [:]
    var defaultCPUs = ""
    var defaultMemory = ""
    /// For services that don't set one themselves.
    var defaultTimeZone: String?
    var isDetached = true
}

nonisolated struct ComposeProject: Equatable, Identifiable {
    let name: String
    var services: [ComposeService]
    var volumes: [ComposeVolume] = []
    var networks: [ComposeNetwork] = []
    var secrets: [String: ComposeFileGrant.Source] = [:]
    var notices: [ComposeNotice] = []
    var configFiles: [URL] = []
    var activeProfiles: Set<String> = []

    var id: String { name }

    var profiles: [String] {
        Set(services.flatMap(\.profiles)).sorted()
    }

    /// Services without a profile, those of an active profile, and everything they depend on.
    var enabledServices: [ComposeService] {
        var names = Set(services.filter { $0.profiles.isEmpty || !activeProfiles.isDisjoint(with: $0.profiles) }.map(\.name))
        var queue = Array(names)
        while let name = queue.popLast() {
            for dependency in services.first(where: { $0.name == name })?.dependsOn ?? []
            where dependency.isRequired && names.insert(dependency.service).inserted {
                queue.append(dependency.service)
            }
        }
        return services.filter { names.contains($0.name) }
    }

    /// The networks the enabled services attach to.
    var usedNetworks: [ComposeNetwork] {
        let keys = Set(enabledServices.flatMap(\.networks).map(\.network))
        return networks.filter { keys.contains($0.key) }
    }

    /// The volumes the enabled services mount, including those without a name in the file.
    var usedVolumes: [ComposeVolume] {
        var keys: Set<String> = []
        var used: [ComposeVolume] = []
        for service in enabledServices {
            for mount in service.mounts {
                guard let key = volumeKey(of: mount, in: service), keys.insert(key).inserted else { continue }
                used.append(volumes.first { $0.key == key } ?? ComposeVolume(key: key, name: "\(name)_\(key)"))
            }
        }
        return used
    }

    /// Volumes without a name get a stable one, so their data survives a relaunch as it does in Docker.
    func volumeKey(of mount: ComposeMount, in service: ComposeService) -> String? {
        switch mount.source {
        case let .volume(key): key
        case .anonymous: service.name + mount.target.replacing(/[^A-Za-z0-9.-]+/, with: "_")
        case .bind, .tmpfs: nil
        }
    }

    /// Services in dependency order, without the ones that aren’t enabled.
    func runOrder() -> [ComposeService] {
        StartOrder.sorted(enabledServices, name: \.name) { $0.dependsOn.map(\.service) }
    }

    /// The config-file and working-dir labels match what Docker Compose writes, so a stack keeps
    /// its identity — Relaunch and Open Compose File — whether it was launched here or migrated.
    func labels(for service: ComposeService) -> [String: String] {
        var labels = service.labels
        labels[Container.projectLabelKey] = name
        labels["com.docker.compose.service"] = service.name
        if let first = configFiles.first {
            labels["com.docker.compose.project.config_files"] = configFiles.map(\.path).joined(separator: ",")
            labels["com.docker.compose.project.working_dir"] = first.deletingLastPathComponent().path
        }
        if !service.dependsOn.isEmpty {
            labels[StartOrder.label] = service.dependsOn.map { "\($0.service):\($0.condition.rawValue):false" }.joined(separator: ",")
        }
        if service.restart != .never { labels[BehaviorLabel.restartPolicy] = service.restart.text }
        if let healthCheck = service.healthCheck { labels[BehaviorLabel.healthCheck] = healthCheck.label }
        let aliases = Set(service.networks.flatMap(\.aliases) + [service.hostname].compactMap(\.self))
        if !aliases.isEmpty { labels[BehaviorLabel.aliases] = aliases.sorted().joined(separator: ",") }
        if !service.extraHosts.isEmpty { labels[BehaviorLabel.extraHosts] = service.extraHosts.joined(separator: ",") }
        return labels
    }

    func runArguments(for service: ComposeService, context: ComposeRunContext = ComposeRunContext()) -> [String] {
        var args = ["run"]
        if context.isDetached { args.append("-d") }
        args += ["--progress", "none", "--name", service.containerIdentifier(in: self)]
        if service.isNetworkDisabled {
            args += ["--network", "none"]
        }
        for attachment in service.networks {
            if let network = networks.first(where: { $0.key == attachment.network }) { args += ["--network", network.name] }
        }
        for (key, value) in labels(for: service).sorted(by: { $0.key < $1.key }) { args += ["--label", "\(key)=\(value)"] }
        for variable in service.environment { args += ["-e", variable] }
        if let timeZone = context.defaultTimeZone, !service.environment.contains(where: { $0 == "TZ" || $0.hasPrefix("TZ=") }) { args += ["-e", "TZ=\(timeZone)"] }
        for port in service.ports { args += ["-p", port] }
        for mount in service.mounts { args += mountArguments(mount, service: service, context: context) }
        for grant in service.grants {
            if let path = context.grantFiles[grant.name] { args += ["-v", "\(path):\(grant.target):ro"] }
        }
        if let hostsFile = context.hostsFile { args += ["-v", "\(hostsFile):/etc/hosts:ro"] }
        for server in service.dns { args += ["--dns", server] }
        for domain in service.dnsSearch { args += ["--dns-search", domain] }
        for option in service.dnsOptions { args += ["--dns-option", option] }
        for capability in service.addedCapabilities { args += ["--cap-add", capability] }
        for capability in service.droppedCapabilities { args += ["--cap-drop", capability] }
        for limit in service.ulimits { args += ["--ulimit", limit] }
        if let user = service.user { args += ["--user", user] }
        if let directory = service.workingDirectory { args += ["--workdir", directory] }
        let cpus = service.cpus.map(String.init) ?? context.defaultCPUs
        if !cpus.isEmpty { args += ["--cpus", cpus] }
        let memory = service.memory.map { MemoryText.compact($0) } ?? context.defaultMemory
        if !memory.isEmpty { args += ["--memory", memory] }
        if let size = service.sharedMemory { args += ["--shm-size", MemoryText.compact(size)] }
        if service.usesInit { args.append("--init") }
        if service.isReadOnly { args.append("--read-only") }
        if service.allocatesTerminal { args.append("--tty") }
        if let platform = service.platform {
            args += ["--platform", platform]
            if platform.contains("amd64") { args.append("--rosetta") }
        }
        if let program = service.entrypoint?.first { args += ["--entrypoint", program] }
        if let reference = service.imageTag(in: self) {
            args += RegistryScheme.arguments(forReference: reference)
            args += ["--", reference]
            args += service.entrypoint?.dropFirst() ?? []
            args += service.command
        }
        return args
    }

    private func mountArguments(_ mount: ComposeMount, service: ComposeService, context: ComposeRunContext) -> [String] {
        let suffix = mount.isReadOnly ? ":ro" : ""
        switch mount.source {
        case .volume, .anonymous:
            guard let key = volumeKey(of: mount, in: service) else { return [] }
            let name = context.volumeNames[key] ?? volumes.first { $0.key == key }?.name ?? "\(self.name)_\(key)"
            return ["-v", "\(name):\(mount.target)\(suffix)"]
        case let .bind(path):
            return ["-v", "\(path):\(mount.target)\(suffix)"]
        case let .tmpfs(options):
            return ["--tmpfs", options.isEmpty ? mount.target : "\(mount.target):\(options)"]
        }
    }
}

nonisolated enum ComposePath {
    /// Compose resolves relative paths against the compose file and expands `~`; the CLI would
    /// resolve them against the app’s own working directory.
    static func resolve(_ path: String, against base: URL?) -> String {
        let expanded = path.hasPrefix("~") ? (path as NSString).expandingTildeInPath : path
        guard !expanded.hasPrefix("/"), let base else { return expanded }
        return base.appending(path: expanded).standardizedFileURL.path
    }

    static func isLocal(_ source: String) -> Bool {
        source.hasPrefix("/") || source.hasPrefix(".") || source.hasPrefix("~")
    }

    static func isRemoteContext(_ context: String) -> Bool {
        context.contains("://") || context.hasPrefix("git@") || context.hasPrefix("github.com/")
    }
}

nonisolated enum CommandLineText {
    /// Splits a command the way a shell does: quotes group words and a backslash escapes.
    static func words(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var isInWord = false
        var quote: Character?
        var characters = text.makeIterator()
        while let character = characters.next() {
            if let open = quote {
                if character == open {
                    quote = nil
                } else if character == "\\", open == "\"", let next = characters.next() {
                    if !"\"\\$`\n".contains(next) { current.append("\\") }
                    if next != "\n" { current.append(next) }
                } else {
                    current.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
                isInWord = true
            } else if character == "\\" {
                if let next = characters.next(), !next.isNewline {
                    current.append(next)
                    isInWord = true
                }
            } else if character.isWhitespace {
                if isInWord { words.append(current) }
                current = ""
                isInWord = false
            } else {
                current.append(character)
                isInWord = true
            }
        }
        if isInWord { words.append(current) }
        return words
    }
}
