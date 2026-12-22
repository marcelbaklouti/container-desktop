import Foundation

nonisolated enum DateText {
    static func date(_ iso: String) -> Date? {
        try? Date(iso, strategy: .iso8601)
    }

    static func relative(_ iso: String) -> String {
        guard let parsed = date(iso) else { return iso }
        return parsed.formatted(.relative(presentation: .named))
    }

    /// The day and time in the Mac’s own format and time zone.
    static func exact(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .shortened)
    }

    /// The uptime with its number and unit apart, for showing the number large.
    static func uptimeParts(since iso: String) -> (value: String, unit: String)? {
        guard let text = uptime(since: iso), let space = text.firstIndex(where: \.isWhitespace) else { return nil }
        return (String(text[..<space]), text[space...].trimmingCharacters(in: .whitespaces))
    }

    static func uptime(since iso: String) -> String? {
        guard let parsed = date(iso) else { return nil }
        let interval = max(0, Date.now.timeIntervalSince(parsed))
        return Duration.seconds(interval).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide, maximumUnitCount: 1)
        )
    }
}
