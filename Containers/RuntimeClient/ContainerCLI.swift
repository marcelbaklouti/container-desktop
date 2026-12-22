import Foundation

actor ContainerCLI: RuntimeClient {
    private let searchDirectories: [String]
    private var cachedBinary: URL?

    init(searchDirectories: [String] = ContainerCLI.defaultSearchDirectories) {
        self.searchDirectories = searchDirectories
    }

    nonisolated static var defaultSearchDirectories: [String] {
        var directories = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin"]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            directories.append(contentsOf: path.split(separator: ":").map(String.init))
        }
        return directories
    }

    func data(for arguments: [String], input: Data?) async throws -> Data {
        guard let use = VolumeUse(arguments) else { return try await output(of: arguments, input: input) }
        let command = await OpenVolumes.shared.begin(use) { container in
            let containers = (try? await self.decode([Container].self, from: ["ls", "--all", "--format", "json"])) ?? []
            return Set(containers.first { $0.id == container }?.configuration.mounts.compactMap { $0.type.volume?.name } ?? [])
        }
        let result: Result<Data, any Error>
        do { result = .success(try await output(of: arguments, input: input)) } catch { result = .failure(error) }
        await OpenVolumes.shared.end(command)
        return try result.get()
    }

    private func output(of arguments: [String], input: Data?) async throws -> Data {
        let result = try await ProcessInvocation(executableURL: try binaryURL(), arguments: arguments, input: input).run()
        guard result.exitCode == 0 else {
            throw ContainerCLI.failure(arguments: arguments, result: result)
        }
        return result.standardOutput
    }

    func decode<Value>(_ type: Value.Type, from arguments: [String]) async throws -> Value where Value: Decodable & Sendable {
        let payload = try await data(for: arguments)
        do {
            return try JSONDecoder().decode(Value.self, from: payload)
        } catch {
            throw RuntimeError.decodingFailed(arguments: arguments, message: String(describing: error))
        }
    }

    /// Runs a command that reads its input from a file, or writes its output to one.
    func transfer(_ arguments: [String], from input: URL? = nil, to output: URL? = nil) async throws {
        let inputFile = try input.map { try FileHandle(forReadingFrom: $0) }
        var outputFile: FileHandle?
        if let output {
            try Data().write(to: output)
            outputFile = try FileHandle(forWritingTo: output)
        }
        defer {
            try? inputFile?.close()
            try? outputFile?.close()
        }
        let result = try await ProcessInvocation(
            executableURL: try binaryURL(), arguments: arguments, inputFile: inputFile, outputFile: outputFile
        ).run()
        guard result.exitCode == 0 else { throw ContainerCLI.failure(arguments: arguments, result: result) }
    }

    func lines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> {
        try invocation(for: arguments).stream()
    }

    func progressLines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> {
        try invocation(for: arguments).stream(includingStandardError: true)
    }

    private func invocation(for arguments: [String]) throws -> ProcessInvocation {
        ProcessInvocation(executableURL: try binaryURL(), arguments: arguments)
    }

    nonisolated static func locateBinary(in directories: [String] = ContainerCLI.defaultSearchDirectories) -> URL? {
        let fileManager = FileManager.default
        for directory in directories {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent("container")
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Locates the `container` binary for PRIVILEGED (root) execution. Unlike the unprivileged lookup this
    /// ignores the inherited `$PATH` (which a same-user process can poison) and only accepts a binary in a
    /// trusted system directory whose file and parent directory are root-owned and not writable by group
    /// or others — so the GUI never runs an attacker-replaceable binary as root.
    nonisolated static func locateBinary(privileged: Bool) -> URL? {
        guard privileged else { return locateBinary() }
        let trusted = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin"]
        let fileManager = FileManager.default
        for directory in trusted {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent("container")
            guard fileManager.isExecutableFile(atPath: candidate.path) else { continue }
            if isTrustedForRoot(candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private nonisolated static func isTrustedForRoot(_ path: String) -> Bool {
        func rootOwnedNotWritable(_ target: String) -> Bool {
            var info = stat()
            guard lstat(target, &info) == 0 else { return false }
            let groupOrOtherWritable = (info.st_mode & mode_t(S_IWGRP | S_IWOTH)) != 0
            return info.st_uid == 0 && !groupOrOtherWritable
        }
        let parent = (path as NSString).deletingLastPathComponent
        return rootOwnedNotWritable(path) && rootOwnedNotWritable(parent)
    }

    private func binaryURL() throws -> URL {
        if let cachedBinary {
            return cachedBinary
        }
        guard let url = ContainerCLI.locateBinary(in: searchDirectories) else {
            throw RuntimeError.binaryNotFound
        }
        cachedBinary = url
        return url
    }

    private nonisolated static func failure(arguments: [String], result: ProcessResult) -> RuntimeError {
        failure(arguments: arguments, exitCode: result.exitCode, output: String(decoding: result.standardError, as: UTF8.self))
    }

    nonisolated static func failure(arguments: [String], exitCode: Int32, output raw: String) -> RuntimeError {
        if raw.contains("XPC connection error") || raw.contains("system service has been started") {
            return .daemonNotRunning
        }
        return .commandFailed(arguments: arguments, exitCode: exitCode, message: Self.readableError(raw))
    }

    /// Condenses the CLI's stderr into a concise, human-readable message: drops the `[n/m] …`
    /// progress lines that `container run` streams to stderr, and maps common low-level failures.
    nonisolated static func readableError(_ stderr: String) -> String {
        let lines = stderr
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.range(of: #"^\[\d+/\d+\]"#, options: .regularExpression) == nil }
        let cleaned = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.localizedCaseInsensitiveContains("address already in use") || cleaned.contains("errno: 48") {
            return String(localized: "A published port is already in use — stop whatever is using it (for example, the same stack running in Docker) and try again.")
        }
        if cleaned.contains("storage device attachment is invalid") {
            return String(localized: "One of its volumes is being used by another container. Only one running container can use a volume at a time.")
        }
        if cleaned.contains("401 Unauthorized"), cleaned.contains("no credentials found"), let url = cleaned.firstMatch(of: /https?:\/\/([^\/\s]+)\/v2\/(\S+?)\/manifests/) {
            return String(localized: "“\(imageName(url.2))” doesn’t exist on \(registryName(url.1)), or it’s private. Check the name, or sign in under Registries.")
        }
        if cleaned.contains("404 Not Found"), let url = cleaned.firstMatch(of: /https?:\/\/([^\/\s]+)\/v2\/(\S+?)\/manifests\/(\S+)/) {
            return String(localized: "“\(imageName(url.2))” has no version “\(String(url.3))” on \(registryName(url.1)).")
        }
        if cleaned.contains("429 Too Many Requests") || cleaned.localizedCaseInsensitiveContains("toomanyrequests") {
            return String(localized: "The registry limits how many images can be downloaded in a short time. Try again later, or sign in under Registries to get more.")
        }
        if let host = cleaned.firstMatch(of: /failed to resolve either repository hostname (\S+)/) {
            return String(localized: "\(registryName(host.1)) can’t be reached. Check the name and your internet connection.")
        }
        if let name = cleaned.firstMatch(of: /container with id (\S+) already exists/.ignoresCase()) {
            return String(localized: "There’s already a container named “\(String(name.1))”. Choose another name.")
        }
        guard !cleaned.isEmpty else { return stderr.trimmingCharacters(in: .whitespacesAndNewlines) }
        return cleaned.hasPrefix("Error: ") ? String(cleaned.dropFirst(7)) : cleaned
    }

    private nonisolated static func registryName(_ host: Substring) -> String {
        host.hasSuffix("docker.io") ? "Docker Hub" : String(host)
    }

    private nonisolated static func imageName(_ path: Substring) -> String {
        path.hasPrefix("library/") ? String(path.dropFirst(8)) : String(path)
    }
}
