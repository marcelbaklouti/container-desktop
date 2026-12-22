import Foundation

nonisolated struct DockerContainer: Codable, Sendable, Identifiable, Hashable {
    nonisolated struct State: Codable, Sendable, Hashable {
        let status: String
        let running: Bool

        enum CodingKeys: String, CodingKey {
            case status = "Status"
            case running = "Running"
        }
    }

    nonisolated struct Config: Codable, Sendable, Hashable {
        let image: String
        let env: [String]?
        let cmd: [String]?
        let entrypoint: [String]?
        let labels: [String: String]?
        let workingDir: String?
        let user: String?
        var healthcheck: Healthcheck? = nil

        enum CodingKeys: String, CodingKey {
            case healthcheck = "Healthcheck"
            case image = "Image"
            case env = "Env"
            case cmd = "Cmd"
            case entrypoint = "Entrypoint"
            case labels = "Labels"
            case workingDir = "WorkingDir"
            case user = "User"
        }
    }

    /// Durations are nanoseconds.
    nonisolated struct Healthcheck: Codable, Sendable, Hashable {
        let test: [String]?
        let interval: Double?
        let timeout: Double?
        let startPeriod: Double?
        let retries: Int?

        enum CodingKeys: String, CodingKey {
            case test = "Test"
            case interval = "Interval"
            case timeout = "Timeout"
            case startPeriod = "StartPeriod"
            case retries = "Retries"
        }

        var healthCheck: HealthCheck? {
            let command: [String]
            switch test?.first {
            case "CMD": command = Array(test?.dropFirst() ?? [])
            case "CMD-SHELL": command = HealthCheck.shell(test?.dropFirst().joined(separator: " ") ?? "")
            default: return nil
            }
            func seconds(_ value: Double?, _ fallback: Double) -> Double { value.flatMap { $0 > 0 ? $0 / 1_000_000_000 : nil } ?? fallback }
            return HealthCheck(
                command: command, interval: seconds(interval, 30), timeout: seconds(timeout, 30),
                retries: retries.flatMap { $0 > 0 ? $0 : nil } ?? 3, startPeriod: seconds(startPeriod, 0)
            )
        }
    }

    nonisolated struct NetworkSettings: Codable, Sendable, Hashable {
        nonisolated struct Endpoint: Codable, Sendable, Hashable {
            let aliases: [String]?

            enum CodingKeys: String, CodingKey {
                case aliases = "Aliases"
            }
        }

        let networks: [String: Endpoint]?

        enum CodingKeys: String, CodingKey {
            case networks = "Networks"
        }
    }

    nonisolated struct PortBinding: Codable, Sendable, Hashable {
        let hostIP: String?
        let hostPort: String?

        enum CodingKeys: String, CodingKey {
            case hostIP = "HostIp"
            case hostPort = "HostPort"
        }
    }

    nonisolated struct RestartPolicy: Codable, Sendable, Hashable {
        let name: String?
        var maximumRetryCount: Int? = nil

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case maximumRetryCount = "MaximumRetryCount"
        }

        var policy: Containers.RestartPolicy {
            guard let name, let policy = Containers.RestartPolicy(name) else { return .never }
            if policy == .onFailure(maximumRetries: nil), let maximumRetryCount, maximumRetryCount > 0 {
                return .onFailure(maximumRetries: maximumRetryCount)
            }
            return policy
        }
    }

    nonisolated struct HostConfig: Codable, Sendable, Hashable {
        let binds: [String]?
        let portBindings: [String: [PortBinding]?]?
        let restartPolicy: RestartPolicy?
        let memory: Int?
        let nanoCPUs: Int?
        let networkMode: String?
        var capAdd: [String]? = nil
        var capDrop: [String]? = nil
        var extraHosts: [String]? = nil
        var initProcess: Bool? = nil
        var privileged: Bool? = nil
        var readonlyRootfs: Bool? = nil
        var shmSize: Int? = nil

        enum CodingKeys: String, CodingKey {
            case capAdd = "CapAdd"
            case capDrop = "CapDrop"
            case extraHosts = "ExtraHosts"
            case initProcess = "Init"
            case privileged = "Privileged"
            case readonlyRootfs = "ReadonlyRootfs"
            case shmSize = "ShmSize"
            case binds = "Binds"
            case portBindings = "PortBindings"
            case restartPolicy = "RestartPolicy"
            case memory = "Memory"
            case nanoCPUs = "NanoCpus"
            case networkMode = "NetworkMode"
        }
    }

    nonisolated struct Mount: Codable, Sendable, Hashable {
        let type: String
        let name: String?
        let source: String?
        let destination: String
        let rw: Bool?

        enum CodingKeys: String, CodingKey {
            case type = "Type"
            case name = "Name"
            case source = "Source"
            case destination = "Destination"
            case rw = "RW"
        }
    }

    let id: String
    let name: String
    let state: State
    let config: Config
    let hostConfig: HostConfig
    let mounts: [Mount]
    var networkSettings: NetworkSettings? = nil

    enum CodingKeys: String, CodingKey {
        case networkSettings = "NetworkSettings"
        case id = "Id"
        case name = "Name"
        case state = "State"
        case config = "Config"
        case hostConfig = "HostConfig"
        case mounts = "Mounts"
    }

    var displayName: String {
        name.hasPrefix("/") ? String(name.dropFirst()) : name
    }

    var project: String? {
        config.labels?[Container.projectLabelKey]
    }

    var isRunning: Bool { state.running }

    /// User-defined networks, under names Apple’s runtime accepts.
    var customNetworks: [String] {
        (networkSettings?.networks.map { Array($0.keys) } ?? [hostConfig.networkMode].compactMap(\.self))
            .filter { !["", "default", "bridge", "host", "none"].contains($0) && !$0.hasPrefix("container:") }
            .map { $0.lowercased() }
            .sorted()
    }

    /// Docker adds the short container ID as an alias; it means nothing here.
    var networkAliases: [String] {
        Set((networkSettings?.networks ?? [:]).values.flatMap { $0.aliases ?? [] })
            .filter { !id.hasPrefix($0) && $0 != displayName }
            .sorted()
    }

    var extraHosts: [String] {
        (hostConfig.extraHosts ?? []).map { $0.replacing(/^([^:=]+)[:=]/, maxReplacements: 1) { "\($0.1)=" } }
    }

    var namedVolumeMounts: [Mount] {
        mounts.filter { $0.type == "volume" && $0.name != nil }
    }
}

