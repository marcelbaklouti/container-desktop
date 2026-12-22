import Foundation

/// Reaches the contents of a volume. A volume can only be attached to one running container at a
/// time, so the one that uses it is asked first; otherwise a small helper container opens it.
nonisolated struct VolumeFiles: Sendable {
    static let helperImage = "docker.io/library/alpine:3"
    private static let mountPath = "/volume"

    let client: ContainerCLI
    let volume: String

    private func user() async throws -> (id: String, path: String)? {
        // A helper that is just ending still holds the volume, so its turn is waited out.
        for _ in 0..<40 {
            let containers = try await client.decode([Container].self, from: ["ls", "--format", "json"])
            let found = containers.lazy.filter(\.isRunning).compactMap { container in
                container.configuration.mounts.first { $0.type.volume?.name == volume }.map { (container, $0.destination) }
            }.first
            guard let (container, path) = found else { return nil }
            guard container.configuration.labels[BehaviorLabel.volumeHelper] != nil else { return (container.id, path) }
            let files = ContainerFiles(client: client, containerID: container.id, root: path)
            if (try? await files.isDirectory(path)) == true { return (container.id, path) }
            try await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    private func helper(_ options: [String], _ command: [String]) -> [String] {
        ["run", "--interactive", "--rm", "--progress", "none", "--network", "none", "--label", "\(BehaviorLabel.volumeHelper)=\(volume)"]
            + options + ["--volume", "\(volume):\(Self.mountPath)", Self.helperImage] + command
    }

    /// Gives `body` access to the volume’s files for as long as it runs. The helper container ends
    /// with it, and with the app, because it only lives as long as its input stays open.
    func open(_ body: (ContainerFiles) async -> Void) async throws {
        try await OpenVolumes.shared.waitUntilFree(volume)
        if let user = try await user() {
            await body(ContainerFiles(client: client, containerID: user.id, root: user.path))
            return
        }
        // Running a container with a volume that is gone would create it anew.
        guard try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]).contains(where: { $0.id == volume }) else {
            throw RuntimeError.commandFailed(arguments: ["volume", "inspect", volume], exitCode: 1, message: String(localized: "The volume was deleted."))
        }
        let name = "container-desktop-volume-\(UUID().uuidString.prefix(8).lowercased())"
        let keepOpen = Pipe()
        defer { try? keepOpen.fileHandleForWriting.close() }
        guard let binary = ContainerCLI.locateBinary() else { throw RuntimeError.binaryNotFound }
        let invocation = ProcessInvocation(
            executableURL: binary, arguments: helper(["--name", name], ["cat"]), inputFile: keepOpen.fileHandleForReading
        )
        await OpenVolumes.shared.add(name, volume: volume, input: keepOpen.fileHandleForWriting)
        let run = Task {
            _ = try? await invocation.run()
            await OpenVolumes.shared.remove(name)
        }
        try await withTaskCancellationHandler {
            let deadline = ContinuousClock.now + .seconds(60)
            let files = ContainerFiles(client: client, containerID: name, root: Self.mountPath)
            while (try? await files.isDirectory(Self.mountPath)) != true {
                try Task.checkCancellation()
                if ContinuousClock.now > deadline {
                    run.cancel()
                    throw RuntimeError.commandFailed(arguments: ["run"], exitCode: 1, message: String(localized: "The volume couldn’t be opened."))
                }
                try await Task.sleep(for: .milliseconds(200))
            }
            await body(files)
            try? keepOpen.fileHandleForWriting.close()
            await run.value
        } onCancel: {
            try? keepOpen.fileHandleForWriting.close()
        }
    }

    func backUp(to destination: URL) async throws {
        try await MacArchive.withTemporaryDirectory { workspace in
            let partial = workspace.appending(path: "backup.tar.gz")
            let archive = ["tar", "-czf", "-", "--exclude", "./lost+found", "-C"]
            if let user = try await user() {
                try await client.transfer(["exec", "--user", "0", user.id] + archive + [user.path, "."], to: partial)
            } else {
                try await client.transfer(helper([], archive + [Self.mountPath, "."]), to: partial)
            }
            _ = try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: partial, to: destination)
        }
    }

    /// Fills this volume, which has to be new, from a tar archive with any compression macOS can read.
    func restore(from archive: URL) async throws {
        try await MacArchive.withTemporaryDirectory { workspace in
            let plain = workspace.appending(path: "restore.tar")
            try await MacArchive.convert(archive, to: plain)
            let script = "rmdir \(Self.mountPath)/lost+found; exec tar -xf - -C \(Self.mountPath)"
            try await client.transfer(helper([], ["sh", "-c", script]), from: plain)
        }
    }
}
