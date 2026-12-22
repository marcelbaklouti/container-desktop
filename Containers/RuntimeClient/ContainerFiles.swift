import Foundation

/// The files of a running container, reached through commands run inside it. Unlike `container copy`
/// this also sees what’s in mounted volumes.
nonisolated struct ContainerFiles: Sendable {
    static let maximumEditableSize = 1_048_576
    static let maximumMatches = 500

    let client: ContainerCLI
    let containerID: String
    /// Where browsing starts, and as far up as it goes.
    let root: String

    private func execute(_ script: String, _ arguments: [String], input: Data? = nil) async throws -> Data {
        let interactive = input == nil ? [] : ["--interactive"]
        return try await client.data(
            for: ["exec"] + interactive + ["--user", "0", "--env", "LC_ALL=C", "--env", "TZ=UTC0", containerID, "sh", "-c", script, "sh"] + arguments,
            input: input
        )
    }

    func list(_ directory: String) async throws -> [FileEntry] {
        // After the listing come the links that lead to folders, each behind a slash, which no name can contain.
        let script = """
        cd "$1" && { ls -lAn --full-time 2>/dev/null || ls -lAn; } && for item in .* *; do
            if [ -L "$item" ] && [ -d "$item" ]; then echo "/$item"; fi
        done
        """
        return FileEntry.parse(listing: String(decoding: try await execute(script, [directory]), as: UTF8.self))
    }

    /// Items anywhere below the root whose name contains the text. Their names are full paths.
    func search(_ text: String) async throws -> [FileEntry] {
        let literal = text.reduce(into: "") { $0 += "*?[]\\".contains($1) ? "\\\($1)" : String($1) }
        let script = """
        ls -ld --full-time / >/dev/null 2>&1 && time=--full-time
        find "$1" \\( -path /proc -o -path /sys -o -path /dev \\) -prune -o -iname "$2" -exec ls -ldn $time {} + 2>/dev/null | head -n \(Self.maximumMatches)
        """
        return FileEntry.parse(listing: String(decoding: try await execute(script, [root, "*\(literal)*"]), as: UTF8.self)).filter { $0.name != root }
    }

    /// Paths written to since the given time, leaving out mounted volumes and what the runtime itself puts in place.
    func changes(since date: Date) async throws -> Set<String> {
        let minutes = max(1, Int((Date.now.timeIntervalSince(date) / 60).rounded(.up)))
        let output = try await execute("find \"$1\" -xdev -mmin -\"$2\" 2>/dev/null | head -n 20000", [root, String(minutes)])
        return FileEntry.withEnclosingFolders(Set(String(decoding: output, as: UTF8.self).split(separator: "\n").map(String.init)).subtracting(Self.writtenByRuntime))
    }

    private static let writtenByRuntime: Set = [
        "/", "/dev", "/proc", "/sys", "/lost+found", "/etc", "/etc/hostname", "/etc/hosts", "/etc/resolv.conf",
    ]

    /// The folder a path leads to once every link is followed, or nothing if it isn’t one.
    func realDirectory(_ path: String) async throws -> String? {
        let output = try await execute("if [ -d \"$1\" ]; then cd \"$1\" && pwd -P; fi", [path])
        let resolved = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines)
        return resolved.isEmpty ? nil : resolved
    }

    func rename(_ path: String, to newPath: String) async throws {
        let script = "if [ -e \"$2\" ] || [ -L \"$2\" ]; then echo \"An item with this name already exists.\" >&2; exit 1; fi; mv \"$1\" \"$2\""
        _ = try await execute(script, [path, newPath])
    }

    func isDirectory(_ path: String) async throws -> Bool {
        try await !execute("if [ -d \"$1\" ]; then echo yes; fi", [path]).isEmpty
    }

    func read(_ path: String) async throws -> Data {
        try await execute("cat \"$1\"", [path])
    }

    /// Writes into the existing file, which keeps its owner and permissions.
    func write(_ data: Data, to path: String) async throws {
        _ = try await execute("cat > \"$1\"", [path], input: data)
    }

    func createDirectory(_ path: String) async throws {
        _ = try await execute("mkdir \"$1\"", [path])
    }

    func remove(_ names: [String], in directory: String) async throws {
        _ = try await execute("cd \"$1\" && shift && for name; do rm -rf \"./$name\" || exit 1; done", [directory] + names)
    }

    /// Copies items to a folder on this Mac without replacing anything there.
    func download(_ names: [String], in directory: String, to destination: URL) async throws -> [URL] {
        try await MacArchive.withTemporaryDirectory { workspace in
            let archive = workspace.appending(path: "files.tar")
            let unpacked = workspace.appending(path: "files", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
            try await client.transfer(
                ["exec", "--user", "0", containerID, "tar", "-cf", "-", "-C", directory] + names.map { "./" + $0 }, to: archive
            )
            try await MacArchive.unpack(archive, into: unpacked)
            return try names.map { name in
                let target = Self.unusedURL(for: name, in: destination)
                try FileManager.default.moveItem(at: unpacked.appending(path: name), to: target)
                return target
            }
        }
    }

    func upload(_ items: [URL], to directory: String) async throws {
        try await MacArchive.withTemporaryDirectory { workspace in
            let archive = workspace.appending(path: "files.tar")
            try await MacArchive.pack(items, into: archive)
            try await client.transfer(
                ["exec", "--interactive", "--user", "0", containerID, "tar", "-xf", "-", "-C", directory], from: archive
            )
        }
    }

    static func unusedURL(for name: String, in directory: URL) -> URL {
        let original = directory.appending(path: name)
        let base = original.deletingPathExtension().lastPathComponent, suffix = original.pathExtension
        var candidate = original
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appending(path: suffix.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(suffix)")
            number += 1
        }
        return candidate
    }
}
