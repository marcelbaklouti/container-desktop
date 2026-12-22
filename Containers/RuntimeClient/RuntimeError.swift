import Foundation

nonisolated enum RuntimeError: Error, Sendable, Equatable {
    case binaryNotFound
    case daemonNotRunning
    case commandFailed(arguments: [String], exitCode: Int32, message: String)
    case decodingFailed(arguments: [String], message: String)

    var localizedMessage: String {
        switch self {
        case .binaryNotFound:
            String(localized: "The container tool could not be found.")
        case .daemonNotRunning:
            String(localized: "The container system is not running.")
        case let .commandFailed(_, _, message):
            message.isEmpty ? String(localized: "The container command failed.") : Self.innermostCause(of: message)
        case .decodingFailed:
            String(localized: "The container tool answered in a way this version of Container Desktop doesn’t understand. Make sure both are up to date.")
        }
    }

    /// The runtime wraps an error once per layer: “… (cause: "internalError: "… internalError: "no such file""")”.
    /// Only the innermost says what is wrong.
    private static func innermostCause(of message: String) -> String {
        guard message.contains("(cause: \""),
              let wrapper = message.matches(of: /\b(?:[a-z]+[A-Z]\w*|unknown|timeout|exists): "/).last else { return message }
        let cause = message[wrapper.range.upperBound...].replacing(/["()\s]+$/, with: "")
        return cause.isEmpty ? message : String(cause)
    }
}
