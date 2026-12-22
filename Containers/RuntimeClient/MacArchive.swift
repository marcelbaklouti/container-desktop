import Foundation

/// Packs and unpacks tar archives with the system’s own `tar`.
nonisolated enum MacArchive {
    /// Leaves out what only macOS understands, and hands the files to root as Docker does.
    static func pack(_ items: [URL], into archive: URL) async throws {
        var arguments = ["-cf", archive.path, "--no-mac-metadata", "--no-xattrs", "--uid", "0", "--gid", "0"]
        for item in items { arguments += ["-C", item.deletingLastPathComponent().path, "./" + item.lastPathComponent] }
        try await run(arguments)
    }

    static func unpack(_ archive: URL, into directory: URL) async throws {
        try await run(["-xf", archive.path, "-C", directory.path])
    }

    /// Rewrites an archive as an uncompressed one, which every `tar` reads.
    static func convert(_ archive: URL, to plain: URL) async throws {
        try await run(["-cf", plain.path, "--no-mac-metadata", "@\(archive.path)"])
    }

    private static func run(_ arguments: [String]) async throws {
        let result = try await ProcessInvocation(
            executableURL: URL(filePath: "/usr/bin/tar"), arguments: arguments, environment: ["COPYFILE_DISABLE": "1"]
        ).run()
        guard result.exitCode == 0 else {
            throw RuntimeError.commandFailed(
                arguments: ["tar"], exitCode: result.exitCode,
                message: String(decoding: result.standardError, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    /// A private folder that is removed once `body` is done with it.
    static func withTemporaryDirectory<Value>(_ body: (URL) async throws -> Value) async throws -> Value {
        let directory = FileManager.default.temporaryDirectory.appending(path: "container-desktop-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        return try await body(directory)
    }
}
