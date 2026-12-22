import SwiftUI
import AppKit

nonisolated struct LogLine: Identifiable, Hashable {
    let id = UUID()
    let text: String
}

nonisolated struct LogEntry: Identifiable, Hashable, Sendable {
    let id: Int
    let prefix: String?
    let text: String

    var exportLine: String {
        if let prefix { return "\(prefix) | \(text)" }
        return text
    }
}

/// Shared append buffer for log surfaces: coalesces bursts into one UI publish per interval and
/// keeps a bounded ring so log storms can't churn the main actor or grow without limit.
@Observable
@MainActor
final class LogBuffer {
    private(set) var entries: [LogEntry] = []
    private(set) var didTrim = false

    private var pending: [LogEntry] = []
    private var flushTask: Task<Void, Never>?
    private var nextID = 0
    private let capacity: Int
    private let flushInterval: Duration

    init(capacity: Int = 10_000, flushInterval: Duration = .milliseconds(100)) {
        self.capacity = capacity
        self.flushInterval = flushInterval
    }

    func append(_ text: String, prefix: String? = nil) {
        pending.append(LogEntry(id: nextID, prefix: prefix, text: Self.withoutTerminalCodes(text)))
        nextID += 1
        scheduleFlush()
    }

    /// Programs color their output for terminals, which would show up here as “[32m”.
    static func withoutTerminalCodes(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        return text.replacing(/\x1B(?:\[[0-?]*[ -\/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])/, with: "")
    }

    func flushNow() {
        flushTask?.cancel()
        flushTask = nil
        flush()
    }

    /// Drops what one service wrote, before its log is read again from the start.
    func removeAll(prefix: String) {
        pending.removeAll { $0.prefix == prefix }
        entries.removeAll { $0.prefix == prefix }
    }

    func clear() {
        flushTask?.cancel()
        flushTask = nil
        pending = []
        entries = []
        didTrim = false
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self, flushInterval] in
            try? await Task.sleep(for: flushInterval)
            guard !Task.isCancelled else { return }
            self?.flushTask = nil
            self?.flush()
        }
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        entries.append(contentsOf: pending)
        pending = []
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
            didTrim = true
        }
    }
}

@Observable
@MainActor
final class LogSearchModel {
    var isActive = false
    var query = "" {
        didSet { if query != oldValue { rescan() } }
    }
    private(set) var orderedMatches: [Int] = []
    private(set) var matchSet: Set<Int> = []
    private(set) var currentIndex = 0

    private var scannedEntries: [LogEntry] = []
    private var lastScannedID = -1

    var current: Int? {
        orderedMatches.indices.contains(currentIndex) ? orderedMatches[currentIndex] : nil
    }

    var summary: String {
        guard !query.isEmpty else { return "" }
        guard !orderedMatches.isEmpty else { return String(localized: "No Matches") }
        return String(localized: "\(currentIndex + 1) of \(orderedMatches.count)")
    }

    func update(entries: [LogEntry]) {
        if let first = entries.first, let firstScanned = scannedEntries.first, first.id > firstScanned.id {
            let minID = first.id
            orderedMatches.removeAll { $0 < minID }
            matchSet = matchSet.filter { $0 >= minID }
            currentIndex = min(currentIndex, max(orderedMatches.count - 1, 0))
        }
        scannedEntries = entries
        guard !query.isEmpty else { return }
        for entry in entries where entry.id > lastScannedID {
            if entry.text.localizedCaseInsensitiveContains(query) {
                orderedMatches.append(entry.id)
                matchSet.insert(entry.id)
            }
        }
        lastScannedID = entries.last?.id ?? lastScannedID
    }

    func next() {
        guard !orderedMatches.isEmpty else { return }
        currentIndex = (currentIndex + 1) % orderedMatches.count
    }

    func previous() {
        guard !orderedMatches.isEmpty else { return }
        currentIndex = (currentIndex - 1 + orderedMatches.count) % orderedMatches.count
    }

    func dismiss() {
        isActive = false
        query = ""
    }

    /// Full re-scan against a replaced entry set — used when a filter (not an append) changes
    /// which lines are visible.
    func reset(entries: [LogEntry]) {
        scannedEntries = entries
        rescan()
    }

    private func rescan() {
        orderedMatches = []
        matchSet = []
        currentIndex = 0
        lastScannedID = -1
        guard !query.isEmpty else { return }
        for entry in scannedEntries where entry.text.localizedCaseInsensitiveContains(query) {
            orderedMatches.append(entry.id)
            matchSet.insert(entry.id)
        }
        lastScannedID = scannedEntries.last?.id ?? -1
    }
}

/// Turns the lines shown into the lines wanted. Logs mostly grow at the end and lose lines at the start.
nonisolated struct LogUpdate: Equatable {
    let dropped: Int
    /// Where the new lines start, or nothing if the text has to be written anew.
    let appendedFrom: Int?

    init(shown: [Int], wanted: [LogEntry]) {
        let first = wanted.first?.id ?? .max
        let dropped = shown.prefix { $0 < first }.count
        let kept = shown.dropFirst(dropped)
        let continues = !kept.isEmpty && kept.count <= wanted.count && zip(kept, wanted).allSatisfy { $0 == $1.id }
        self.dropped = continues ? dropped : shown.count
        appendedFrom = continues ? kept.count : nil
    }
}

/// Log lines as one text, so that any part of it can be selected and copied.
struct LogPane: NSViewRepresentable {
    let entries: [LogEntry]
    var colorForPrefix: (String) -> Color = { _ in .secondary }
    let search: LogSearchModel
    @Binding var follow: Bool
    /// In line with what stands above it.
    var inset: CGFloat = 16

    func makeCoordinator() -> Coordinator { Coordinator(follow: $follow) }

