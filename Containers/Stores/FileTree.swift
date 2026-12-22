import Foundation

/// An item in the tree. A class, because an outline view knows its items by identity.
final class FileNode: NSObject {
    let path: String
    fileprivate(set) var entry: FileEntry
    /// Nothing until the folder has been opened once.
    fileprivate(set) var children: [FileNode]?
    var isExpanded = false

    init(path: String, entry: FileEntry) {
        self.path = path
        self.entry = entry
    }

    var name: String { (path as NSString).lastPathComponent }
    var folder: String { (path as NSString).deletingLastPathComponent }
    var isFolder: Bool { entry.kind == .directory }
}

/// The files of a container or volume, read one folder at a time as they are opened.
@Observable
final class FileTree {
    struct Upload {
        let items: [URL]
        let folder: String
        let replaced: [String]
    }

    let files: ContainerFiles
    /// When the container was created. Volumes have no such start to compare with.
    let createdAt: Date?

    private(set) var roots: [FileNode] = []
    private(set) var matches: [FileNode]?
    private var query = ""
    private(set) var changes: Set<String> = []
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    private(set) var activity: LocalizedStringResource?
    /// Goes up whenever the outline has to be drawn anew.
    private(set) var revision = 0
    var errorMessage: String?
    var selection: [FileNode] = []
    private(set) var showsOnlyChanges = false
    var pendingUpload: Upload?
    /// Items to open up to and select, from the outermost folder in.
    @ObservationIgnored var revealed: [[FileNode]] = []
    /// Folders to open without selecting anything, from the outermost in.
    @ObservationIgnored var opened: [FileNode] = []

    init(files: ContainerFiles, createdAt: Date?) {
        self.files = files
        self.createdAt = createdAt
    }

    var top: [FileNode] { matches ?? roots }

    func children(of node: FileNode?) -> [FileNode] {
        let all = node.map { $0.children ?? [] } ?? top
        return showsOnlyChanges ? all.filter { changes.contains($0.path) } : all
    }

    /// Where new items go: the selected folder, or the one the selected item is in.
    var targetFolder: String {
        guard let node = selection.first else { return files.root }
        return node.isFolder ? node.path : node.folder
    }

