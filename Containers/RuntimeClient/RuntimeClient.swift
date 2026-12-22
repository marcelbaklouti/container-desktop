import Foundation

nonisolated protocol RuntimeClient: Sendable {
    func data(for arguments: [String], input: Data?) async throws -> Data
    func decode<Value>(_ type: Value.Type, from arguments: [String]) async throws -> Value where Value: Decodable & Sendable
    func lines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error>
    /// Like `lines(for:)`, with the progress that the CLI writes to standard error.
    func progressLines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error>
}

extension RuntimeClient {
    nonisolated func progressLines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> {
        try await lines(for: arguments)
    }

    /// Runs a command and reports each step of its plain progress output.
    nonisolated func run(_ arguments: [String], onProgress: @Sendable (CommandProgress) async -> Void) async throws {
        var last: CommandProgress?
        for try await line in try await progressLines(for: arguments) {
            guard let progress = CommandProgress(line: line), progress != last else { continue }
            last = progress
            await onProgress(progress)
        }
        try Task.checkCancellation()
    }

    nonisolated func data(for arguments: [String]) async throws -> Data {
        try await data(for: arguments, input: nil)
    }

    /// `builder status` lists the builder container in any state, so its presence alone doesn't mean it runs.
    nonisolated func builderIsRunning() async throws -> Bool {
        try await decode([Container].self, from: ["builder", "status", "--format", "json"])
            .contains { $0.status?.state == "running" }
    }
}
