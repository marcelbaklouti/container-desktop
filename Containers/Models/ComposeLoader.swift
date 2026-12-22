import Foundation

extension ComposeProject {
    nonisolated static let fileNames = ["compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml"]

    /// Reads a Compose file the way `docker compose` would: with its sibling `.env`, its override
    /// file, and everything it includes or extends. Shell variables win over `.env`.
    nonisolated static func load(from url: URL) throws -> ComposeProject {
        try load(from: [url] + overrideFiles(for: url))
    }

    nonisolated static func load(from files: [URL]) throws -> ComposeProject {
        guard let first = files.first?.standardizedFileURL else { throw ComposeError(message: String(localized: "No Compose file was chosen.")) }
        let directory = first.deletingLastPathComponent()
        var environment = try ComposeLoader.environmentFile(directory.appending(path: ".env"), environment: ProcessInfo.processInfo.environment)
        environment.merge(ProcessInfo.processInfo.environment) { _, shell in shell }
        var loader = ComposeLoader(environment: environment)
        var root = YAMLValue.mapping([])
        for file in files {
            root = ComposeMerge.merge(root, with: try loader.document(at: file.standardizedFileURL, projectDirectory: directory))
        }
        var project = try loader.project(from: root, defaultName: directory.lastPathComponent)
        project.configFiles = files.map(\.standardizedFileURL)
        return project
    }

    nonisolated static func parse(_ source: String, defaultName: String, environment: [String: String] = [:], directory: URL? = nil) throws -> ComposeProject {
        var loader = ComposeLoader(environment: environment)
        let directory = directory ?? URL(filePath: "/", directoryHint: .isDirectory)
        return try loader.project(from: loader.document(source, file: directory.appending(path: "compose.yaml"), projectDirectory: directory), defaultName: defaultName)
    }

