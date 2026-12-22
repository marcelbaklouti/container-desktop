import Foundation
import Observation

nonisolated enum HealthState: Sendable, Equatable {
    case starting
    case healthy
    case unhealthy
}

nonisolated enum HealthProbe {
    static func run(_ check: HealthCheck, in id: String, client: any RuntimeClient) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { (try? await client.data(for: ["exec", id] + check.command)) != nil }
            group.addTask {
                try? await Task.sleep(for: .seconds(check.timeout))
                return false
            }
            let passed = await group.next() ?? false
            group.cancelAll()
            return passed
        }
    }

    /// Waits until the check passes. Failures count once the start period is over, and checks run
    /// more often than the configured interval so dependent services start promptly.
    static func waitUntilHealthy(_ check: HealthCheck, in id: String, client: any RuntimeClient) async -> Bool {
        let started = ContinuousClock.now
        let pause = min(max(check.interval, 0.5), 2)
        let allowance = check.startPeriod + max(check.interval, pause) * Double(max(check.retries, 1))
        while !Task.isCancelled {
            if await run(check, in: id, client: client) { return true }
            if ContinuousClock.now - started > .seconds(allowance) { return false }
            try? await Task.sleep(for: .seconds(pause))
        }
        return false
    }
}

/// Runs each container’s health check while the app is open, as Docker’s daemon would.
@Observable
@MainActor
final class HealthMonitor {
    private(set) var states: [String: HealthState] = [:]

    @ObservationIgnored private var tasks: [String: (check: HealthCheck, startedDate: String?, task: Task<Void, Never>)] = [:]
    private let client: any RuntimeClient

    init(client: any RuntimeClient = ContainerCLI()) {
        self.client = client
    }

    func update(_ containers: [Container]) {
        var checked: [String: (HealthCheck, String?)] = [:]
        for container in containers where container.isRunning {
            if let check = container.healthCheck { checked[container.id] = (check, container.status?.startedDate) }
        }
        for (id, entry) in tasks where checked[id].map({ $0.0 != entry.check || $0.1 != entry.startedDate }) ?? true {
            entry.task.cancel()
            tasks[id] = nil
            states[id] = nil
        }
        for (id, (check, startedDate)) in checked where tasks[id] == nil {
            states[id] = .starting
            tasks[id] = (check, startedDate, Task { [weak self] in await self?.watch(id, check) })
        }
    }

    private func watch(_ id: String, _ check: HealthCheck) async {
        let started = ContinuousClock.now
        var failures = 0
        while !Task.isCancelled {
            let passed = await HealthProbe.run(check, in: id, client: client)
            guard !Task.isCancelled else { return }
            if passed {
                failures = 0
                states[id] = .healthy
            } else if states[id] != .starting || ContinuousClock.now - started > .seconds(check.startPeriod) {
                failures += 1
                if failures >= max(check.retries, 1) { states[id] = .unhealthy }
            }
            let pause = states[id] == .starting ? min(max(check.interval, 1), 5) : max(check.interval, 1)
            try? await Task.sleep(for: .seconds(pause))
        }
    }
}
