import Foundation

nonisolated struct KubernetesCluster: Decodable, Sendable, Identifiable, Hashable {
    struct Configuration: Decodable, Sendable, Hashable {
        struct Node: Decodable, Sendable, Hashable {
            let name: String
            let roles: [String]
        }

        let name: String
        let kubernetesVersion: String
        let nodes: [Node]
        let creationDate: String?
        let remove: Bool?
        let sharedImageStore: Bool?
    }

    struct Status: Decodable, Sendable, Hashable {
        struct Node: Decodable, Sendable, Hashable {
            let name: String
            let status: String
            let addresses: [String]?
            let ports: [String]?
        }

        let state: String
        let nodes: [Node]
    }

    let id: String
    let configuration: Configuration
    let status: Status

    var isRunning: Bool { status.state == "running" }

    /// `cluster create` adds a context named after the cluster to `~/.kube/config`.
    var kubectlCommand: String { "kubectl --context \(configuration.name) get nodes" }
}

nonisolated struct ClusterOptions: Sendable {
    var name = "cluster-dev"
    var workers = 0
    var cpus = ""
    var memory = ""
    var nodeImage = ""
    var sharesImages = false

    /// The runtime’s own rule for cluster names.
    var isValid: Bool { name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]{0,62}/) != nil }

    var arguments: [String] {
        var arguments = ["cluster", "create", "--name", name]
        if !cpus.isEmpty { arguments += ["--cpus", cpus] }
        if !memory.isEmpty { arguments += ["--memory", memory] }
        if !nodeImage.isEmpty { arguments += ["--node-image", nodeImage] }
        if workers > 0 {
            var group = "count=\(workers)"
            if !cpus.isEmpty { group += ",cpus=\(cpus)" }
            if !memory.isEmpty { group += ",memory=\(memory)" }
            arguments += ["--workers", group]
        }
        if sharesImages { arguments.append("--shared-image-store") }
        return arguments
    }
}