    nonisolated private static func overrideFiles(for url: URL) -> [URL] {
        guard fileNames.contains(url.lastPathComponent) else { return [] }
        let base = url.deletingPathExtension().lastPathComponent
        return ["yaml", "yml"]
            .map { url.deletingLastPathComponent().appending(path: "\(base).override.\($0)") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(1)
            .map(\.self)
    }
}

/// Turns Compose YAML into a `ComposeProject`, and records every setting Apple’s runtime can’t
/// honor instead of dropping it silently.
nonisolated struct ComposeLoader {
    private var environment: [String: String]
    private var notices: [ComposeNotice] = []
    private var filesBeingRead: [URL] = []

    init(environment: [String: String]) {
        self.environment = environment
    }

    static func environmentFile(_ url: URL, environment: [String: String]) throws -> [String: String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        return Dictionary(try EnvironmentFile.parse(text, environment: environment).compactMap { entry in
            entry.value.map { (entry.key, $0) }
        }, uniquingKeysWith: { _, last in last })
    }

    // MARK: Documents

    fileprivate mutating func document(at file: URL, projectDirectory: URL) throws -> YAMLValue {
        guard !filesBeingRead.contains(file) else {
            throw ComposeError(message: String(localized: "\(file.lastPathComponent) includes itself."))
        }
        let text: String
        do {
            text = try String(contentsOf: file, encoding: .utf8)
        } catch {
            throw ComposeError(message: String(localized: "\(file.path) can’t be read. Make sure it still exists."))
        }
        filesBeingRead.append(file)
        defer { filesBeingRead.removeLast() }
        return try document(text, file: file, projectDirectory: projectDirectory)
    }

    fileprivate mutating func document(_ source: String, file: URL, projectDirectory: URL) throws -> YAMLValue {
        let parsed: YAMLValue
        do {
            parsed = try YAMLParser.parse(source)
        } catch let error as YAMLError {
            throw ComposeError(message: String(localized: "\(file.lastPathComponent), line \(error.line): \(error.message)"))
        }
        guard parsed.entries != nil else {
            throw ComposeError(message: String(localized: "\(file.lastPathComponent) isn’t a Compose file: it has no services section."))
        }
        var interpolation = ComposeInterpolation(environment: environment)
        var root = try interpolation.interpolate(parsed)
        for name in interpolation.missing.sorted() {
            notice(nil, name, String(localized: "This variable isn’t set, so an empty value is used."))
        }
        root = resolvingPaths(root, against: projectDirectory)
        root = try extending(root, file: file, projectDirectory: projectDirectory)
        return try including(root, projectDirectory: projectDirectory)
    }

    private mutating func including(_ root: YAMLValue, projectDirectory: URL) throws -> YAMLValue {
        guard let includes = root["include"]?.items else { return root }
        var combined = YAMLValue.mapping([])
        for include in includes {
            let paths = include.scalarValue.map { [$0] } ?? include["path"]?.strings ?? []
            var files = paths.map { URL(filePath: ComposePath.resolve($0, against: projectDirectory)) }
            guard let first = files.first else { continue }
            let directory = include.string("project_directory").map { URL(filePath: ComposePath.resolve($0, against: projectDirectory), directoryHint: .isDirectory) }
                ?? first.deletingLastPathComponent()
            let outer = environment
            let environmentFiles = include["env_file"]?.strings.map { URL(filePath: ComposePath.resolve($0, against: projectDirectory)) } ?? [directory.appending(path: ".env")]
            for file in environmentFiles {
                environment.merge(try Self.environmentFile(file, environment: environment)) { current, _ in current }
            }
            defer { environment = outer }
            var included = try document(at: files.removeFirst(), projectDirectory: directory)
            for file in files { included = ComposeMerge.merge(included, with: try document(at: file, projectDirectory: directory)) }
            combined = ComposeMerge.merge(combined, with: included)
        }
        return ComposeMerge.merge(combined, with: root)
    }

    private mutating func extending(_ root: YAMLValue, file: URL, projectDirectory: URL) throws -> YAMLValue {
        guard var entries = root.entries, let index = entries.firstIndex(where: { $0.key == "services" }), let services = entries[index].value.entries else { return root }
        var resolved: [YAMLValue.Entry] = []
        for service in services {
            resolved.append(.init(key: service.key, value: try extended(service.key, in: root, file: file, projectDirectory: projectDirectory, visited: [])))
        }
        entries[index].value = .mapping(resolved)
        return .mapping(entries)
    }

    private mutating func extended(_ name: String, in root: YAMLValue, file: URL, projectDirectory: URL, visited: [String]) throws -> YAMLValue {
        guard let service = root["services"]?[name] else {
            throw ComposeError(message: String(localized: "The service “\(name)” that another service extends isn’t in \(file.lastPathComponent)."))
        }
        guard let extends = service["extends"] else { return service }
        guard !visited.contains(name) else { throw ComposeError(message: String(localized: "The service “\(name)” extends itself.")) }
        guard let parent = extends.scalarValue ?? extends.string("service") else { return service }

        let base: YAMLValue
        if let path = extends.string("file") {
            let other = URL(filePath: ComposePath.resolve(path, against: projectDirectory))
            let otherRoot = try document(at: other, projectDirectory: other.deletingLastPathComponent())
            guard let found = otherRoot["services"]?[parent] else {
                throw ComposeError(message: String(localized: "The service “\(parent)” that another service extends isn’t in \(other.lastPathComponent)."))
            }
            base = found
        } else {
            base = try extended(parent, in: root, file: file, projectDirectory: projectDirectory, visited: visited + [name])
        }
        let merged = ComposeMerge.merge(base, with: service, path: ["services", name])
        return .mapping((merged.entries ?? []).filter { $0.key != "extends" })
    }

    // MARK: Paths

    /// Each file resolves its own relative paths, so included and extended files keep theirs.
    private func resolvingPaths(_ root: YAMLValue, against directory: URL) -> YAMLValue {
        func resolve(_ value: YAMLValue) -> YAMLValue {
            value.scalarValue.map { .scalar(ComposePath.resolve($0, against: directory)) } ?? value
        }
        func mapping(_ value: YAMLValue, _ transform: (String, YAMLValue) -> YAMLValue) -> YAMLValue {
            if case let .tagged(tag, inner) = value { return .tagged(tag, mapping(inner, transform)) }
            guard let entries = value.entries else { return value }
            return .mapping(entries.map { .init(key: $0.key, value: transform($0.key, $0.value)) })
        }
        func list(_ value: YAMLValue, _ transform: (YAMLValue) -> YAMLValue) -> YAMLValue {
            if case let .tagged(tag, inner) = value { return .tagged(tag, list(inner, transform)) }
            return value.items.map { .sequence($0.map(transform)) } ?? value
        }
        func context(_ value: YAMLValue) -> YAMLValue {
            guard let text = value.scalarValue, !ComposePath.isRemoteContext(text) else { return value }
            return resolve(value)
        }
        func volume(_ value: YAMLValue) -> YAMLValue {
            if let text = value.scalarValue {
                let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2, ComposePath.isLocal(String(parts[0])) else { return value }
                return .scalar("\(ComposePath.resolve(String(parts[0]), against: directory)):\(parts[1])")
            }
            guard value.string("type") == "bind" else { return value }
            return mapping(value) { $0 == "source" ? resolve($1) : $1 }
        }

        return mapping(root) { section, value in
            switch section {
            case "services":
                mapping(value) { _, service in
                    mapping(service) { field, value in
                        switch field {
                        case "build":
                            value.scalarValue == nil ? mapping(value) { $0 == "context" ? context($1) : $1 } : context(value)
                        case "env_file":
                            if value.scalarValue != nil { resolve(value) } else {
                                list(value) { $0.scalarValue == nil ? mapping($0) { $0 == "path" ? resolve($1) : $1 } : resolve($0) }
                            }
                        case "volumes": list(value, volume)
                        default: value
                        }
                    }
                }
            case "secrets", "configs":
                mapping(value) { _, item in mapping(item) { $0 == "file" ? resolve($1) : $1 } }
            default: value
            }
        }
    }

    // MARK: Project

    private mutating func notice(_ service: String?, _ setting: String, _ message: String) {
        let notice = ComposeNotice(service: service, setting: setting, message: message)
        if !notices.contains(notice) { notices.append(notice) }
    }

    fileprivate mutating func project(from merged: YAMLValue, defaultName: String) throws -> ComposeProject {
        let root = ComposeMerge.resolveTags(merged)
        guard let serviceEntries = root["services"]?.entries, !serviceEntries.isEmpty else {
            throw ComposeError(message: String(localized: "No services could be read from that file. Make sure it has a services section."))
        }
        let name = Self.projectName(environment["COMPOSE_PROJECT_NAME"] ?? root.string("name") ?? defaultName)

        let volumes = (root["volumes"]?.entries ?? []).map { entry in
            let isExternal = entry.value["external"]?.isTrue == true || entry.value["external"]?.entries != nil
            let labels = ComposeMerge.keyed(entry.value["labels"] ?? .null) ?? []
            if let driver = entry.value.string("driver"), driver != "local" {
                notice(nil, "volumes.\(entry.key).driver", String(localized: "Volume drivers aren’t available. A local volume is used."))
            } else if entry.value["driver_opts"]?.entries?.isEmpty == false {
                notice(nil, "volumes.\(entry.key).driver_opts", String(localized: "Volume driver options aren’t available. A plain local volume is used."))
            }
            return ComposeVolume(
                key: entry.key,
                name: entry.value.string("name") ?? entry.value["external"]?.string("name") ?? (isExternal ? entry.key : "\(name)_\(entry.key)"),
                isExternal: isExternal,
                labels: Dictionary(labels.map { ($0.key, $0.value.scalarValue ?? "") }, uniquingKeysWith: { _, last in last })
            )
        }

        var networks = (root["networks"]?.entries ?? []).map { entry in
            let isExternal = entry.value["external"]?.isTrue == true || entry.value["external"]?.entries != nil
            if let driver = entry.value.string("driver"), !["bridge", "default"].contains(driver) {
                notice(nil, "networks.\(entry.key).driver", String(localized: "Only bridge networks are available. A bridge network is used."))
            }
            return ComposeNetwork(
                key: entry.key,
                name: entry.value.string("name") ?? entry.value["external"]?.string("name") ?? (isExternal ? entry.key : Self.networkName("\(name)_\(entry.key)")),
                isExternal: isExternal,
                isInternal: entry.value["internal"]?.isTrue == true,
                subnets: entry.value["ipam"]?["config"]?.items?.compactMap { $0.string("subnet") } ?? []
            )
        }
        if !networks.contains(where: { $0.key == "default" }) {
            networks.append(ComposeNetwork(key: "default", name: Self.networkName("\(name)_default")))
        }

        let secrets = grantSources(root["secrets"], section: "secrets")
        let configs = grantSources(root["configs"], section: "configs")
        var services: [ComposeService] = []
        for entry in serviceEntries where entry.value.entries != nil {
            services.append(try service(entry.key, entry.value, volumes: Set(volumes.map(\.key)), networks: Set(networks.map(\.key)), secrets: secrets, configs: configs))
        }
        let names = Set(services.map(\.name))
        for service in services {
            if let unknown = service.dependsOn.first(where: { $0.isRequired && !names.contains($0.service) }) {
                throw ComposeError(message: String(localized: "“\(service.name)” depends on “\(unknown.service)”, which isn’t in this file."))
            }
        }

        for volume in volumes {
            let users = services.filter { $0.mounts.contains { $0.source == .volume(volume.key) } }.map(\.name)
            guard users.count > 1 else { continue }
            notice(nil, "volumes.\(volume.key)", String(localized: "\(users.formatted(.list(type: .and))) share this volume, but only one running container can use a volume at a time. Share a folder instead, such as ./\(volume.key)."))
        }

        let profiles = Set((environment["COMPOSE_PROFILES"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return ComposeProject(
            name: name,
            services: services,
            volumes: volumes,
            networks: networks,
            secrets: secrets,
            notices: notices,
            activeProfiles: profiles.contains("*") ? Set(services.flatMap(\.profiles)) : profiles
        )
    }

    /// Compose project names are lowercase letters, digits, dashes, and underscores.
    private static func projectName(_ text: String) -> String {
        let name = text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let trimmed = String(name.drop { $0 == "-" || $0 == "_" })
        return trimmed.isEmpty ? "stack" : trimmed
    }

    private static func networkName(_ text: String) -> String {
        let name = text.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "-" }
        return String(name.prefix(63))
    }

    private mutating func grantSources(_ value: YAMLValue?, section: String) -> [String: ComposeFileGrant.Source] {
        var sources: [String: ComposeFileGrant.Source] = [:]
        for entry in value?.entries ?? [] {
            if let file = entry.value.string("file") {
                sources[entry.key] = .file(file)
            } else if let variable = entry.value.string("environment") {
                sources[entry.key] = .content(environment[variable] ?? "")
                if environment[variable] == nil {
                    notice(nil, variable, String(localized: "This variable isn’t set, so an empty value is used."))
                }
            } else if let content = entry.value.string("content") {
                sources[entry.key] = .content(content)
            } else {
                notice(nil, "\(section).\(entry.key)", String(localized: "External secrets and configs need Docker Swarm. Use a file instead."))
            }
        }
        return sources
    }

    // MARK: Services

    private static let supportedKeys: Set<String> = [
        "image", "build", "pull_policy", "platform", "container_name", "hostname", "command", "entrypoint", "user", "working_dir",
        "environment", "env_file", "ports", "volumes", "tmpfs", "secrets", "configs", "networks", "network_mode", "extra_hosts",
        "dns", "dns_search", "dns_opt", "depends_on", "labels", "label_file", "restart", "healthcheck", "profiles", "cpus", "cpu_count",
        "mem_limit", "shm_size", "ulimits", "cap_add", "cap_drop", "init", "read_only", "tty", "deploy", "links", "scale", "extends",
    ]

    /// Settings that change nothing for a single stack on one Mac.
    private static let harmlessKeys: Set<String> = [
        "expose", "stdin_open", "attach", "annotations", "develop", "domainname", "mem_reservation", "cpu_shares",
        "memswap_limit", "mem_swappiness", "oom_score_adj", "oom_kill_disable", "pids_limit", "cpuset",
    ]

    private mutating func service(
        _ name: String, _ value: YAMLValue, volumes: Set<String>, networks: Set<String>,
        secrets: [String: ComposeFileGrant.Source], configs: [String: ComposeFileGrant.Source]
    ) throws -> ComposeService {
        var service = ComposeService(name: name)
        service.image = value.string("image")
        service.build = build(value["build"], service: name)
        service.pullPolicy = switch value.string("pull_policy") {
        case "always", "daily", "weekly": .always
        case "never": .never
        case "build": .build
        default: .missing
        }
        service.platform = value.string("platform")
        service.containerName = value.string("container_name")
        service.hostname = value.string("hostname")
        service.command = Self.commandWords(value["command"]) ?? []
        service.entrypoint = Self.commandWords(value["entrypoint"])
        service.user = value.string("user")
        service.workingDirectory = value.string("working_dir")
        service.environment = try environmentPairs(value, service: name)
        service.ports = value["ports"]?.items?.compactMap(Self.port) ?? []
        for item in value["volumes"]?.items ?? [] {
            if let mount = try mount(item, service: name, volumes: volumes) { service.mounts.append(mount) }
        }
        for text in value["tmpfs"]?.strings ?? [] {
            let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
            service.mounts.append(ComposeMount(source: .tmpfs(options: parts.count > 1 ? parts[1] : ""), target: parts.first ?? text))
        }
        service.grants = grants(value["secrets"], section: "secrets", sources: secrets) { "/run/secrets/\($0)" }
            + grants(value["configs"], section: "configs", sources: configs) { "/\($0)" }
        try network(value, into: &service, networks: networks)
        service.extraHosts = (ComposeMerge.keyed(value["extra_hosts"] ?? .null, separators: "=:") ?? []).flatMap { entry in
            entry.value.strings.map { "\(entry.key)=\($0)" }
        }
        service.dns = value["dns"]?.strings ?? []
        service.dnsSearch = value["dns_search"]?.strings ?? []
        service.dnsOptions = value["dns_opt"]?.strings ?? []
        dependencies(value, into: &service)
        for entry in ComposeMerge.keyed(value["labels"] ?? .null) ?? [] { service.labels[entry.key] = entry.value.scalarValue ?? "" }
        service.restart = restartPolicy(value, service: name)
        service.healthCheck = healthCheck(value["healthcheck"], service: name)
        service.profiles = value["profiles"]?.strings ?? []
        limits(value, into: &service)
        service.ulimits = (value["ulimits"]?.entries ?? []).compactMap { entry in
            if let limit = entry.value.scalarValue { return "\(entry.key)=\(limit)" }
            guard let soft = entry.value.string("soft") else { return nil }
            return "\(entry.key)=\(soft):\(entry.value.string("hard") ?? soft)"
        }
        service.addedCapabilities = value["cap_add"]?.strings ?? []
        service.droppedCapabilities = value["cap_drop"]?.strings ?? []
        service.usesInit = value["init"]?.isTrue == true
        service.isReadOnly = value["read_only"]?.isTrue == true
        service.allocatesTerminal = value["tty"]?.isTrue == true

        if value["privileged"]?.isTrue == true {
            service.addedCapabilities = ["ALL"]
            notice(name, "privileged", String(localized: "Each container already runs in its own virtual machine. It gets every capability, but no access to Mac devices."))
        }
        for entry in value.entries ?? [] where !Self.supportedKeys.contains(entry.key) && !Self.harmlessKeys.contains(entry.key) {
            guard entry.key != "privileged", !entry.key.hasPrefix("x-"), entry.value != .null else { continue }
            notice(name, entry.key, Self.explanation(for: entry.key))
        }
        return service
    }

    private static func explanation(for key: String) -> String {
        switch key {
        case "devices", "gpus", "device_cgroup_rules", "runtime": String(localized: "Mac devices and GPUs can’t be passed to a container.")
        case "pid", "ipc", "uts", "userns_mode", "cgroup", "cgroup_parent": String(localized: "Containers run in separate virtual machines and can’t share this with each other or the Mac.")
        case "logging": String(localized: "Logs are always kept by the runtime and shown in the Logs tab.")
        case "sysctls": String(localized: "Kernel settings can’t be changed at launch.")
        case "stop_signal", "stop_grace_period": String(localized: "Containers stop with the image’s own signal and are ended after five seconds.")
        default: String(localized: "Apple’s runtime has no equivalent, so this setting has no effect.")
        }
    }

    private static func commandWords(_ value: YAMLValue?) -> [String]? {
        switch value {
        case let .scalar(text): CommandLineText.words(text)
        case let .sequence(items): items.compactMap(\.scalarValue)
        default: nil
        }
    }

    private mutating func build(_ value: YAMLValue?, service: String) -> ComposeBuild? {
        if let context = value?.scalarValue { return ComposeBuild(context: context) }
        guard let value, value.entries != nil else { return nil }
        var build = ComposeBuild(context: value.string("context") ?? ".")
        build.dockerfile = value.string("dockerfile")
        build.inlineDockerfile = value.string("dockerfile_inline")
        build.args = resolved(ComposeMerge.keyed(value["args"] ?? .null) ?? [])
        build.target = value.string("target")
        build.platforms = value["platforms"]?.strings ?? []
        build.secrets = value["secrets"]?.strings ?? []
        build.forwardsSSH = value["ssh"] != nil && value["ssh"] != .null
        build.noCache = value["no_cache"]?.isTrue == true
        build.pullsBaseImages = value["pull"]?.isTrue == true
        for entry in ComposeMerge.keyed(value["labels"] ?? .null) ?? [] { build.labels[entry.key] = entry.value.scalarValue ?? "" }
        for key in ["additional_contexts", "network", "extra_hosts", "entitlements"] where value[key] != nil {
            notice(service, "build.\(key)", String(localized: "The builder has no equivalent, so this setting has no effect."))
        }
        return build
    }

    /// `KEY` without a value takes it from the shell or `.env`, and is left out when neither has it.
    private func resolved(_ entries: [YAMLValue.Entry]) -> [String] {
        entries.compactMap { entry in
            (entry.value.scalarValue ?? environment[entry.key]).map { "\(entry.key)=\($0)" }
        }
    }

    private func environmentPairs(_ value: YAMLValue, service: String) throws -> [String] {
        var pairs: [YAMLValue.Entry] = []
        func set(_ key: String, _ value: YAMLValue) {
            pairs.removeAll { $0.key == key }
            pairs.append(.init(key: key, value: value))
        }
        let files = value["env_file"].map { $0.items ?? [$0] } ?? []
        for file in files {
            guard let path = file.scalarValue ?? file.string("path") else { continue }
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                if file["required"].map(\.isTrue) == false { continue }
                throw ComposeError(message: String(localized: "“\(service)” needs the environment file \(path), which can’t be read."))
            }
            for entry in try EnvironmentFile.parse(text, environment: environment) { set(entry.key, entry.value.map(YAMLValue.scalar) ?? .null) }
        }
        for entry in ComposeMerge.keyed(value["environment"] ?? .null) ?? [] { set(entry.key, entry.value) }
        return resolved(pairs)
    }

    /// The runtime needs a host port, so a container port on its own is published under the same number.
    private static func port(_ value: YAMLValue) -> String? {
        if value.entries != nil {
            guard let target = value.string("target"), let published = value.string("published"), !published.isEmpty else { return nil }
            let host = value.string("host_ip").map { "\($0.contains(":") ? "[\($0)]" : $0):" } ?? ""
            let transport = value.string("protocol").map { $0 == "tcp" ? "" : "/\($0)" } ?? ""
            return "\(host)\(published):\(target)\(transport)"
        }
        guard let text = value.scalarValue, !text.isEmpty else { return nil }
        let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
        let transport = parts.count > 1 && parts[1] != "tcp" ? "/\(parts[1])" : ""
        let body = parts[0]
        guard let separator = body.lastIndex(of: ":") else { return "\(body):\(body)\(transport)" }
        let target = body[body.index(after: separator)...]
        let host = body[..<separator]
        return host.isEmpty || host.hasSuffix(":") ? "\(host)\(target):\(target)\(transport)" : "\(body)\(transport)"
    }

    private mutating func mount(_ value: YAMLValue, service: String, volumes: Set<String>) throws -> ComposeMount? {
        var mount: ComposeMount
        if value.entries != nil {
            guard let target = value.string("target") else { return nil }
            let source = value.string("source")
            switch value.string("type") ?? "volume" {
            case "volume": mount = ComposeMount(source: source.map { .volume($0) } ?? .anonymous, target: target)
            case "bind": mount = ComposeMount(source: .bind(source ?? "/"), target: target)
            case "tmpfs":
                let size = value["tmpfs"]?.string("size").flatMap(MemoryText.bytes).map { "size=\($0)" }
                let mode = value["tmpfs"]?.string("mode").map { "mode=\($0)" }
                mount = ComposeMount(source: .tmpfs(options: [size, mode].compactMap(\.self).joined(separator: ",")), target: target)
            default:
                notice(service, "volumes", String(localized: "“\(target)” uses a mount type that isn’t available, so it’s left out."))
                return nil
            }
            mount.isReadOnly = value["read_only"]?.isTrue == true
            mount.copiesImageContent = value["volume"]?["nocopy"]?.isTrue != true
            if value["volume"]?["subpath"] != nil {
                notice(service, "volumes.subpath", String(localized: "The whole volume is mounted at \(target) instead of one folder in it."))
            }
        } else {
            guard let text = value.scalarValue, !text.isEmpty else { return nil }
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 1 {
                mount = ComposeMount(source: .anonymous, target: text)
            } else {
                mount = ComposeMount(source: ComposePath.isLocal(parts[0]) ? .bind(parts[0]) : .volume(parts[0]), target: parts[1])
                let options = parts.dropFirst(2).flatMap { $0.split(separator: ",") }
                mount.isReadOnly = options.contains("ro")
                mount.copiesImageContent = !options.contains("nocopy")
            }
        }
        if case let .volume(key) = mount.source, !volumes.contains(key) {
            throw ComposeError(message: String(localized: "“\(service)” uses the volume “\(key)”, which isn’t listed under volumes."))
        }
        if case let .bind(path) = mount.source, path.hasSuffix("/docker.sock") {
            notice(service, "volumes", String(localized: "There is no Docker socket to share, so tools that control Docker from inside a container won’t work."))
            return nil
        }
        return mount
    }

    private mutating func grants(
        _ value: YAMLValue?, section: String, sources: [String: ComposeFileGrant.Source], defaultTarget: (String) -> String
    ) -> [ComposeFileGrant] {
        (value?.items ?? []).compactMap { item in
            guard let key = item.scalarValue ?? item.string("source"), let source = sources[key] else { return nil }
            let target = item.string("target") ?? key
            return ComposeFileGrant(name: "\(section)/\(key)", source: source, target: target.hasPrefix("/") ? target : defaultTarget(target))
        }
    }

    private mutating func network(_ value: YAMLValue, into service: inout ComposeService, networks: Set<String>) throws {
        switch value.string("network_mode") {
        case nil, "bridge", "default": break
        case "none":
            service.isNetworkDisabled = true
            return
        case "host":
            notice(service.name, "network_mode", String(localized: "Containers can’t share the Mac’s network. Publish the ports you need, and reach the Mac at host.docker.internal."))
        default:
            notice(service.name, "network_mode", String(localized: "Containers can’t share another container’s network. The stack’s network is used."))
        }
        guard let field = value["networks"], field != .null else {
            service.networks = [ComposeNetworkAttachment(network: "default")]
            return
        }
        let entries = field.entries ?? field.strings.map { .init(key: $0, value: .null) }
        for entry in entries {
            guard networks.contains(entry.key) else {
                throw ComposeError(message: String(localized: "“\(service.name)” uses the network “\(entry.key)”, which isn’t listed under networks."))
            }
            service.networks.append(ComposeNetworkAttachment(network: entry.key, aliases: entry.value["aliases"]?.strings ?? []))
            if entry.value["ipv4_address"] != nil || entry.value["ipv6_address"] != nil {
                notice(service.name, "networks.\(entry.key)", String(localized: "Addresses are assigned by the runtime. Use the service name instead of a fixed address."))
            }
        }
    }

    private func dependencies(_ value: YAMLValue, into service: inout ComposeService) {
        for entry in value["depends_on"]?.entries ?? (value["depends_on"]?.strings ?? []).map({ .init(key: $0, value: .null) }) {
            service.dependsOn.append(ComposeDependency(
                service: entry.key,
                condition: entry.value.string("condition").flatMap(ComposeDependency.Condition.init) ?? .started,
                isRequired: entry.value["required"].map(\.isTrue) ?? true
            ))
        }
        for link in value["links"]?.strings ?? [] {
            let name = String(link.prefix { $0 != ":" })
            if !service.dependsOn.contains(where: { $0.service == name }) { service.dependsOn.append(ComposeDependency(service: name)) }
        }
    }

    private mutating func restartPolicy(_ value: YAMLValue, service: String) -> RestartPolicy {
        if let text = value.string("restart") {
            if let policy = RestartPolicy(text == "false" ? "no" : text) { return policy }
            notice(service, "restart", String(localized: "“\(text)” isn’t a restart policy, so the container isn’t restarted."))
            return .never
        }
        guard let policy = value["deploy"]?["restart_policy"] else { return .never }
        switch policy.string("condition") ?? "any" {
        case "any": return .always
        case "on-failure": return .onFailure(maximumRetries: policy.string("max_attempts").flatMap(Int.init))
        default: return .never
        }
    }

    private mutating func healthCheck(_ value: YAMLValue?, service: String) -> HealthCheck? {
        guard let value, value.entries != nil, value["disable"]?.isTrue != true else { return nil }
        let command: [String]
        if let script = value.string("test") {
            command = HealthCheck.shell(script)
        } else {
            let words = value["test"]?.strings ?? []
            switch words.first {
            case "CMD": command = Array(words.dropFirst())
            case "CMD-SHELL": command = HealthCheck.shell(words.dropFirst().joined(separator: " "))
            case "NONE": return nil
            default:
                notice(service, "healthcheck", String(localized: "Health checks built into an image can’t be read. Add a test to the Compose file."))
                return nil
            }
        }
        guard !command.isEmpty else { return nil }
        func seconds(_ key: String, _ fallback: Double) -> Double { value.string(key).flatMap(DurationText.seconds) ?? fallback }
        return HealthCheck(
            command: command,
            interval: seconds("interval", 30),
            timeout: seconds("timeout", 30),
            retries: value.string("retries").flatMap(Int.init) ?? 3,
            startPeriod: seconds("start_period", 0)
        )
    }

    private mutating func limits(_ value: YAMLValue, into service: inout ComposeService) {
        let limits = value["deploy"]?["resources"]?["limits"]
        if let text = value.string("cpus") ?? value.string("cpu_count") ?? limits?.string("cpus"), let cpus = Double(text), cpus > 0 {
            service.cpus = max(1, Int(cpus.rounded(.up)))
            if cpus != cpus.rounded() {
                notice(service.name, "cpus", String(localized: "Only whole CPUs can be assigned, so \(text) becomes \(service.cpus ?? 1)."))
            }
        }
        if let text = value.string("mem_limit") ?? limits?.string("memory"), let bytes = MemoryText.bytes(text), bytes > 0 {
            service.memory = max(bytes, MemoryText.minimumBytes)
            if bytes < MemoryText.minimumBytes {
                notice(service.name, "memory", String(localized: "A container needs at least 200 MB, so \(text) is raised."))
            }
        }
        service.sharedMemory = value.string("shm_size").flatMap(MemoryText.bytes)
        if let replicas = (value.string("scale") ?? value["deploy"]?.string("replicas")).flatMap(Int.init), replicas != 1 {
            notice(service.name, "replicas", String(localized: "One container runs per service."))
        }
        if value["deploy"]?["resources"]?["reservations"]?["devices"] != nil {
            notice(service.name, "devices", Self.explanation(for: "devices"))
        }
    }
}
