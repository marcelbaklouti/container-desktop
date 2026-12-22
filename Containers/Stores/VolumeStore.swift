import Foundation
import Observation

@Observable
@MainActor
final class VolumeStore {
    private(set) var volumes: [Volume] = []
    private(set) var hasLoaded = false
    var issue: RuntimeIssue?
    private(set) var usedSizes: [String: Int] = [:]

    enum Source {
        case volume(String)
        case backup(URL)

        var title: String {
            switch self {
            case let .volume(name): name
            case let .backup(url): url.lastPathComponent
            }
        }

        var actionTitle: String {
            switch self {
            case .volume: String(localized: "Duplicate Volume")
            case .backup: String(localized: "Restore Backup")
            }
        }

        func suggestedName(existing: Set<String>) -> String {
            let base = switch self {
            case let .volume(name): name
            case let .backup(url):
                url.lastPathComponent.replacing(/(\.tar)?(\.[a-z0-9]{2,4})?$/.ignoresCase(), with: "").replacing(/[^A-Za-z0-9_.-]/, with: "-")
            }
            return existing.contains(base) ? RunConfiguration.nextFreeName(from: base, existing: existing) : base
        }
    }

    private let client: any RuntimeClient

    init(client: any RuntimeClient = ContainerCLI()) {
        self.client = client
    }

    func refresh(surfacingErrors: Bool = false) async {
        do {
            let updated = try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"])
                .sorted { $0.id < $1.id }
            if updated != volumes {
                volumes = updated
            }
            usedSizes = Dictionary(uniqueKeysWithValues: updated.compactMap { volume in
                VolumeStore.usedBytes(path: volume.configuration.source).map { (volume.id, $0) }
            })
            if surfacingErrors { issue = nil }
        } catch {
            if surfacingErrors { issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Refresh Volumes"))) }
        }
        hasLoaded = true
    }

    func poll(every interval: Duration) async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: interval) } catch { return }
        }
    }

    func create(name: String, size: String) async throws {
        var arguments = ["volume", "create"]
        if !size.isEmpty { arguments += ["-s", size] }
        arguments.append(name)
        _ = try await client.data(for: arguments)
        await refresh()
    }

    func backUp(_ volume: Volume, to url: URL) async throws {
        try await VolumeFiles(client: ContainerCLI(), volume: volume.configuration.name).backUp(to: url)
    }

    /// Creates a volume with the contents of another one or of a backup, or not at all.
    func create(name: String, from source: Source) async throws {
        let files = VolumeFiles(client: ContainerCLI(), volume: name)
        _ = try await client.data(for: ["volume", "create", name])
        do {
            switch source {
            case let .backup(url):
                try await files.restore(from: url)
            case let .volume(original):
                try await MacArchive.withTemporaryDirectory { workspace in
                    let archive = workspace.appending(path: "volume.tar.gz")
                    try await VolumeFiles(client: ContainerCLI(), volume: original).backUp(to: archive)
                    try await files.restore(from: archive)
                }
            }
        } catch {
            _ = try? await client.data(for: ["volume", "delete", name])
            throw error
        }
        await refresh()
    }

    func delete(_ volume: Volume) async {
        await perform(["volume", "delete", volume.id], context: .deleteVolume(name: volume.configuration.name, mountedBy: []))
    }

    func prune() async {
        await perform(["volume", "prune"], context: .generic(actionTitle: String(localized: "Couldn’t Delete the Unused Volumes")))
    }

    func delete(_ ids: [String], mountedBy: [String: [String]] = [:]) async {
        await performBulk(ids.map { ["volume", "delete", $0] }) {
            .deleteVolume(name: $0, mountedBy: mountedBy[$0] ?? [])
        }
    }

    private func performBulk(_ commands: [[String]], context: (String) -> IssueMapper.Context) async {
        var firstIssue: RuntimeIssue?
        for command in commands {
            do { _ = try await client.data(for: command) }
            catch {
                if firstIssue == nil { firstIssue = IssueMapper.issue(for: error, context: context(command.last ?? "")) }
            }
        }
        if let firstIssue { issue = firstIssue }
        await refresh()
    }

    private func perform(_ arguments: [String], context: IssueMapper.Context) async {
        do {
            _ = try await client.data(for: arguments)
            await refresh()
        } catch {
            issue = IssueMapper.issue(for: error, context: context)
        }
    }

    nonisolated static func usedBytes(path: String) -> Int? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return Int(info.st_blocks) * 512
    }
}