    // MARK: Reading

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        async let changes = readChanges()
        do {
            try await read(nil)
            var open = roots.filter(\.isExpanded)
            while !open.isEmpty {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for node in open { group.addTask { try await self.read(node) } }
                    try await group.waitForAll()
                }
                open = open.flatMap { $0.children ?? [] }.filter(\.isExpanded)
            }
            if matches != nil { matches = try await files.search(query).map { FileNode(path: $0.name, entry: $0) } }
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = message(for: error)
        }
        if let found = await changes { self.changes = found }
        hasLoaded = true
        revision += 1
    }

    private func readChanges() async -> Set<String>? {
        guard let createdAt else { return nil }
        return try? await files.changes(since: createdAt)
    }

    /// Reads a folder that is being opened for the first time.
    func open(_ node: FileNode) async -> Bool {
        guard node.children == nil else { return true }
        isLoading = true
        defer { isLoading = false }
        do {
            try await read(node)
            return true
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    private func read(_ node: FileNode?) async throws {
        let folder = node?.path ?? files.root
        let entries = try await files.list(folder)
        let known = Dictionary((node?.children ?? (node == nil ? roots : [])).map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let children = entries.map { entry in
            let path = (folder as NSString).appendingPathComponent(entry.name)
            guard let existing = known[path], existing.isFolder == (entry.kind == .directory) else { return FileNode(path: path, entry: entry) }
            existing.entry = entry
            if !existing.isExpanded { existing.children = nil }
            return existing
        }
        if let node { node.children = children } else { roots = children }
    }

    func search(_ text: String) async {
        guard !text.isEmpty else {
            // What was found and selected is shown where it lives, instead of being lost along with the search.
            if matches != nil { await reveal(selection.map(\.path)) }
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        isLoading = true
        defer { isLoading = false }
        let found = try? await files.search(text)
        guard !Task.isCancelled else { return }
        query = text
        matches = (found ?? []).map { FileNode(path: $0.name, entry: $0) }
        revision += 1
    }

    /// Opens every folder on the way to the items and selects them.
    func reveal(_ paths: [String]) async {
        matches = nil
        revealed = []
        for path in paths where path.hasPrefix(files.root) {
            var level: [FileNode]? = roots
            var trail: [FileNode] = []
            while let node = level?.first(where: { path == $0.path || path.hasPrefix($0.path + "/") }) {
                trail.append(node)
                guard node.path != path, await open(node) else { break }
                level = node.children
            }
            if !trail.isEmpty { revealed.append(trail) }
        }
        revision += 1
    }

    /// Shows only what changed, with the folders on the way to it open. Beyond a few dozen that would be no overview any more.
    func showOnlyChanges(_ isOn: Bool) async {
        showsOnlyChanges = isOn
        revision += 1
        guard isOn else { return }
        var level = roots
        var count = 0
        while showsOnlyChanges, count < 40 {
            let folders = Array(level.filter { $0.isFolder && changes.contains($0.path) }.prefix(40 - count))
            guard !folders.isEmpty else { return }
            await withTaskGroup(of: Void.self) { group in
                for folder in folders { group.addTask { _ = await self.open(folder) } }
            }
            count += folders.count
            opened += folders
            revision += 1
            level = folders.flatMap { $0.children ?? [] }
        }
    }

    // MARK: Changing

    func perform(_ title: LocalizedStringResource, _ operation: @escaping () async throws -> Void) {
        errorMessage = nil
        activity = title
        Task {
            do { try await operation() } catch { errorMessage = message(for: error) }
            activity = nil
        }
    }

    func createFolder(_ name: String) {
        let path = (targetFolder as NSString).appendingPathComponent(name)
        perform("Creating…") { [self] in
            try await files.createDirectory(path)
            await reload()
            await reveal([path])
        }
    }

    func rename(_ node: FileNode, to name: String) {
        guard !name.isEmpty, name != node.name, !name.contains("/") else { return }
        let path = (node.folder as NSString).appendingPathComponent(name)
        perform("Renaming…") { [self] in
            try await files.rename(node.path, to: path)
            await reload()
            await reveal([path])
        }
    }

    func delete(_ nodes: [FileNode]) {
        perform("Deleting…") { [self] in
            for (folder, items) in Dictionary(grouping: Self.outermost(nodes), by: \.folder) {
                try await files.remove(items.map(\.name), in: folder)
            }
            await reload()
        }
    }

    /// Copies items in, unless some would take the place of others. Then the person is asked first.
    func upload(_ items: [URL], to folder: String) {
        perform("Copying…") { [self] in
            let existing = Set(try await files.list(folder).map(\.name))
            let replaced = items.map(\.lastPathComponent).filter(existing.contains)
            if replaced.isEmpty {
                try await copy(items, to: folder)
            } else {
                pendingUpload = Upload(items: items, folder: folder, replaced: replaced)
            }
        }
    }

    func replace(with upload: Upload) {
        perform("Copying…") { [self] in try await copy(upload.items, to: upload.folder) }
    }

    private func copy(_ items: [URL], to folder: String) async throws {
        try await files.upload(items, to: folder)
        await reload()
        await reveal(items.map { (folder as NSString).appendingPathComponent($0.lastPathComponent) })
    }

    /// Copies the items to a folder on this Mac and says where they ended up.
    func save(_ nodes: [FileNode], to destination: URL) async throws -> [URL] {
        var saved: [URL] = []
        for (folder, items) in Dictionary(grouping: Self.outermost(nodes), by: \.folder) {
            saved += try await files.download(items.map(\.name), in: folder, to: destination)
        }
        return saved
    }

    /// Leaves out what goes along with a folder that is in the list too.
    static func outermost(_ nodes: [FileNode]) -> [FileNode] {
        let folders = nodes.filter(\.isFolder).map { $0.path + "/" }
        return nodes.filter { node in !folders.contains { node.path.hasPrefix($0) } }
    }

    func message(for error: any Error) -> String {
        let text = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        return text.contains("failed to find target executable")
            ? String(localized: "This image doesn’t include the shell and tools needed to browse its files.")
            : text
    }
}
