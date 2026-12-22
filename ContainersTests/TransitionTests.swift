import Testing
import Foundation
@testable import Containers

private final class FakeRuntimeClient: RuntimeClient, @unchecked Sendable {
    private let lock = NSLock()
    private var currentContainers: [Container]?
    private var statusResponses: [SystemStatus] = []
    private var failingSubcommands: Set<String> = []
    private var recorded: [[String]] = []
    private var whileStopping: (@Sendable () async -> Void)?

    /// Runs once, while the next `stop` is under way.
    func duringStop(_ action: @escaping @Sendable () async -> Void) {
        lock.withLock { whileStopping = action }
    }

    var commands: [[String]] {
        lock.withLock { recorded }
    }

    func setContainers(_ list: [Container]) {
        lock.withLock { currentContainers = list }
    }

    func enqueueStatuses(_ statuses: [SystemStatus]) {
        lock.withLock { statusResponses.append(contentsOf: statuses) }
    }

    func fail(subcommand: String) {
        lock.withLock { _ = failingSubcommands.insert(subcommand) }
    }

    func data(for arguments: [String], input: Data?) async throws -> Data {
        if arguments.first == "stop" {
            let action = lock.withLock { defer { whileStopping = nil }; return whileStopping }
            await action?()
        }
        let result: Result<Data, any Error> = lock.withLock {
            recorded.append(arguments)
            if let subcommand = arguments.first, failingSubcommands.contains(subcommand) {
                return .failure(RuntimeError.commandFailed(arguments: arguments, exitCode: 1, message: "scripted failure"))
            }
            if arguments == ["--version"] {
                return .success(Data("container CLI version 1.0.0".utf8))
            }
            return .success(Data())
        }
        return try result.get()
    }

    func decode<Value>(_ type: Value.Type, from arguments: [String]) async throws -> Value where Value: Decodable & Sendable {
        let result: Result<Value, any Error> = lock.withLock {
            if arguments.first == "ls" || arguments.first == "builder" {
                guard let list = currentContainers else { return .failure(RuntimeError.daemonNotRunning) }
                guard let value = list as? Value else {
                    return .failure(RuntimeError.decodingFailed(arguments: arguments, message: "unexpected type"))
                }
                return .success(value)
            }
            if arguments.first == "system" {
                guard let status = statusResponses.first else { return .failure(RuntimeError.daemonNotRunning) }
                if statusResponses.count > 1 { statusResponses.removeFirst() }
                guard let value = status as? Value else {
                    return .failure(RuntimeError.decodingFailed(arguments: arguments, message: "unexpected type"))
                }
                return .success(value)
            }
            return .failure(RuntimeError.decodingFailed(arguments: arguments, message: "unscripted request"))
        }
        return try result.get()
    }

    func lines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func progressLines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> {
        _ = try await data(for: arguments, input: nil)
        return AsyncThrowingStream { $0.finish() }
    }
}

private func makeContainer(id: String, state: String?, labels: [String: String] = [:]) -> Container {
    Container(
        id: id,
        configuration: ContainerConfiguration(
            id: id,
            creationDate: "2026-07-02T00:00:00Z",
            image: ContainerImageReference(
                reference: "docker.io/library/alpine:latest",
                descriptor: OCIDescriptor(digest: "sha256:test", mediaType: "application/vnd.oci.image.index.v1+json", size: 1)
            ),
            initProcess: ContainerProcess(
                executable: "/bin/sh",
                arguments: [],
                environment: [],
                workingDirectory: "/",
                terminal: false,
                user: ContainerProcessUser(id: ContainerProcessUserID(uid: 0, gid: 0))
            ),
            resources: ContainerResources(cpus: 1, memoryInBytes: 1_073_741_824, cpuOverhead: 0),
            networks: [],
            publishedPorts: [],
            mounts: [],
            dns: nil,
            labels: labels,
            platform: Platform(architecture: "arm64", os: "linux", variant: nil),
            runtimeHandler: "container-runtime-linux",
            readOnly: false,
            rosetta: false
        ),
        status: state.map { ContainerStatus(state: $0, startedDate: nil, networks: []) }
    )
}

@MainActor
struct ContainerTransitionTests {

