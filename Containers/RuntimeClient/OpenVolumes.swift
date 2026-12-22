import Foundation

/// Which volumes a command needs for itself.
nonisolated enum VolumeUse: Equatable, Sendable {
    case all
    case ofContainer(String)
    case named(Set<String>)

    init?(_ arguments: [String]) {
        switch (arguments.first, arguments.dropFirst().first) {
        case ("start", _): self = .ofContainer(arguments.last ?? "")
        case ("run", _), ("create", _): self = .named(Set(arguments.compactMap { $0.split(separator: ":").first.map(String.init) }))
        case ("volume", "delete"): self = .named(Set(arguments.dropFirst(2)))
        case ("volume", "prune"): self = .all
        default: return nil
        }
    }
}

/// The volumes whose files the app shows through a helper container. A volume can only be attached to one
/// running container at a time, so the helpers make way for a command that needs one.
actor OpenVolumes {
    static let shared = OpenVolumes()

    private var helpers: [String: (volume: String, input: FileHandle)] = [:]
    private var commands: [UUID: VolumeUse] = [:]

    func add(_ helper: String, volume: String, input: FileHandle) {
        helpers[helper] = (volume, input)
    }

    func remove(_ helper: String) {
        helpers[helper] = nil
    }

    func isOpen(_ helper: String) -> Bool {
        helpers[helper] != nil
    }

    func waitUntilFree(_ volume: String) async throws {
        while commands.values.contains(where: { use in
            if case let .named(names) = use { names.contains(volume) } else { true }
        }) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Closes the helpers in the way of a command and keeps them away until `end`.
    func begin(_ use: VolumeUse, volumesOfContainer: @Sendable (String) async -> Set<String>) async -> UUID {
        let id = UUID()
        commands[id] = use
        guard !helpers.isEmpty else { return id }
        let needed: Set<String>
        switch use {
        case .all: needed = Set(helpers.values.map(\.volume))
        case let .named(names): needed = names
        case let .ofContainer(container): needed = await volumesOfContainer(container)
        }
        let affected = helpers.filter { needed.contains($0.value.volume) }
        for helper in affected.values { try? helper.input.close() }
        let deadline = ContinuousClock.now + .seconds(10)
        while affected.keys.contains(where: { helpers[$0] != nil }), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return id
    }

    func end(_ id: UUID) {
        commands[id] = nil
    }
}
