import Foundation

/// What a running `container` command is doing, read from a line of its plain progress output.
nonisolated struct CommandProgress: Equatable, Sendable {
    let title: String
    var detail: String?
    /// How far the whole command is, or nil when it doesn’t say.
    var fraction: Double?

    init(title: String, detail: String? = nil, fraction: Double? = nil) {
        self.title = title
        self.detail = detail
        self.fraction = fraction
    }

    init?(line: String) {
        // “[1/2] Fetching image 95% (8 of 10 blobs, 56.4/59.1 MB, 11.5 MB/s) [7s]”
        if let match = line.wholeMatch(of: /\[(\d+)\/(\d+)\] (.+?)(?: (\d+)%)?(?: \(([^()]*)\))?(?: \[[^\]]*\])?\s*/) {
            let step = Double(match.1) ?? 1, total = max(Double(match.2) ?? 1, 1)
            self.init(
                title: Self.friendlyTitle(String(match.3)),
                detail: match.5.flatMap { Self.friendlyDetail(String($0)) },
                fraction: min((step - 1 + (match.4.flatMap { Double($0) } ?? 0) / 100) / total, 1)
            )
            return
        }
        // “#7 [builder 2/5] RUN npm ci” — stages run side by side, so their steps don’t add up to a total.
        if let match = line.wholeMatch(of: /#\d+ \[(?:[^\]]* )?\d+\/\d+\] (.+)/) {
            self.init(title: String(localized: "Building"), detail: String(match.1))
            return
        }
        if line.contains(/^#\d+ exporting to/) {
            self.init(title: String(localized: "Saving the Image"))
            return
        }
        return nil
    }

    private static func friendlyTitle(_ title: String) -> String {
        if title.hasPrefix("Fetching") { return String(localized: "Downloading") }
        if title.hasPrefix("Unpacking") { return String(localized: "Unpacking") }
        if title.hasPrefix("Pushing") { return String(localized: "Uploading") }
        return title
    }

    private static func friendlyDetail(_ detail: String) -> String? {
        let parts = detail.components(separatedBy: ", ")
            .filter { !$0.hasSuffix("blobs") }
            .map { $0.hasSuffix("/s") ? $0 : $0.replacingOccurrences(of: "/", with: " \(String(localized: "of")) ") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
