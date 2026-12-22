import Foundation
import Observation

/// How a container’s last run ended, read from the runtime’s boot log — its status only says “stopped”.
nonisolated struct ContainerExit: Equatable, Sendable {
    let code: Int
    /// True when something asked the container to stop, rather than its process ending on its own.
    let wasRequested: Bool

    /// Its work is done, like a task that prepares a database. That’s neither a failure nor something to start again.
    var isFinished: Bool { code == 0 && !wasRequested }

    /// What the code usually means, for the few that have a meaning of their own.
    var explanation: String? {
        switch code {
        case 0: nil
        case 126: String(localized: "Its command isn’t a program that can run.")
        case 127: String(localized: "Its command wasn’t found in the image.")
        case 137 where !wasRequested: String(localized: "It was ended by force, often because it ran out of memory.")
        case 139: String(localized: "It crashed.")
        case _ where wasRequested: nil
        default: String(localized: "It ended with an error. The logs usually say why.")
        }
    }

    static func parse(_ bootLog: String, id: String) -> ContainerExit? {
        var exit: ContainerExit?
        var wasSignaled = false
        for line in bootLog.split(whereSeparator: \.isNewline) where line.contains("id: \(id)") {
            if line.contains("started managed process") {
                exit = nil
                wasSignaled = false
            } else if line.contains("id: \(id) sending signal") {
                wasSignaled = true
            } else if line.contains("managed process exit"), let match = line.firstMatch(of: /id: (\S+), status: (\d+)/), match.1 == id, let code = Int(match.2) {
                exit = ContainerExit(code: code, wasRequested: wasSignaled)
            }
        }
        return exit
    }

    static func read(_ id: String, client: any RuntimeClient) async -> ContainerExit? {
        guard let data = try? await client.data(for: ["logs", "--boot", id]) else { return nil }
        return parse(String(decoding: data, as: UTF8.self), id: id)
    }
}

/// Carries out restart policies while the app is open. Docker’s daemon does this itself; Apple’s doesn’t.
@Observable
@MainActor
final class RestartSupervisor {
    private struct Attempt {
        var count = 0
        var lastStart = ContinuousClock.now
    }

    private var attempts: [String: Attempt] = [:]
    @ObservationIgnored private var lastSeenRunning: [String: ContinuousClock.Instant] = [:]
    private var pending: [String: Task<Void, Never>] = [:]
    /// How stopped containers ended.
    private(set) var exits: [String: ContainerExit] = [:]
    @ObservationIgnored private var examined: Set<String> = []
    @ObservationIgnored private let client: any RuntimeClient
    @ObservationIgnored private let defaults: UserDefaults
    private static let runningKey = "containersRunningAtLastSight"

    init(client: any RuntimeClient = ContainerCLI(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
    }

    /// Docker’s schedule: 100 ms, doubling up to a minute, starting over after ten seconds of uptime.
    nonisolated static func delay(policy: RestartPolicy, exit: ContainerExit?, attempt: Int) -> Duration? {
        if exit?.wasRequested == true { return nil }
        switch policy {
        case .never: return nil
        case .always, .unlessStopped: break
        case let .onFailure(maximumRetries):
            guard (exit?.code ?? 0) != 0 else { return nil }
            if let maximumRetries, attempt >= maximumRetries { return nil }
        }
        return .milliseconds(min(100 * (1 << min(attempt, 10)), 60_000))
    }

    /// Remembers what was running, so `unless-stopped` containers come back after the system restarts.
    /// A stopping system ends its containers first, so one only counts as stopped after a while.
    func remember(_ containers: [Container]) {
        let now = ContinuousClock.now
        let watched = containers.filter { $0.restartPolicy != .never }
        for container in watched where container.isRunning {
            lastSeenRunning[container.id] = now
            if let attempt = attempts[container.id], now - attempt.lastStart > .seconds(10) { attempts[container.id] = nil }
        }
        let running = watched.map(\.id).filter { id in lastSeenRunning[id].map { now - $0 < .seconds(30) } ?? false }.sorted()
        if defaults.stringArray(forKey: Self.runningKey) ?? [] != running { defaults.set(running, forKey: Self.runningKey) }
    }

    /// Looks up how each stopped container ended, once per run.
    func recordExits(_ containers: [Container]) async {
        let stopped = Set(containers.filter { !$0.isRunning }.map(\.id))
        examined.formIntersection(stopped)
        for id in exits.keys where !stopped.contains(id) { exits[id] = nil }
        for id in stopped.subtracting(examined).sorted() {
            examined.insert(id)
            exits[id] = await ContainerExit.read(id, client: client)
        }
    }

    /// The containers to bring back after the container system itself started.
    func containersToResume(_ containers: [Container]) -> [String] {
        let wasRunning = Set(defaults.stringArray(forKey: Self.runningKey) ?? [])
        return containers.filter { container in
            guard !container.isRunning else { return false }
            switch container.restartPolicy {
            case .always: return true
            case .unlessStopped: return wasRunning.contains(container.id)
            case .never, .onFailure: return false
            }
        }.map(\.id)
    }

    func resume(_ ids: [String]) async {
        for id in ids { _ = try? await client.data(for: ["start", id]) }
    }

    /// Restarts a container that ended on its own. `onExit` reports how it ended, and whether it
    /// will be restarted. Keeps trying here when the container ends again too quickly for the
    /// list’s polling to notice that it ran.
    func containerExited(_ container: Container, onExit: @escaping (ContainerExit?, Bool) -> Void) {
        let id = container.id
        guard pending[id] == nil else { return }
        pending[id] = Task {
            defer { pending[id] = nil }
            var exit = await ContainerExit.read(id, client: client)
            var isFirst = true
            repeat {
                var attempt = attempts[id] ?? Attempt()
                let delay = Self.delay(policy: container.restartPolicy, exit: exit, attempt: attempt.count)
                if isFirst { onExit(exit, delay != nil) }
                isFirst = false
                guard let delay, !Task.isCancelled else { return }
                do {
                    try await Task.sleep(for: delay)
                    _ = try await client.data(for: ["start", id])
                    attempt.count += 1
                    attempt.lastStart = .now
                    attempts[id] = attempt
                    try await Task.sleep(for: .seconds(1))
                } catch { return }
                exit = await ContainerExit.read(id, client: client)
            } while exit != nil
        }
    }

    func isRestarting(_ id: String) -> Bool { pending[id] != nil && attempts[id] != nil }

    /// Stops an automatic restart that hasn’t happened yet, when the person acts on the container.
    func cancel(_ id: String) {
        pending.removeValue(forKey: id)?.cancel()
        attempts[id] = nil
    }
}
