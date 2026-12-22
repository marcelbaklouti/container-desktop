import Foundation
import Observation

@Observable
@MainActor
final class ClusterStore {
    private(set) var clusters: [KubernetesCluster] = []
    private(set) var hasLoaded = false
    /// Runtimes before 1.8 can’t manage clusters.
    private(set) var isUnsupported = false
    private(set) var deleting: Set<String> = []
    var issue: RuntimeIssue?

    private let client: any RuntimeClient

    init(client: any RuntimeClient = ContainerCLI()) {
        self.client = client
    }

    func refresh(surfacingErrors: Bool = false) async {
        do {
            let updated = try await client.decode([KubernetesCluster].self, from: ["cluster", "list", "--format", "json"])
            if updated != clusters { clusters = updated }
            isUnsupported = false
        } catch let RuntimeError.commandFailed(_, _, message) where message.contains("unknown command") || message.localizedCaseInsensitiveContains("plugin") {
            isUnsupported = true
        } catch {
            if surfacingErrors { issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Refresh Clusters"))) }
        }
        hasLoaded = true
    }

    func poll(every interval: Duration) async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: interval) } catch { return }
        }
    }

    func delete(_ names: [String]) async {
        for name in names {
            deleting.insert(name)
            defer { deleting.remove(name) }
            do {
                _ = try await client.data(for: ["cluster", "delete", "--name", name])
            } catch {
                issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Delete the Cluster")))
            }
        }
        await refresh()
    }

    func writeKubeconfig(for cluster: KubernetesCluster) async {
        do {
            _ = try await client.data(for: ["cluster", "write-config", "--name", cluster.configuration.name])
        } catch {
            issue = IssueMapper.issue(for: error, context: .generic(actionTitle: String(localized: "Couldn’t Update kubectl’s Configuration")))
        }
    }
}