    @Test func startShowsPendingTransitionUntilRunningIsObserved() async throws {
        let client = FakeRuntimeClient()
        let stopped = makeContainer(id: "web", state: "stopped")
        client.setContainers([stopped])
        let store = ContainerStore(client: client)
        await store.refresh()

        await store.start(stopped)
        #expect(store.pendingTransitions["web"] == .starting)

        client.setContainers([makeContainer(id: "web", state: "running")])
        await store.refresh()
        #expect(store.pendingTransitions["web"] == nil)
    }

    @Test func stopReconcilesWhenContainerLeavesRunning() async throws {
        let client = FakeRuntimeClient()
        let running = makeContainer(id: "db", state: "running")
        client.setContainers([running])
        let store = ContainerStore(client: client)
        await store.refresh()

        await store.stop(running)
        #expect(store.pendingTransitions["db"] == .stopping)

        client.setContainers([makeContainer(id: "db", state: "stopped")])
        await store.refresh()
        #expect(store.pendingTransitions["db"] == nil)
    }

    @Test func stopDuringARestartEndsIt() async throws {
        let client = FakeRuntimeClient()
        let running = makeContainer(id: "db", state: "running")
        client.setContainers([running])
        let store = ContainerStore(client: client)
        await store.refresh()
        client.duringStop { await store.stop(["db"]) }

        await store.restart(running)
        #expect(!client.commands.contains(["start", "db"]))
        await store.restart(running)
        #expect(client.commands.contains(["start", "db"]))
    }

    @Test func restartingContainerLooksRunningUntilItIsBack() async throws {
        let client = FakeRuntimeClient()
        let running = makeContainer(id: "db", state: "running"), stopped = makeContainer(id: "db", state: "stopped")
        client.setContainers([running])
        let store = ContainerStore(client: client)
        await store.refresh()
        client.duringStop { @MainActor in
            await store.refresh()
            #expect(store.pendingTransitions["db"] == .restarting)
            client.setContainers([stopped])
            await store.refresh()
            #expect(store.looksRunning(stopped))
            client.setContainers([running])
        }

        await store.restart(["db"])
        #expect(store.pendingTransitions["db"] == nil)
        #expect(!store.looksRunning(stopped))
    }

    @Test func timedOutTransitionClearsAndSurfacesMessage() async throws {
        let client = FakeRuntimeClient()
        let running = makeContainer(id: "slow", state: "running")
        client.setContainers([running])
        let store = ContainerStore(client: client, transitionTimeout: .milliseconds(1))
        await store.refresh()

        await store.stop(running)
        try await Task.sleep(for: .milliseconds(20))
        await store.refresh()
        #expect(store.pendingTransitions["slow"] == nil)
        #expect(store.issue?.title.contains("slow") == true)
    }

    @Test func containerThatEndsRightAfterItsStartIsNoError() async throws {
        let client = FakeRuntimeClient()
        let stopped = makeContainer(id: "task", state: "stopped")
        client.setContainers([stopped])
        let store = ContainerStore(client: client, transitionTimeout: .milliseconds(1))
        await store.refresh()

        await store.start(stopped)
        try await Task.sleep(for: .milliseconds(20))
        await store.refresh()
        #expect(store.pendingTransitions["task"] == nil)
        #expect(store.issue == nil)
    }

    @Test func stacksStartInOrderAndStopInReverse() async throws {
        let client = FakeRuntimeClient()
        let labels = { (service: String, dependsOn: String) in
            [Container.projectLabelKey: "shop", "com.docker.compose.service": service, StartOrder.label: dependsOn]
        }
        client.setContainers([
            makeContainer(id: "api", state: "stopped", labels: labels("api", "db:service_healthy:false")),
            makeContainer(id: "db", state: "stopped", labels: labels("db", "")),
        ])
        let store = ContainerStore(client: client)
        await store.refresh()
        await store.start(["api", "db"])
        await store.stop(["api", "db"])
        #expect(client.commands == [["start", "db"], ["start", "api"], ["stop", "api"], ["stop", "db"]])
    }

