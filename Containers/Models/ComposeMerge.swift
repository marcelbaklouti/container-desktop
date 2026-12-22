import Foundation

/// Combines Compose files the way Docker does: later files win, maps merge key by key, lists
/// append, and the short list forms are read as maps first so entries can be replaced.
nonisolated enum ComposeMerge {
    static func merge(_ base: YAMLValue, with override: YAMLValue, path: [String] = []) -> YAMLValue {
        if case let .tagged(tag, value) = override { return tag == .reset ? .null : value }
        if case let .tagged(_, value) = base { return merge(value, with: override, path: path) }
        if override == .null { return base }

        let isServiceField = path.count == 3 && path[0] == "services"
        let field = path.last ?? ""
        if isServiceField, ["command", "entrypoint"].contains(field) { return override }
        if path.count == 4, path[0] == "services", path[2] == "healthcheck", field == "test" { return override }

        if let left = asMapping(base, path: path), let right = asMapping(override, path: path) {
            var entries = left
            for entry in right {
                if let index = entries.firstIndex(where: { $0.key == entry.key }) {
                    entries[index].value = merge(entries[index].value, with: entry.value, path: path + [entry.key])
                } else {
                    entries.append(.init(key: entry.key, value: resolveTags(entry.value)))
                }
            }
            return .mapping(entries.filter { !isReset($0, in: right) })
        }
        if let left = base.items, let right = override.items {
            guard isServiceField, let identity = identity(for: field) else { return .sequence(left + right.filter { !left.contains($0) }) }
            var items = left
            for item in right {
                if let index = items.firstIndex(where: { identity($0) == identity(item) }) { items[index] = item } else { items.append(item) }
            }
            return .sequence(items)
        }
        return override
    }

    static func resolveTags(_ value: YAMLValue) -> YAMLValue {
        switch value {
        case let .tagged(tag, inner): tag == .reset ? .null : resolveTags(inner)
        case let .mapping(entries): .mapping(entries.map { .init(key: $0.key, value: resolveTags($0.value)) })
        case let .sequence(items): .sequence(items.map(resolveTags))
        case .null, .scalar: value
        }
    }

    private static func isReset(_ entry: YAMLValue.Entry, in override: [YAMLValue.Entry]) -> Bool {
        if case .tagged(.reset, _)? = override.first(where: { $0.key == entry.key })?.value { return true }
        return false
    }

    private static func asMapping(_ value: YAMLValue, path: [String]) -> [YAMLValue.Entry]? {
        if let entries = value.entries { return entries }
        guard path.first == "services", path.count >= 3, let field = path.last else { return nil }
        let isListForm = path.count == 3 && ["environment", "labels", "networks", "depends_on", "sysctls", "extra_hosts"].contains(field)
            || path.count == 4 && path[2] == "build" && ["args", "labels"].contains(field)
        if path.count == 3, field == "build", let context = value.scalarValue {
            return [.init(key: "context", value: .scalar(context))]
        }
        guard isListForm else { return nil }
        return keyed(value, separators: field == "extra_hosts" ? "=:" : "=")
    }

    /// Reads `KEY=value` lists as a map; a key without a value stays `.null`.
    static func keyed(_ value: YAMLValue, separators: String = "=") -> [YAMLValue.Entry]? {
        if let entries = value.entries { return entries }
        guard let items = value.items else { return nil }
        var entries: [YAMLValue.Entry] = []
        for text in items.compactMap(\.scalarValue) {
            let split = text.firstIndex { separators.contains($0) }
            let key = split.map { String(text[..<$0]) } ?? text
            let value: YAMLValue = split.map { .scalar(String(text[text.index(after: $0)...])) } ?? .null
            entries.removeAll { $0.key == key }
            entries.append(.init(key: key, value: value))
        }
        return entries
    }

    private static func identity(for field: String) -> ((YAMLValue) -> String)? {
        switch field {
        case "volumes":
            { item in
                if let target = item.string("target") { return target }
                let parts = (item.scalarValue ?? "").split(separator: ":").map(String.init)
                return parts.count > 1 ? parts[1] : parts.first ?? ""
            }
        case "secrets", "configs":
            { item in item.string("target") ?? item.string("source") ?? item.scalarValue ?? "" }
        case "ports":
            { item in
                guard let target = item.string("target") else { return item.scalarValue ?? "" }
                return "\(item.string("host_ip").map { "\($0):" } ?? "")\(item.string("published") ?? ""):\(target)\(item.string("protocol").map { "/\($0)" } ?? "")"
            }
        default: nil
        }
    }
}
