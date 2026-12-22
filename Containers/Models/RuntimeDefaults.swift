import Foundation

/// The runtime’s own defaults, as `container system property list` reports them.
nonisolated struct RuntimeProperties: Decodable, Sendable, Equatable {
    struct Resources: Decodable, Sendable, Equatable {
        var cpus: Int?
        var memory: String?
        var rosetta: Bool?
    }
    struct Domain: Decodable, Sendable, Equatable { var domain: String? }
    struct Subnets: Decodable, Sendable, Equatable {
        var subnet: String?
        var subnetv6: String?
    }

    var build: Resources?
    var container: Resources?
    var dns: Domain?
    var network: Subnets?
    var registry: Domain?
}

/// Edits single keys of the runtime’s `config.toml` and leaves everything else in it as it was.
nonisolated struct RuntimeConfigFile: Sendable {
    static let location = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/container/config.toml")

    enum Value: Sendable {
        case number(Int)
        case flag(Bool)
        case text(String)

        fileprivate var toml: String {
            switch self {
            case let .number(value): String(value)
            case let .flag(value): String(value)
            case let .text(value):
                "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            }
        }
    }

    private(set) var text: String

    init(text: String = "") { self.text = text }

    /// Sets `key` in `[section]`. Without a value the key is removed, and the runtime’s default applies.
    mutating func set(_ key: String, in section: String, to value: Value?) {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        let header = lines.firstIndex { Self.sectionName($0) == section }
        let start = header.map { $0 + 1 } ?? lines.count
        let end = lines[start...].firstIndex { Self.sectionName($0) != nil } ?? lines.count
        let existing = lines[start..<end].firstIndex { line in
            guard let separator = line.firstIndex(of: "=") else { return false }
            return line[..<separator].trimmingCharacters(in: .whitespaces) == key
        }
        switch (existing, value) {
        case (nil, nil): return
        case let (index?, nil): lines.remove(at: index)
        case let (index?, value?): lines[index] = "\(key) = \(value.toml)"
        case let (nil, value?):
            if header != nil {
                lines.insert("\(key) = \(value.toml)", at: start)
            } else {
                while lines.last?.isEmpty == true { lines.removeLast() }
                if !lines.isEmpty { lines.append("") }
                lines += ["[\(section)]", "\(key) = \(value.toml)", ""]
            }
        }
        text = lines.joined(separator: "\n")
    }

    private static func sectionName(_ line: String) -> String? {
        line.wholeMatch(of: /\s*\[\s*([^\[\]]+?)\s*\]\s*(#.*)?/).map { String($0.1) }
    }
}