    func makeNSView(context: Context) -> NSScrollView {
        let text = NSTextView(usingTextLayoutManager: false)
        text.isEditable = false
        text.isRichText = false
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: inset - 5, height: 12)
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel(String(localized: "Logs"))
        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        context.coordinator.text = text
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.scrolled), name: NSScrollView.didLiveScrollNotification, object: scroll
        )
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.follow = $follow
        context.coordinator.show(entries, colorForPrefix: colorForPrefix)
        context.coordinator.highlight(search.query, in: search.matchSet, current: search.current)
        context.coordinator.scrollToEnd(isFollowing: follow && search.current == nil)
    }

    final class Coordinator: NSObject {
        var follow: Binding<Bool>
        weak var text: NSTextView?
        private var shown: [Int] = []
        /// How long each line is, with its line break.
        private var lengths: [Int] = []
        private var highlighted: (query: String, matches: Set<Int>, current: Int?) = ("", [], nil)
        private var wasFollowing = false
        private var lastEnd: Int?

        private static let paragraph: NSParagraphStyle = {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            return style
        }()

        init(follow: Binding<Bool>) { self.follow = follow }

        func show(_ entries: [LogEntry], colorForPrefix: (String) -> Color) {
            guard let storage = text?.textStorage else { return }
            let update = LogUpdate(shown: shown, wanted: entries)
            guard update.dropped > 0 || (update.appendedFrom ?? 0) < entries.count else { return }
            let added = entries[(update.appendedFrom ?? 0)...]
            let addition = NSMutableAttributedString()
            storage.beginEditing()
            storage.deleteCharacters(in: NSRange(location: 0, length: lengths.prefix(update.dropped).reduce(0, +)))
            lengths.removeFirst(update.dropped)
            for entry in added {
                let start = addition.length
                if let prefix = entry.prefix {
                    addition.append(NSAttributedString(string: "\(prefix) | ", attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor(colorForPrefix(prefix)),
                        .paragraphStyle: Self.paragraph,
                    ]))
                }
                addition.append(NSAttributedString(string: entry.text + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: Self.paragraph,
                ]))
                lengths.append(addition.length - start)
            }
            storage.append(addition)
            storage.endEditing()
            shown = entries.map(\.id)
            if !highlighted.query.isEmpty { highlighted.query = "" }
        }

        func highlight(_ query: String, in matches: Set<Int>, current: Int?) {
            guard (query, matches, current) != highlighted, let text, let storage = text.textStorage else { return }
            let moved = current != highlighted.current || query != highlighted.query
            storage.beginEditing()
            storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: storage.length))
            var start = 0
            var target: NSRange?
            for (id, length) in zip(shown, lengths) {
                let line = NSRange(location: start, length: length)
                start += length
                guard !query.isEmpty, matches.contains(id) else { continue }
                if id == current { target = line }
                var rest = line
                while case let found = (storage.string as NSString).range(of: query, options: .caseInsensitive, range: rest), found.length > 0 {
                    storage.addAttribute(.backgroundColor, value: id == current ? NSColor.systemOrange.withAlphaComponent(0.55) : .systemYellow.withAlphaComponent(0.35), range: found)
                    rest = NSRange(location: found.upperBound, length: line.upperBound - found.upperBound)
                }
            }
            storage.endEditing()
            highlighted = (query, matches, current)
            if moved, let target { text.scrollRangeToVisible(target) }
        }

        func scrollToEnd(isFollowing: Bool) {
            defer { wasFollowing = isFollowing; lastEnd = shown.last }
            guard isFollowing, !wasFollowing || lastEnd != shown.last, let text else { return }
            if let container = text.textContainer { text.layoutManager?.ensureLayout(for: container) }
            text.scrollToEndOfDocument(nil)
        }

        /// Scrolling up means reading something, so new lines shouldn’t pull it away. At the end they may again.
        @objc func scrolled(_ notification: Notification) {
            guard let scroll = notification.object as? NSScrollView, let height = scroll.documentView?.frame.height else { return }
            let isAtEnd = scroll.contentView.bounds.maxY >= height - 24
            if follow.wrappedValue != isAtEnd { follow.wrappedValue = isAtEnd }
        }
    }
}

struct LogSearchBar: View {
    let search: LogSearchModel
    var focus: FocusState<Bool>.Binding

    var body: some View {
        @Bindable var search = search
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search logs", text: $search.query)
                .textFieldStyle(.plain)
                .focused(focus)
                .onSubmit { search.next() }
                .onKeyPress(.escape) {
                    search.dismiss()
                    return .handled
                }
            if !search.query.isEmpty {
                Text(search.summary)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button { search.previous() } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless)
                .disabled(search.orderedMatches.isEmpty)
                .help("Previous Match")
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Button { search.next() } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless)
                .disabled(search.orderedMatches.isEmpty)
                .help("Next Match")
                .keyboardShortcut("g", modifiers: .command)
            Button("Done") { search.dismiss() }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        Divider()
    }
}

@MainActor
enum LogExporter {
    static func copyAll(_ entries: [LogEntry]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entries.map(\.exportLine).joined(separator: "\n"), forType: .string)
    }

    static func save(_ entries: [LogEntry], suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try entries.map(\.exportLine).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSApp.presentError(error)
        }
    }
}

/// Shown while a log has no lines: a spinner at first, since most logs arrive within a moment.
struct EmptyLogView: View {
    let description: LocalizedStringKey
    @State private var isWaiting = true

    var body: some View {
        Group {
            if isWaiting {
                ProgressView()
            } else {
                ContentUnavailableView("No Log Output", systemImage: "text.alignleft", description: Text(description))
            }
        }
        .task {
            guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            isWaiting = false
        }
    }
}