    @Test func failedCommandClearsTransitionImmediately() async throws {
        let client = FakeRuntimeClient()
        let stopped = makeContainer(id: "broken", state: "stopped")
        client.setContainers([stopped])
        let store = ContainerStore(client: client)
        await store.refresh()

        client.fail(subcommand: "start")
        await store.start(stopped)
        #expect(store.pendingTransitions["broken"] == nil)
        #expect(store.issue != nil)
    }

    @Test func disappearedContainerClearsTransitionSilently() async throws {
        let client = FakeRuntimeClient()
        let running = makeContainer(id: "gone", state: "running")
        client.setContainers([running])
        let store = ContainerStore(client: client)
        await store.refresh()

        await store.stop(running)
        client.setContainers([])
        await store.refresh()
        #expect(store.pendingTransitions["gone"] == nil)
        #expect(store.issue == nil)
    }
}

@MainActor
struct SystemControllerTransitionTests {

    private func status(_ value: String) -> SystemStatus {
        SystemStatus(
            status: value,
            apiServerVersion: "1.0.0",
            apiServerCommit: nil,
            apiServerBuild: nil,
            apiServerAppName: nil,
            appRoot: nil,
            installRoot: nil
        )
    }

    @Test func startWaitsUntilDaemonReportsRunning() async throws {
        let client = FakeRuntimeClient()
        client.enqueueStatuses([status("stopped"), status("stopped"), status("running")])
        let controller = SystemController(client: client)

        try await controller.start()
        #expect(client.commands.contains(["system", "start", "--enable-kernel-install"]))
        if case .running = controller.state {} else {
            Issue.record("expected running state, got \(controller.state)")
        }
        #expect(controller.transition == nil)
    }

    @Test func startFailureThrowsFromTheCommandItself() async throws {
        let client = FakeRuntimeClient()
        client.fail(subcommand: "system")
        let controller = SystemController(client: client)

        await #expect(throws: (any Error).self) {
            try await controller.start()
        }
        #expect(controller.transition == nil)
    }
}

@MainActor
struct RelaunchTests {

    private func project() throws -> ComposeProject {
        try ComposeProject.parse("services:\n  web:\n    image: nginx:1", defaultName: "x")
    }

    @Test func stoppedBuilderIsNotReportedAsRunning() async throws {
        let client = FakeRuntimeClient()
        client.setContainers([makeContainer(id: "buildkit", state: "stopped")])
        #expect(try await client.builderIsRunning() == false)
        client.setContainers([makeContainer(id: "buildkit", state: "running")])
        #expect(try await client.builderIsRunning())
    }

    @Test func failedPullKeepsThePreviousContainer() async throws {
        let client = FakeRuntimeClient()
        client.fail(subcommand: "image")
        let launcher = ComposeLauncher(client: client)
        await launcher.launch(try project())
        #expect(launcher.failedCount == 1)
        #expect(!client.commands.contains { $0.first == "stop" || $0.first == "delete" })
    }

    @Test func successfulRelaunchReplacesTheContainerAfterThePull() async throws {
        let client = FakeRuntimeClient()
        client.setContainers([makeContainer(id: "x-web-1", state: "running", labels: [Container.projectLabelKey: "x", "com.docker.compose.service": "web"])])
        let launcher = ComposeLauncher(client: client)
        await launcher.launch(try project())
        #expect(launcher.runningCount == 1)
        #expect(client.commands.suffix(4).map(\.first) == ["image", "stop", "delete", "run"])
    }

    @Test func anotherContainerWithTheSameNameIsNeverDeleted() async throws {
        let client = FakeRuntimeClient()
        client.setContainers([makeContainer(id: "x-web-1", state: "running")])
        let launcher = ComposeLauncher(client: client)
        await launcher.launch(try project())
        #expect(launcher.failedCount == 1)
        #expect(!client.commands.contains { ["stop", "delete", "run"].contains($0.first) })
    }
}

@MainActor
struct BehaviorTests {
    private static let bootLog = """
    2026-12-22T02:29:49.662Z info vminitd: id: web, pid: 128 started managed process
    2026-12-22T02:29:49.695Z info vminitd: id: web sending signal 15 to process 128
    2026-12-22T02:29:55.003Z info vminitd: id: web, status: 137 managed process exit
    """

