import Foundation

/// Puts things that depend on each other in the order they have to start.
nonisolated enum StartOrder {
    static func sorted<Item>(_ items: [Item], name: (Item) -> String, dependencies: (Item) -> [String]) -> [Item] {
        var remaining = items
        let names = Set(items.map(name))
        var ordered: [Item] = []
        var placed = Set<String>()
        while !remaining.isEmpty {
            let ready = remaining.filter { dependencies($0).allSatisfy { !names.contains($0) || placed.contains($0) } }
            guard !ready.isEmpty else { return ordered + remaining }
            ordered += ready
            placed.formUnion(ready.map(name))
            remaining.removeAll { placed.contains(name($0)) }
        }
        return ordered
    }

    /// The label Docker Compose writes too, so migrated stacks keep their order: `db:service_healthy:false,cache:…`.
    static let label = "com.docker.compose.depends_on"

    /// Orders by the labels of Compose services. Names count within their stack only.
    static func sorted<Item>(_ items: [Item], labels: (Item) -> [String: String]) -> [Item] {
        let entries = items.enumerated().map { index, item in
            let labels = labels(item)
            let scope = labels[Container.projectLabelKey] ?? ""
            let dependencies = (labels[label] ?? "").split(separator: ",").compactMap { $0.split(separator: ":").first }
            return (item: item, name: "\(scope)/\(labels["com.docker.compose.service"] ?? String(index))", dependencies: dependencies.map { "\(scope)/\($0)" })
        }
        return sorted(entries, name: \.name, dependencies: \.dependencies).map(\.item)
    }
}
