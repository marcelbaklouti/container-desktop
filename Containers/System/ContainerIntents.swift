import AppIntents
import Foundation

/// Containers as Shortcuts, Spotlight, and Siri see them.
struct ContainerEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Container"
    static let defaultQuery = ContainerEntityQuery()

    let id: String
    @Property(title: "Image") var image: String
    @Property(title: "Running") var isRunning: Bool

    init(_ container: Container) {
        id = container.id
        image = ImageName.short(container.configuration.image.reference)
        isRunning = container.isRunning
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", subtitle: "\(image)")
    }
}

struct ContainerEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ContainerEntity] {
        try await Self.all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ContainerEntity] {
        try await Self.all().filter { $0.id.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [ContainerEntity] { try await Self.all() }

    static func all() async throws -> [ContainerEntity] {
        do {
            return try await ContainerCLI().decode([Container].self, from: ["ls", "--all", "--format", "json"])
                .filter { !$0.isInternal }
                .map(ContainerEntity.init)
        } catch let error as RuntimeError {
            throw IntentFailure(message: error.localizedMessage)
        }
    }
}

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

private func perform(_ commands: [[String]]) async throws {
    let client = ContainerCLI()
    do {
        for command in commands { _ = try await client.data(for: command) }
    } catch let error as RuntimeError {
        throw IntentFailure(message: error.localizedMessage)
    }
}

struct StartContainerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Container"
    static let description = IntentDescription("Starts a container.")
    @Parameter(title: "Container") var container: ContainerEntity
    static var parameterSummary: some ParameterSummary { Summary("Start \(\.$container)") }

    func perform() async throws -> some IntentResult {
        try await Containers.perform([["start", container.id]])
        return .result()
    }
}

struct StopContainerIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Container"
    static let description = IntentDescription("Stops a running container.")
    @Parameter(title: "Container") var container: ContainerEntity
    static var parameterSummary: some ParameterSummary { Summary("Stop \(\.$container)") }

    func perform() async throws -> some IntentResult {
        try await Containers.perform([["stop", container.id]])
        return .result()
    }
}

struct RestartContainerIntent: AppIntent {
    static let title: LocalizedStringResource = "Restart Container"
    static let description = IntentDescription("Stops a container and starts it again.")
    @Parameter(title: "Container") var container: ContainerEntity
    static var parameterSummary: some ParameterSummary { Summary("Restart \(\.$container)") }

    func perform() async throws -> some IntentResult {
        try await Containers.perform([["stop", container.id], ["start", container.id]])
        return .result()
    }
}

struct ListContainersIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Containers"
    static let description = IntentDescription("Returns your containers, or only the running ones.")
    @Parameter(title: "Only Running", default: true) var onlyRunning: Bool

    func perform() async throws -> some IntentResult & ReturnsValue<[ContainerEntity]> & ProvidesDialog {
        let containers = try await ContainerEntityQuery.all().filter { $0.isRunning || !onlyRunning }
        let names = containers.map(\.id).formatted(.list(type: .and))
        return .result(value: containers, dialog: containers.isEmpty ? "No containers." : "\(names)")
    }
}

struct StartContainerSystemIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Container System"
    static let description = IntentDescription("Starts Apple’s container system.")

    func perform() async throws -> some IntentResult {
        try await Containers.perform([["system", "start", "--enable-kernel-install"]])
        return .result()
    }
}

struct StopContainerSystemIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Container System"
    static let description = IntentDescription("Stops Apple’s container system and every running container.")

    func perform() async throws -> some IntentResult {
        try await Containers.perform([["system", "stop"]])
        return .result()
    }
}

struct ContainerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ListContainersIntent(), phrases: ["Which containers are running in \(.applicationName)"],
            shortTitle: "Get Containers", systemImageName: "shippingbox"
        )
        AppShortcut(
            intent: StartContainerIntent(), phrases: ["Start a container in \(.applicationName)"],
            shortTitle: "Start Container", systemImageName: "play.fill"
        )
        AppShortcut(
            intent: StopContainerIntent(), phrases: ["Stop a container in \(.applicationName)"],
            shortTitle: "Stop Container", systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: RestartContainerIntent(), phrases: ["Restart a container in \(.applicationName)"],
            shortTitle: "Restart Container", systemImageName: "arrow.clockwise"
        )
    }
}
