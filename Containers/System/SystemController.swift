import Foundation
import Observation

@Observable
@MainActor
final class SystemController {
    nonisolated enum RuntimeState: Sendable, Equatable {
        case unknown
        case binaryMissing
        case daemonStopped
        case running(version: String)
    }

    nonisolated enum DaemonTransition: Sendable, Equatable {
        case starting
        case stopping
        case restarting
    }

    private(set) var state: RuntimeState = .unknown
    private(set) var transition: DaemonTransition?

    /// Shows one restart from the stop until everything that was running is back.
    func restarting(_ operation: () async -> Void) async {
        transition = .restarting
        await operation()
        transition = nil
    }

    /// How often the app started the system, which polling the state could miss.
    @ObservationIgnored private(set) var startCount = 0
    private(set) var status: SystemStatus?
    private(set) var diskUsage: DiskUsage?
    private(set) var cliVersion: String?
    private(set) var versionWarning: String?

    /// Status checks that failed in a row. A busy system can miss one.
    @ObservationIgnored private var failedChecks = 0

    /// Whether the system isn’t running because someone stopped it in this app.
    @ObservationIgnored private(set) var wasStoppedHere = false

    private let client: any RuntimeClient

    init(client: any RuntimeClient = ContainerCLI()) {
        self.client = client
    }

    func refresh() async {
        do {
            let output = try await client.data(for: ["--version"])
            cliVersion = Self.parseVersion(String(decoding: output, as: UTF8.self))
        } catch RuntimeError.binaryNotFound {
            state = .binaryMissing
            status = nil
            diskUsage = nil
            versionWarning = nil
            return
        } catch {
            cliVersion = nil
        }

        do {
            let systemStatus = try await client.decode(SystemStatus.self, from: ["system", "status", "--format", "json"])
            status = systemStatus
            failedChecks = 0
            if systemStatus.isRunning { wasStoppedHere = false }
            if systemStatus.isRunning {
                state = .running(version: cliVersion ?? "unknown")
                evaluateCompatibility(apiServerVersion: systemStatus.serverVersion)
                await refreshDiskUsage()
            } else {
                state = .daemonStopped
                if transition != .restarting { diskUsage = nil }
                versionWarning = nil
            }
        } catch RuntimeError.binaryNotFound {
            state = .binaryMissing
            status = nil
            diskUsage = nil
            versionWarning = nil
        } catch {
            failedChecks += 1
            if case .running = state, failedChecks < 2 { return }
            state = .daemonStopped
            status = nil
            if transition != .restarting { diskUsage = nil }
            versionWarning = nil
        }
    }

    /// `system start` returns while the daemon is still booting, so poll until it reports
    /// running before declaring success — surfacing an error any earlier is a false alarm.
    /// Without the kernel flag a first start asks on stdin, which the app doesn't have, and fails.
    func start() async throws {
        let isRestart = transition == .restarting
        if !isRestart { transition = .starting }
        defer { if !isRestart { transition = nil } }
        _ = try await client.data(for: ["system", "start", "--enable-kernel-install"])
        startCount += 1
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            await refresh()
            if case .running = state { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        await refresh()
        if case .running = state { return }
        throw RuntimeError.commandFailed(
            arguments: ["system", "start"],
            exitCode: 0,
            message: String(localized: "The container system didn’t report ready in time.")
        )
    }

    /// Whether the runtime was set up before, so starting it doesn’t download anything.
    nonisolated static var hasInstalledKernel: Bool {
        let kernels = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/com.apple.container/kernels")
        return (try? FileManager.default.contentsOfDirectory(atPath: kernels.path))?.isEmpty == false
    }

    func stop() async throws {
        let isRestart = transition == .restarting
        if !isRestart { transition = .stopping }
        defer {
            if !isRestart { transition = nil }
            if case .running = state {} else { wasStoppedHere = true }
        }
        _ = try await client.data(for: ["system", "stop"])
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            await refresh()
            guard case .running = state else { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        await refresh()
    }

    private func refreshDiskUsage() async {
        diskUsage = try? await client.decode(DiskUsage.self, from: ["system", "df", "--format", "json"])
    }

    private func evaluateCompatibility(apiServerVersion: String?) {
        guard let cliVersion,
              let apiServerVersion,
              let apiVersion = Self.parseVersion(apiServerVersion) else {
            versionWarning = nil
            return
        }
        let cliMajorMinor = cliVersion.split(separator: ".").prefix(2).joined(separator: ".")
        let apiMajorMinor = apiVersion.split(separator: ".").prefix(2).joined(separator: ".")
        versionWarning = cliMajorMinor == apiMajorMinor
            ? nil
            : String(localized: "The container tool is version \(cliVersion), but version \(apiVersion) is still running. Restart the container system to use the new one.")
    }

    private nonisolated static func parseVersion(_ text: String) -> String? {
        guard let match = text.firstMatch(of: /\d+\.\d+\.\d+/) else {
            return nil
        }
        return String(match.output)
    }
}
