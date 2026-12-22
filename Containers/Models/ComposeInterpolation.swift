import Foundation

nonisolated struct ComposeError: LocalizedError, Equatable {
    let message: String

    var errorDescription: String? { message }
}

/// Expands `$NAME`, `${NAME}`, and the `:-`, `-`, `:+`, `+`, `:?`, `?` forms Compose supports.
nonisolated struct ComposeInterpolation {
    let environment: [String: String]
    /// Variables that were used without a value or a default.
    private(set) var missing: Set<String> = []

    init(environment: [String: String]) {
        self.environment = environment
    }

    static func expand(_ text: String, environment: [String: String]) throws -> String {
        var interpolation = ComposeInterpolation(environment: environment)
        return try interpolation.expand(text)
    }

    mutating func interpolate(_ value: YAMLValue) throws -> YAMLValue {
        switch value {
        case .null: return .null
        case let .scalar(text): return .scalar(try expand(text))
        case let .sequence(items): return .sequence(try items.map { try interpolate($0) })
        case let .mapping(entries):
            return .mapping(try entries.map { .init(key: $0.key, value: try interpolate($0.value)) })
        case let .tagged(tag, inner): return .tagged(tag, try interpolate(inner))
        }
    }

    mutating func expand(_ text: String) throws -> String {
        guard text.contains("$") else { return text }
        let characters = Array(text)
        var result = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "$", index + 1 < characters.count else {
                result.append(characters[index])
                index += 1
                continue
            }
            switch characters[index + 1] {
            case "$":
                result.append("$")
                index += 2
            case "{":
                let (expression, end) = Self.braced(characters, from: index + 2)
                result += try evaluate(expression)
                index = end
            default:
                let (name, end) = Self.name(characters, from: index + 1)
                result += name.isEmpty ? "$" : value(of: name)
                index = end
            }
        }
        return result
    }

    private mutating func value(of name: String) -> String {
        if let value = environment[name] { return value }
        missing.insert(name)
        return ""
    }

    private static func name(_ characters: [Character], from start: Int) -> (String, Int) {
        var index = start
        while index < characters.count {
            let character = characters[index]
            let isAllowed = character == "_" || (character.isASCII && (character.isLetter || (index > start && character.isNumber)))
            guard isAllowed else { break }
            index += 1
        }
        return (String(characters[start..<index]), index)
    }

    private static func braced(_ characters: [Character], from start: Int) -> (String, Int) {
        var depth = 1
        var index = start
        while index < characters.count {
            if characters[index] == "{" { depth += 1 }
            if characters[index] == "}" { depth -= 1 }
            if depth == 0 { return (String(characters[start..<index]), index + 1) }
            index += 1
        }
        return (String(characters[start...]), index)
    }

    private mutating func evaluate(_ expression: String) throws -> String {
        let (name, end) = Self.name(Array(expression), from: 0)
        guard !name.isEmpty else { throw ComposeError(message: String(localized: "“${\(expression)}” isn’t a valid variable.")) }
        var rest = expression.dropFirst(end)
        guard !rest.isEmpty else { return value(of: name) }

        let treatsEmptyAsUnset = rest.first == ":"
        if treatsEmptyAsUnset { rest = rest.dropFirst() }
        let current = environment[name].flatMap { treatsEmptyAsUnset && $0.isEmpty ? nil : $0 }
        let word = String(rest.dropFirst())
        switch rest.first {
        case "-": return try current ?? expand(word)
        case "+": return current == nil ? "" : try expand(word)
        case "?":
            if let current { return current }
            let reason = try expand(word)
            throw ComposeError(message: reason.isEmpty
                ? String(localized: "The variable \(name) has to be set. Add it to the .env file next to the Compose file.")
                : String(localized: "The variable \(name) has to be set: \(reason)"))
        default: throw ComposeError(message: String(localized: "“${\(expression)}” isn’t a valid variable."))
        }
    }
}

nonisolated enum EnvironmentFile {
    /// Reads `.env` syntax: comments, `export`, quoting, multi-line quoted values, and variables.
    /// Values already in `environment` are available to later lines but aren’t returned.
    static func parse(_ text: String, environment: [String: String] = [:]) throws -> [(key: String, value: String?)] {
        var result: [(key: String, value: String?)] = []
        var known = environment
        var lines = text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)[...]
        while let raw = lines.popFirst() {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard let separator = line.firstIndex(where: { $0 == "=" || $0 == ":" }) else {
                result.append((line, nil))
                continue
            }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            var rest = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }

            let value: String
            if let quote = rest.first, quote == "\"" || quote == "'" {
                while closingQuote(quote, in: rest) == nil, let next = lines.popFirst() { rest += "\n" + next }
                let end = closingQuote(quote, in: rest) ?? rest.endIndex
                let inner = String(rest[rest.index(after: rest.startIndex)..<end])
                value = quote == "'" ? inner : try ComposeInterpolation.expand(unescape(inner), environment: known)
            } else {
                if rest.hasPrefix("#") { rest = "" }
                if let comment = rest.firstRange(of: /\s#/) { rest = String(rest[..<comment.lowerBound]) }
                value = try ComposeInterpolation.expand(rest.trimmingCharacters(in: .whitespaces), environment: known)
            }
            if environment[key] == nil { known[key] = value }
            result.append((key, value))
        }
        return result
    }

    private static func closingQuote(_ quote: Character, in text: String) -> String.Index? {
        var index = text.index(after: text.startIndex)
        while index < text.endIndex {
            if text[index] == "\\", quote == "\"" {
                index = text.index(after: index)
                guard index < text.endIndex else { return nil }
            } else if text[index] == quote {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func unescape(_ text: String) -> String {
        var result = ""
        var characters = text.makeIterator()
        while let character = characters.next() {
            guard character == "\\", let next = characters.next() else {
                result.append(character)
                continue
            }
            switch next {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "r": result.append("\r")
            case "$": result.append("$$")
            case "\"", "\\": result.append(next)
            default: result += "\\\(next)"
            }
        }
        return result
    }
}
