import Foundation
import Observation

/// A command whose progress is shown while it runs, such as a pull or a build.
@Observable
@MainActor
final class CommandRun {
    private(set) var lines: [LogLine] = []
    private(set) var progress: CommandProgress?
    private(set) var isRunning = false
    private(set) var error: String?
    private(set) var hasSucceeded = false

    private let client = ContainerCLI()
    private var task: Task<Void, Never>?
    private static let capacity = 3000

    var hasStarted: Bool { isRunning || hasSucceeded || error != nil }

    /// Runs the command, and the fallback instead when the command fails with a matching error.
    /// Returns whether it succeeded.
    @discardableResult
    func run(_ arguments: [String], fallback: [String]? = nil, when isFallbackError: @escaping (String) -> Bool = { _ in false }) async -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        reset()
        let task = Task { await execute(arguments, fallback: fallback, when: isFallbackError) }
        self.task = task
        await task.value
        isRunning = false
        return hasSucceeded
    }

    func cancel() {
        task?.cancel()
    }

    private func reset() {
        hasSucceeded = false
        error = nil
        lines = []
        progress = nil
    }

    private func execute(_ arguments: [String], fallback: [String]?, when isFallbackError: (String) -> Bool) async {
        do {
            do {
                try await stream(arguments)
            } catch let RuntimeError.commandFailed(_, _, message) where fallback != nil && isFallbackError(message) {
                reset()
                try await stream(fallback ?? [])
            }
            hasSucceeded = true
        } catch {
            // A command that was cancelled may also fail because its process was ended.
            guard !(error is CancellationError), !Task.isCancelled else { return }
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        }
    }

    private func stream(_ arguments: [String]) async throws {
        for try await line in try await client.progressLines(for: arguments) {
            append(line)
        }
        try Task.checkCancellation()
    }

    /// Progress such as “[2/5] Fetching image 40%” updates its step’s line instead of adding one per second.
    private func append(_ text: String) {
        if let update = CommandProgress(line: text), update != progress { progress = update }
        if let step = Self.step(of: text), let last = lines.last, Self.step(of: last.text) == step {
            lines[lines.count - 1] = LogLine(text: text)
            return
        }
        guard !text.isEmpty else { return }
        lines.append(LogLine(text: text))
        if lines.count > Self.capacity { lines.removeFirst(lines.count - Self.capacity) }
    }

    nonisolated static func step(of line: String) -> Substring? {
        line.prefixMatch(of: /\[\d+\/\d+\] [A-Za-z]+/)?.output
    }
}
