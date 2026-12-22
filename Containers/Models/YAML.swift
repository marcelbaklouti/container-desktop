import Foundation

nonisolated indirect enum YAMLValue: Equatable, Sendable {
    nonisolated enum MergeTag: Equatable, Sendable {
        case reset
        case override
    }

    nonisolated struct Entry: Equatable, Sendable {
        let key: String
        var value: YAMLValue
    }

    case null
    case scalar(String)
    case mapping([Entry])
    case sequence([YAMLValue])
    case tagged(MergeTag, YAMLValue)

    var scalarValue: String? {
        if case let .scalar(value) = self { return value }
        return nil
    }

    var entries: [Entry]? {
        if case let .mapping(entries) = self { return entries }
        return nil
    }

    var items: [YAMLValue]? {
        if case let .sequence(items) = self { return items }
        return nil
    }

    var isTrue: Bool {
        guard let text = scalarValue?.lowercased() else { return false }
        return ["true", "yes", "on"].contains(text)
    }

    /// A scalar or a list of scalars, which Compose accepts interchangeably in many places.
    var strings: [String] {
        switch self {
        case let .scalar(text): text.isEmpty ? [] : [text]
        case let .sequence(items): items.compactMap(\.scalarValue)
        default: []
        }
    }

    subscript(key: String) -> YAMLValue? {
        entries?.first { $0.key == key }?.value
    }

    func string(_ key: String) -> String? {
        self[key]?.scalarValue
    }
}

nonisolated struct YAMLError: Error, Equatable {
    let line: Int
    let message: String
}

