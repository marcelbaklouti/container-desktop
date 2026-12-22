import Foundation

/// A line of `container system logs` without what only macOS itself needs, and with the Mac’s own way of writing the time.
nonisolated enum SystemLogLine {
    /// Nil for the lines that head the output and aren’t entries.
    static func readable(_ line: String) -> String? {
        if line.hasPrefix("Timestamp ") || line.hasPrefix("Filtering the log data ") { return nil }
        guard let match = line.wholeMatch(of: /(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)\.\d+([+-]\d{4})\s+0x\w+\s+(\w+)\s+0x\w+\s+\d+\s+\d+\s+([^:]+): (?:\([^)]*\) )?(?:\[com\.apple\.container:[^\]]*\] )?(.*)/),
              let date = DateText.date("\(match.1)T\(match.2)\(match.3)")
        else { return line }
        let service = match.5.trimmingPrefix("container-")
        let time = date.formatted(date: .omitted, time: .standard)
        let problem = ["Error", "Fault"].contains(match.4) ? "\(match.4): " : ""
        return "\(time)  \(service)  \(problem)\(match.6)"
    }
}