    @Test func readsHowAContainerEnded() {
        #expect(ContainerExit.parse(Self.bootLog, id: "web") == ContainerExit(code: 137, wasRequested: true))
        #expect(ContainerExit.parse(Self.bootLog, id: "we") == nil)
        let crash = Self.bootLog + "\nx id: web, pid: 9 started managed process\nx id: web, status: 1 managed process exit"
        #expect(ContainerExit.parse(crash, id: "web") == ContainerExit(code: 1, wasRequested: false))
        #expect(ContainerExit.parse(Self.bootLog + "\nx id: web, pid: 9 started managed process", id: "web") == nil)
    }

    @Test func restartsFollowThePolicy() {
        let crash = ContainerExit(code: 1, wasRequested: false), success = ContainerExit(code: 0, wasRequested: false)
        #expect(RestartSupervisor.delay(policy: .always, exit: success, attempt: 0) == .milliseconds(100))
        #expect(RestartSupervisor.delay(policy: .always, exit: crash, attempt: 20) == .seconds(60))
        #expect(RestartSupervisor.delay(policy: .always, exit: ContainerExit(code: 137, wasRequested: true), attempt: 0) == nil)
        #expect(RestartSupervisor.delay(policy: .onFailure(maximumRetries: 2), exit: crash, attempt: 1) != nil)
        #expect(RestartSupervisor.delay(policy: .onFailure(maximumRetries: 2), exit: crash, attempt: 2) == nil)
        #expect(RestartSupervisor.delay(policy: .onFailure(maximumRetries: nil), exit: success, attempt: 0) == nil)
        #expect(RestartSupervisor.delay(policy: .never, exit: crash, attempt: 0) == nil)
    }

    @Test func stoppedContainersStayStoppedAfterASystemStart() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let supervisor = RestartSupervisor(client: FakeRuntimeClient(), defaults: defaults)
        func container(_ id: String, _ policy: String, _ state: String) -> Container {
            makeContainer(id: id, state: state, labels: [BehaviorLabel.restartPolicy: policy])
        }
        supervisor.remember([container("a", "unless-stopped", "running"), container("b", "unless-stopped", "stopped"), container("c", "always", "stopped")])
        let stopped = [container("a", "unless-stopped", "stopped"), container("b", "unless-stopped", "stopped"), container("c", "always", "stopped"), makeContainer(id: "d", state: "stopped")]
        #expect(supervisor.containersToResume(stopped) == ["a", "c"])
    }

    @Test func hostsFilesNameTheServicesOfAStack() throws {
        func service(_ name: String, address: String, network: String, labels: [String: String] = [:]) throws -> Container {
            let source = makeContainer(id: "shop-\(name)-1", state: "running", labels: labels.merging([Container.projectLabelKey: "shop", "com.docker.compose.service": name]) { $1 })
            var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(source)) as? [String: Any])
            var configuration = try #require(object["configuration"] as? [String: Any])
            configuration["networks"] = [["network": network]]
            object["configuration"] = configuration
            object["status"] = ["state": "running", "networks": [["network": network, "ipv4Address": "\(address)/24", "ipv4Gateway": "10.0.0.1"]]]
            return try JSONDecoder().decode(Container.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let web = try service("web", address: "10.0.0.2", network: "front", labels: [BehaviorLabel.extraHosts: "mac=host-gateway,api=1.2.3.4"])
        let db = try service("db", address: "10.0.0.3", network: "front", labels: [BehaviorLabel.aliases: "postgres"])
        let hidden = try service("hidden", address: "10.0.1.4", network: "back")
        let lines = HostsFiles.contents(for: web, among: [web, db, hidden]).split(separator: "\n").map(String.init)
        #expect(lines.contains("10.0.0.2 shop-web-1 web"))
        #expect(lines.contains("10.0.0.3 shop-db-1 db postgres"))
        #expect(lines.contains("10.0.0.1 host.docker.internal gateway.docker.internal host.container.internal"))
        #expect(lines.contains("10.0.0.1 mac"))
        #expect(lines.contains("1.2.3.4 api"))
        #expect(!lines.contains { $0.contains("hidden") })
    }
}
