import Foundation

nonisolated extension RuntimeClient {
    /// Pulls the Apple silicon variant only. Images published just for Intel are pulled as such,
    /// and the platform to run them with is returned.
    @discardableResult
    func pullImage(_ reference: String, platform: String? = nil, onProgress: @Sendable (CommandProgress) async -> Void = { _ in }) async throws -> String? {
        let base = ["image", "pull", "--progress", "plain"] + RegistryScheme.arguments(forReference: reference)
        do {
            try await run(base + ["--platform", platform ?? "linux/arm64", reference], onProgress: onProgress)
            return platform
        } catch let RuntimeError.commandFailed(_, _, message)
            where platform == nil && message.localizedCaseInsensitiveContains("unsupported platform") {
            try await run(base + ["--platform", "linux/amd64", reference], onProgress: onProgress)
            return "linux/amd64"
        }
    }

    func localImages() async -> [ContainerImage] {
        (try? await decode([ContainerImage].self, from: ["image", "ls", "--format", "json"])) ?? []
    }

    /// The runtime hands out volumes as freshly formatted disks. Docker’s are empty and start with
    /// whatever the image has at the mount path, which databases such as Postgres rely on.
    func fillNewVolume(_ volume: String, fromImage image: String, at target: String, platform: String?) async throws {
        let staging = "/.container-desktop-volume"
        var platformArguments = platform.map { ["--platform", $0] } ?? []
        if platform?.contains("amd64") == true { platformArguments.append("--rosetta") }
        let run = ["run", "--rm", "--progress", "none", "--network", "none", "--user", "0", "--entrypoint", "/bin/sh", "-v", "\(volume):\(staging)"]
        do {
            let script = "rmdir \(staging)/lost+found; if [ -d \"$1\" ]; then cp -a \"$1/.\" \(staging)/; fi"
            _ = try await data(for: run + platformArguments + ["--", image, "-c", script, "sh", target])
        } catch {
            // Images without a shell have no content script to run; an empty volume is still needed.
            _ = try await data(for: run + ["--", "docker.io/library/alpine:3", "-c", "rmdir \(staging)/lost+found || true"])
        }
    }
}