nonisolated struct DockerImage: Codable, Sendable {
    nonisolated struct Config: Codable, Sendable {
        let env: [String]?
        let cmd: [String]?
        let entrypoint: [String]?
        let labels: [String: String]?
        let workingDir: String?
        let user: String?

        enum CodingKeys: String, CodingKey {
            case env = "Env"
            case cmd = "Cmd"
            case entrypoint = "Entrypoint"
            case labels = "Labels"
            case workingDir = "WorkingDir"
            case user = "User"
        }
    }

    let config: Config
    let repoDigests: [String]?
    let size: Int?

    enum CodingKeys: String, CodingKey {
        case config = "Config"
        case repoDigests = "RepoDigests"
        case size = "Size"
    }

    /// A locally built image has no repo digests; anything pulled from a registry keeps at
    /// least one, which makes this the reliable "can we re-pull it?" signal.
    var isRegistryResolvable: Bool {
        repoDigests?.isEmpty == false
    }
}

/// Docker reports volume sizes only as text such as "1.24GB". This shows them the way the Mac writes sizes.
nonisolated enum DockerSize {
    private static let units: [Substring: Double] = ["B": 1, "kB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]

    static func bytes(_ text: String) -> Int64? {
        let number = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(number), let unit = units[text.dropFirst(number.count)] else { return nil }
        return Int64((value * unit).rounded())
    }

    static func localized(_ text: String) -> String {
        bytes(text).map { $0.formatted(.byteCount(style: .file, spellsOutZero: false)) } ?? text
    }
}
