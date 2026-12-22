import Foundation

/// How lists of things that take up space are sorted.
nonisolated enum ListOrder: String, CaseIterable, Identifiable, Sendable {
    case name, size, date

    var id: String { rawValue }

    /// Sorting by size or date is about finding the largest and the newest, so those come first.
    func sorted<Item>(_ items: [Item], name: (Item) -> String, size: (Item) -> Int, date: (Item) -> String) -> [Item] {
        let byName = items.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        switch self {
        case .name: return byName
        case .size: return byName.enumerated().sorted { (size($1.element), $0.offset) < (size($0.element), $1.offset) }.map(\.element)
        case .date: return byName.enumerated().sorted { (date($1.element), $0.offset) < (date($0.element), $1.offset) }.map(\.element)
        }
    }
}