/// Reads the YAML that Compose files are written in: block and flow collections, every scalar
/// style, anchors, aliases, and merge keys. Scalars stay text; Compose decides what they mean.
nonisolated struct YAMLParser {
    private let lines: [[Character]]
    private var row = 0
    private var column = 0
    private var anchors: [String: YAMLValue] = [:]

    static func parse(_ source: String) throws -> YAMLValue {
        var parser = YAMLParser(source)
        let value = try parser.blockNode(parentIndent: -1, allowsSequenceAtParent: false, allowsInlineKeys: true)
        try parser.skipBlank()
        guard parser.isAtEnd else { throw parser.error(String(localized: "Unexpected indentation or content.")) }
        return value
    }

    private init(_ source: String) {
        var collected: [[Character]] = []
        for line in source.replacing("\u{FEFF}", with: "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let isMarker = line == "---" || line.hasPrefix("--- ")
            if isMarker || line == "..." {
                if collected.contains(where: { !Self.isBlank($0) }) { break }
                collected.append(isMarker ? Array("   " + line.dropFirst(3)) : [])
            } else {
                collected.append(line.hasPrefix("%") && collected.allSatisfy(Self.isBlank) ? [] : Array(line))
            }
        }
        lines = collected
    }

    private static func isBlank(_ line: [Character]) -> Bool {
        guard let first = line.first(where: { !$0.isWhitespace }) else { return true }
        return first == "#"
    }

    private func error(_ message: String) -> YAMLError {
        YAMLError(line: min(row, max(lines.count - 1, 0)) + 1, message: message)
    }

    private var isAtEnd: Bool { row >= lines.count }

    private var current: Character? {
        guard row < lines.count, column < lines[row].count else { return nil }
        return lines[row][column]
    }

    private func character(at offset: Int) -> Character? {
        guard row < lines.count, column + offset < lines[row].count else { return nil }
        return lines[row][column + offset]
    }

    private func endsToken(at offset: Int) -> Bool {
        character(at: offset).map(\.isWhitespace) ?? true
    }

    private var isDash: Bool { current == "-" && endsToken(at: 1) }

    /// Moves to the next character that is neither whitespace nor part of a comment.
    private mutating func skipBlank() throws {
        while row < lines.count {
            while let character = current, character.isWhitespace {
                if character == "\t", lines[row][..<column].allSatisfy({ $0 == " " }), lines[row].contains(where: { !$0.isWhitespace }) {
                    throw error(String(localized: "Tabs can’t be used for indentation."))
                }
                column += 1
            }
            let startsComment = current == "#" && (column == 0 || lines[row][column - 1].isWhitespace)
            if current != nil && !startsComment { return }
            row += 1
            column = 0
        }
    }

    private mutating func skipSpaces() {
        while let character = current, character.isWhitespace { column += 1 }
    }

    private mutating func expectLineEnd() throws {
        skipSpaces()
        guard current == nil || current == "#" else { throw error(String(localized: "Unexpected text after a value.")) }
    }

    // MARK: Block style

    private mutating func blockNode(parentIndent: Int, allowsSequenceAtParent: Bool, allowsInlineKeys: Bool) throws -> YAMLValue {
        let startRow = row
        var anchor: String?
        var tag: YAMLValue.MergeTag?
        var value = YAMLValue.null

        properties: while true {
            try skipBlank()
            guard !isAtEnd else { break }
            let isNested = column > parentIndent || (allowsSequenceAtParent && column == parentIndent && isDash)
            if row != startRow, !isNested { break }
            switch current {
            case "&":
                column += 1
                anchor = readName()
            case "!":
                switch readName() {
                case "!reset": tag = .reset
                case "!override": tag = .override
                default: break
                }
            default:
                value = try blockContent(parentIndent: parentIndent, allowsKeys: allowsInlineKeys || row != startRow)
                break properties
            }
        }
        if let tag { value = .tagged(tag, value) }
        if let anchor { anchors[anchor] = value }
        return value
    }

    private mutating func readName() -> String {
        var name = ""
        while let character = current, !character.isWhitespace, !",[]{}".contains(character) {
            name.append(character)
            column += 1
        }
        return name
    }

    private mutating func blockContent(parentIndent: Int, allowsKeys: Bool) throws -> YAMLValue {
        if isDash {
            guard allowsKeys else { throw error(String(localized: "A list has to start on its own line.")) }
            return try blockSequence(indent: column)
        }
        if allowsKeys, isKeyAhead { return try blockMapping(indent: column) }
        switch current {
        case "*":
            let value = try alias()
            try expectLineEnd()
            return value
        case "[", "{":
            let value = try flowNode()
            try expectLineEnd()
            return value
        case "\"", "'":
            let text = try quoted()
            try expectLineEnd()
            return .scalar(text)
        case "|", ">":
            return .scalar(try blockScalar(parentIndent: parentIndent))
        default:
            return Self.plainValue(plainMultiline(parentIndent: parentIndent))
        }
    }

    private mutating func alias() throws -> YAMLValue {
        column += 1
        let name = readName()
        guard let value = anchors[name] else { throw error(String(localized: "The alias “\(name)” isn’t defined.")) }
        return value
    }

    private static func plainValue(_ text: String) -> YAMLValue {
        ["", "~", "null", "Null", "NULL"].contains(text) ? .null : .scalar(text)
    }

    private var isKeyAhead: Bool {
        guard let first = current else { return false }
        let line = lines[row]
        var index = column
        if first == "\"" || first == "'" {
            index += 1
            while index < line.count, line[index] != first { index += line[index] == "\\" && first == "\"" ? 2 : 1 }
            index += 1
            while index < line.count, line[index] == " " { index += 1 }
            return index < line.count && line[index] == ":" && (index + 1 == line.count || line[index + 1].isWhitespace)
        }
        guard !"[{|>*".contains(first) else { return false }
        while index < line.count {
            if line[index] == "#", index > column, line[index - 1].isWhitespace { return false }
            if line[index] == ":", index + 1 == line.count || line[index + 1].isWhitespace { return true }
            index += 1
        }
        return false
    }

    private mutating func key() throws -> String {
        if current == "\"" || current == "'" {
            let text = try quoted()
            skipSpaces()
            column += 1
            return text
        }
        var text = ""
        while let character = current {
            if character == ":", endsToken(at: 1) { break }
            text.append(character)
            column += 1
        }
        column += 1
        return text.trimmingCharacters(in: .whitespaces)
    }

    private mutating func blockMapping(indent: Int) throws -> YAMLValue {
        var entries: [YAMLValue.Entry] = []
        var merged: [YAMLValue.Entry] = []
        while true {
            try skipBlank()
            guard !isAtEnd, column == indent, !isDash else { break }
            guard isKeyAhead else { throw error(String(localized: "Expected “key: value”.")) }
            let name = try key()
            let value = try blockNode(parentIndent: indent, allowsSequenceAtParent: true, allowsInlineKeys: false)
            Self.collect(name, value, entries: &entries, merged: &merged)
        }
        if !isAtEnd, column > indent { throw error(String(localized: "This line is indented too far.")) }
        return Self.mapping(entries, merging: merged)
    }

    private static func collect(_ name: String, _ value: YAMLValue, entries: inout [YAMLValue.Entry], merged: inout [YAMLValue.Entry]) {
        if name == "<<" {
            for source in value.items ?? [value] { merged += source.entries ?? [] }
        } else if !entries.contains(where: { $0.key == name }) {
            entries.append(.init(key: name, value: value))
        }
    }

    private static func mapping(_ entries: [YAMLValue.Entry], merging merged: [YAMLValue.Entry]) -> YAMLValue {
        var result = entries
        for entry in merged where !result.contains(where: { $0.key == entry.key }) { result.append(entry) }
        return .mapping(result)
    }

    private mutating func blockSequence(indent: Int) throws -> YAMLValue {
        var items: [YAMLValue] = []
        while true {
            try skipBlank()
            guard !isAtEnd, column == indent, isDash else { break }
            column += 1
            items.append(try blockNode(parentIndent: indent, allowsSequenceAtParent: false, allowsInlineKeys: true))
        }
        if !isAtEnd, column > indent { throw error(String(localized: "This line is indented too far.")) }
        return .sequence(items)
    }

    // MARK: Scalars

    private mutating func plainMultiline(parentIndent: Int) -> String {
        var text = plainLine()
        var blankLines = 0
        while row + 1 < lines.count {
            let next = lines[row + 1]
            guard let start = next.firstIndex(where: { !$0.isWhitespace }) else {
                blankLines += 1
                row += 1
                column = 0
                continue
            }
            guard start > parentIndent, next[start] != "#", !next[..<start].contains("\t") else { break }
            let previous = (row, column)
            (row, column) = (row + 1, start)
            if isKeyAhead {
                (row, column) = previous
                break
            }
            text += blankLines > 0 ? String(repeating: "\n", count: blankLines) : " "
            text += plainLine()
            blankLines = 0
        }
        return text
    }

    private mutating func plainLine() -> String {
        var text = ""
        while let character = current {
            if character == "#", column > 0, lines[row][column - 1].isWhitespace { break }
            text.append(character)
            column += 1
        }
        column = lines[row].count
        return text.trimmingCharacters(in: .whitespaces)
    }

    private mutating func quoted() throws -> String {
        guard let quote = current else { return "" }
        let start = error(String(localized: "A quoted value isn’t closed."))
        column += 1
        var text = ""
        var protectedCount = 0
        while true {
            guard row < lines.count else { throw start }
            guard let character = current else {
                while text.count > protectedCount, text.last?.isWhitespace == true { text.removeLast() }
                var breaks = 0
                repeat {
                    breaks += 1
                    row += 1
                    column = 0
                    skipSpaces()
                } while row < lines.count && current == nil
                text += breaks > 1 ? String(repeating: "\n", count: breaks - 1) : " "
                continue
            }
            column += 1
            if character == quote {
                guard quote == "'", current == "'" else { return text }
                column += 1
                text.append("'")
            } else if character == "\\", quote == "\"" {
                guard let escaped = current else {
                    row += 1
                    column = 0
                    skipSpaces()
                    continue
                }
                column += 1
                text += try escape(escaped)
                protectedCount = text.count
            } else {
                text.append(character)
            }
        }
    }

    private mutating func escape(_ character: Character) throws -> String {
        switch character {
        case "n": return "\n"
        case "t": return "\t"
        case "r": return "\r"
        case "0": return "\0"
        case "e": return "\u{1B}"
        case "x": return try unicode(digits: 2)
        case "u": return try unicode(digits: 4)
        case "U": return try unicode(digits: 8)
        default: return String(character)
        }
    }

    private mutating func unicode(digits: Int) throws -> String {
        let end = column + digits
        guard end <= lines[row].count,
              let value = UInt32(String(lines[row][column..<end]), radix: 16),
              let scalar = Unicode.Scalar(value) else { throw error(String(localized: "Invalid escape in a quoted value.")) }
        column = end
        return String(Character(scalar))
    }

    private mutating func blockScalar(parentIndent: Int) throws -> String {
        let isFolded = current == ">"
        column += 1
        var chomping: Character?
        var indent: Int?
        while let character = current, !character.isWhitespace {
            if character == "+" || character == "-" { chomping = character }
            else if let digit = character.wholeNumberValue, digit > 0 { indent = max(parentIndent, 0) + digit }
            else { throw error(String(localized: "Unexpected text after a value.")) }
            column += 1
        }
        row += 1
        column = 0

        var content: [String] = []
        while row < lines.count {
            let line = lines[row]
            let leading = line.prefix { $0 == " " }.count
            if leading == line.count {
                content.append(indent.map { String(line.dropFirst($0)) } ?? "")
            } else {
                if indent == nil, leading > parentIndent { indent = leading }
                guard let indent, leading >= indent else { break }
                content.append(String(line.dropFirst(indent)))
            }
            row += 1
        }

        let trailing = content.reversed().prefix { $0.isEmpty }.count
        let body = content.dropLast(trailing)
        let text = isFolded ? Self.folded(Array(body)) : body.joined(separator: "\n")
        switch chomping {
        case "-": return text
        case "+": return text + String(repeating: "\n", count: trailing + (body.isEmpty ? 0 : 1))
        default: return body.isEmpty ? "" : text + "\n"
        }
    }

    private static func folded(_ lines: [String]) -> String {
        var text = ""
        var pendingBreaks = 0
        var previousIsIndented = false
        for (index, line) in lines.enumerated() {
            guard !line.isEmpty else {
                pendingBreaks += 1
                continue
            }
            let isIndented = line.first?.isWhitespace == true
            if index > 0 {
                if isIndented || previousIsIndented { pendingBreaks += 1 }
                text += pendingBreaks > 0 ? String(repeating: "\n", count: pendingBreaks) : " "
            }
            text += line
            pendingBreaks = 0
            previousIsIndented = isIndented
        }
        return text
    }

    // MARK: Flow style

    private mutating func flowNode() throws -> YAMLValue {
        try skipBlank()
        switch current {
        case "[": return try flowSequence()
        case "{": return try flowMapping()
        case "*": return try alias()
        case "\"", "'": return .scalar(try quoted())
        case "&":
            column += 1
            let name = readName()
            let value = try flowNode()
            anchors[name] = value
            return value
        case "!":
            _ = readName()
            return try flowNode()
        case nil: throw error(String(localized: "A list or mapping isn’t closed."))
        default: return Self.plainValue(flowPlain())
        }
    }

    private mutating func flowSequence() throws -> YAMLValue {
        column += 1
        var items: [YAMLValue] = []
        while true {
            try skipBlank()
            if current == "]" { break }
            let value = try flowNode()
            try skipBlank()
            if current == ":", let name = value.scalarValue {
                column += 1
                items.append(.mapping([.init(key: name, value: try flowNode())]))
                try skipBlank()
            } else {
                items.append(value)
            }
            guard current == "," else { break }
            column += 1
        }
        guard current == "]" else { throw error(String(localized: "A list or mapping isn’t closed.")) }
        column += 1
        return .sequence(items)
    }

    private mutating func flowMapping() throws -> YAMLValue {
        column += 1
        var entries: [YAMLValue.Entry] = []
        var merged: [YAMLValue.Entry] = []
        while true {
            try skipBlank()
            if current == "}" { break }
            guard let name = try flowNode().scalarValue else { throw error(String(localized: "Expected “key: value”.")) }
            var value = YAMLValue.null
            try skipBlank()
            if current == ":" {
                column += 1
                try skipBlank()
                if current != ",", current != "}" { value = try flowNode() }
                try skipBlank()
            }
            Self.collect(name, value, entries: &entries, merged: &merged)
            guard current == "," else { break }
            column += 1
        }
        guard current == "}" else { throw error(String(localized: "A list or mapping isn’t closed.")) }
        column += 1
        return Self.mapping(entries, merging: merged)
    }

    /// Plain text inside `[…]` or `{…}`. A `${…}` expression is kept whole even though strict YAML
    /// would end the value at its brace.
    private mutating func flowPlain() -> String {
        var text = ""
        var braces = 0
        while let character = current {
            if character == "$", self.character(at: 1) == "{" {
                text += "${"
                column += 2
                braces += 1
                continue
            }
            if braces > 0 {
                if character == "{" { braces += 1 }
                if character == "}" { braces -= 1 }
            } else {
                if ",[]{}".contains(character) { break }
                if character == ":", endsToken(at: 1) || ",[]{}".contains(self.character(at: 1) ?? " ") { break }
                if character == "#", column > 0, lines[row][column - 1].isWhitespace { break }
            }
            text.append(character)
            column += 1
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
