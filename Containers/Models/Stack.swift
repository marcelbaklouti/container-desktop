import Foundation

/// A stack is the app's highest-level resource: every container sharing a Compose project label,
/// treated as one unit. Stacks are a pure derivation of the shared container list — no store,
/// no extra polling.
nonisolated struct Stack: Identifiable, Hashable {
    nonisolated enum AggregateState: Hashable {
        case running
        case partial(running: Int, expected: Int)
        case stopped
    }

    let name: String
    let containers: [Container]

    var id: String { name }

    init(name: String, containers: [Container]) {
        self.name = name
        self.containers = containers.sorted { ($0.serviceName ?? $0.id) < ($1.serviceName ?? $1.id) }
    }

    var configFiles: [URL] {
        containers.lazy.map(\.stackConfigFiles).first { !$0.isEmpty } ?? []
    }

    var configFile: URL? { configFiles.first }

    var runningCount: Int {
        containers.count { $0.status?.state == "running" }
    }

    var totalCount: Int {
        containers.count
    }

    /// Services that finished their work, such as a migration, don’t make a stack look half broken.
    func aggregateState(finished: Set<String> = []) -> AggregateState {
        let expected = containers.count { $0.isRunning || !finished.contains($0.id) }
        if runningCount == 0 { return .stopped }
        return runningCount == expected ? .running : .partial(running: runningCount, expected: expected)
    }

    var runningIDs: [String] {
        containers.filter { $0.status?.state == "running" }.map(\.id)
    }

    var stoppedIDs: [String] {
        containers.filter { $0.status?.state != "running" }.map(\.id)
    }

    var memberIDs: [String] {
        containers.map(\.id)
    }

    static func stacks(from containers: [Container]) -> [Stack] {
        let grouped = Dictionary(grouping: containers.filter { $0.project != nil }) { $0.project ?? "" }
        return grouped.keys.sorted().map { Stack(name: $0, containers: grouped[$0] ?? []) }
    }
}

nonisolated extension Container {
    /// The name without what its stack’s heading already says: “postgres” for “meridian-postgres-1”.
    var nameInStack: String {
        guard let project, id.hasPrefix("\(project)-") else { return id }
        let name = id.dropFirst(project.count + 1)
        return String(name.hasSuffix("-1") ? name.dropLast(2) : name)
    }

    var serviceName: String? {
        configuration.labels["com.docker.compose.service"]
    }

    var stackConfigFiles: [URL] {
        (configuration.labels["com.docker.compose.project.config_files"] ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0) }
    }
}
