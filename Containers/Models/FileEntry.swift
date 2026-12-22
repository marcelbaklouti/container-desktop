import Foundation

nonisolated struct FileEntry: Identifiable, Hashable, Sendable {
    enum Kind: Sendable {
        case directory
        case file
        case link
        case special
    }

    let name: String
    let kind: Kind
    let size: Int
    let mode: String
    let modified: Date?
    let linkTarget: String?
    /// A link that leads to a folder, as `/bin` does on most systems.
    var leadsToFolder = false

    var id: String { name }

    /// Whether it is a program or script to run.
    var isExecutable: Bool { kind == .file && mode.contains { "xs".contains($0) } }

    var isFolderLike: Bool { kind == .directory || leadsToFolder }

    enum Order: String {
        case name, size, modified
    }

    /// By name folders come first. Items that are alike stay in the order of their names.
    static func sorted(_ entries: [FileEntry], by order: Order, ascending: Bool) -> [FileEntry] {
        entries.sorted { left, right in
            switch order {
            case .size where left.size != right.size:
                return (left.size < right.size) == ascending
            case .modified where left.modified != right.modified:
                return ((left.modified ?? .distantPast) < (right.modified ?? .distantPast)) == ascending
            case .name where left.isFolderLike != right.isFolderLike:
                return left.isFolderLike
            default:
                let comparison = left.name.localizedStandardCompare(right.name)
                return comparison == (ascending || order != .name ? .orderedAscending : .orderedDescending)
            }
        }
    }

    static func withEnclosingFolders(_ paths: Set<String>) -> Set<String> {
        var all = paths
        for path in paths {
            var folder = (path as NSString).deletingLastPathComponent
            while folder.count > 1, all.insert(folder).inserted { folder = (folder as NSString).deletingLastPathComponent }
        }
        return all
    }

    /// Reads `ls -lAn` with or without `--full-time`, which BusyBox and GNU print alike in the C locale. Times are UTC.
    static func parse(listing: String) -> [FileEntry] {
        let lines = listing.split(whereSeparator: \.isNewline)
        let folderLinks = Set(lines.filter { $0.hasPrefix("/") }.map { String($0.dropFirst()) })
        let entries = lines.compactMap { line -> FileEntry? in
            guard var entry = parse(line: String(line)) else { return nil }
            entry.leadsToFolder = entry.kind == .link && folderLinks.contains(entry.name)
            return entry
        }
        return sorted(entries, by: .name, ascending: true)
    }

    private static func parse(line: String) -> FileEntry? {
        let pattern = /([-bcdlps])([-rwxsStT]{9})\S?\s+\d+\s+\d+\s+\d+\s+(?:\d+,\s*)?(\d+)\s+(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)? \+0000|\w{3}\s+\d+\s+[\d:]+) (.+)/
        guard let match = line.wholeMatch(of: pattern) else { return nil }
        let kind: Kind = switch match.1 {
        case "d": .directory
        case "-": .file
        case "l": .link
        default: .special
        }
        var name = String(match.5)
        var target: String?
        if kind == .link, let arrow = name.range(of: " -> ") {
            target = String(name[arrow.upperBound...])
            name = String(name[..<arrow.lowerBound])
        }
        return FileEntry(
            name: name, kind: kind, size: kind == .file ? Int(match.3) ?? 0 : 0, mode: String(match.2),
            modified: date(from: match.4.split(separator: " ").map(String.init)), linkTarget: target
        )
    }

    /// “2026-12-22 03:56:36 +0000”, or the short “Dec 22 03:56” and “Jan 1 1970” of tools that can’t print more.
    /// A short time without a year is at most a year ago.
    private static func date(from parts: [String], now: Date = .now) -> Date? {
        guard parts.count == 3 else { return nil }
        if parts[0].contains("-") { return DateText.date("\(parts[0])T\(parts[1].prefix(8))Z") }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard let month = months.firstIndex(of: parts[0]), let day = Int(parts[1]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let clock = parts[2].split(separator: ":").compactMap { Int($0) }
        guard clock.count == 2 else {
            return Int(parts[2]).flatMap { calendar.date(from: DateComponents(year: $0, month: month + 1, day: day)) }
        }
        let year = calendar.component(.year, from: now)
        let candidates = [year, year - 1].compactMap {
            calendar.date(from: DateComponents(year: $0, month: month + 1, day: day, hour: clock[0], minute: clock[1]))
        }
        return candidates.first { $0 <= now.addingTimeInterval(86_400) }
    }
}
