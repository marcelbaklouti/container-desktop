import Foundation

/// Behaviors Docker’s daemon provides and Apple’s runtime doesn’t. They are stored as labels on
/// the container, so they survive app restarts, and Container Desktop carries them out.
nonisolated enum BehaviorLabel {
    static let restartPolicy = "desktop.container.restart"
    static let healthCheck = "desktop.container.healthcheck"
    static let aliases = "desktop.container.aliases"
    static let extraHosts = "desktop.container.extra-hosts"
    static let volumeHelper = "desktop.container.helper"

    static let all: Set<String> = [restartPolicy, healthCheck, aliases, extraHosts]
}

nonisolated enum RestartPolicy: Equatable, Hashable, Sendable {
    case never
    case always
    case unlessStopped
    case onFailure(maximumRetries: Int?)

    init?(_ text: String) {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "no": self = .never
        case "always": self = .always
        case "unless-stopped": self = .unlessStopped
        case "on-failure":
            let retries = parts.count > 1 ? Int(parts[1]) : nil
            guard parts.count == 1 || retries != nil else { return nil }
            self = .onFailure(maximumRetries: retries == 0 ? nil : retries)
        default: return nil
        }
    }

    var text: String {
        switch self {
        case .never: "no"
        case .always: "always"
        case .unlessStopped: "unless-stopped"
        case .onFailure(nil): "on-failure"
        case let .onFailure(retries?): "on-failure:\(retries)"
        }
    }

    var title: String {
        switch self {
        case .never: String(localized: "Never")
        case .always: String(localized: "Always")
        case .unlessStopped: String(localized: "Unless stopped")
        case .onFailure(nil): String(localized: "When it fails")
        case let .onFailure(retries?): String(localized: "When it fails, up to \(retries) times")
        }
    }
}

nonisolated struct HealthCheck: Codable, Equatable, Hashable, Sendable {
    var command: [String]
    var interval: Double = 30
    var timeout: Double = 30
    var retries: Int = 3
    var startPeriod: Double = 0

    static func shell(_ script: String) -> [String] { ["/bin/sh", "-c", script] }

    init(command: [String], interval: Double = 30, timeout: Double = 30, retries: Int = 3, startPeriod: Double = 0) {
        self.command = command
        self.interval = interval
        self.timeout = timeout
        self.retries = retries
        self.startPeriod = startPeriod
    }

    init?(label: String) {
        guard let value = try? JSONDecoder().decode(HealthCheck.self, from: Data(label.utf8)), !value.command.isEmpty else { return nil }
        self = value
    }

    var label: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

nonisolated enum DurationText {
    /// Seconds in a Go-style duration such as `1m30s`, `500ms`, or `2h`; a bare number is seconds.
    static func seconds(_ text: String) -> Double? {
        if let value = Double(text) { return value >= 0 ? value : nil }
        let units = ["us": 0.000_001, "ms": 0.001, "s": 1, "m": 60, "h": 3600, "d": 86_400]
        var total = 0.0
        var rest = Substring(text)
        while !rest.isEmpty {
            guard let match = rest.prefixMatch(of: /(\d+(?:\.\d+)?)(us|ms|s|m|h|d)/),
                  let value = Double(match.1), let unit = units[String(match.2)] else { return nil }
            total += value * unit
            rest = rest[match.range.upperBound...]
        }
        return text.isEmpty ? nil : total
    }
}

nonisolated extension MemoryText {
    /// The smallest limit the runtime accepts for a container.
    static let minimumBytes = 200 * 1_048_576

    /// Bytes in a Docker-style size such as `512m`, `1.5g`, or `268435456`.
    static func bytes(_ text: String) -> Int? {
        guard let match = text.trimmingCharacters(in: .whitespaces).lowercased().wholeMatch(of: /(\d+(?:\.\d+)?)\s*([bkmgt]?)i?b?/),
              let value = Double(match.1) else { return nil }
        let exponent = ["": 0, "b": 0, "k": 1, "m": 2, "g": 3, "t": 4][String(match.2)] ?? 0
        let bytes = value * pow(1024, Double(exponent))
        return bytes < Double(Int.max) ? Int(bytes) : nil
    }
}

nonisolated extension Container {
    /// The image builder, which has its own area, and the containers this app opens volumes with.
    var isInternal: Bool {
        configuration.labels["com.apple.container.resource.role"] == "builder" || configuration.labels[BehaviorLabel.volumeHelper] != nil
    }

    var isRunning: Bool { status?.state == "running" }

    var restartPolicy: RestartPolicy {
        configuration.labels[BehaviorLabel.restartPolicy].flatMap(RestartPolicy.init) ?? .never
    }

    var healthCheck: HealthCheck? {
        configuration.labels[BehaviorLabel.healthCheck].flatMap(HealthCheck.init(label:))
    }
}
