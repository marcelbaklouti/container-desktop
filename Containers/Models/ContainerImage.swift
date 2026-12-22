import Foundation

nonisolated struct ContainerImage: Codable, Sendable, Identifiable, Hashable {
    let configuration: ImageConfiguration
    let variants: [ImageVariant]

    /// The name, because the runtime's own identifier is the digest, which every tag of the same image shares.
    var id: String { configuration.name }

    var shortDigest: String {
        let hex = configuration.descriptor.digest.split(separator: ":").last.map(String.init) ?? configuration.descriptor.digest
        return String(hex.prefix(12))
    }

    var realPlatforms: [ImageVariant] {
        variants.filter { $0.platform.os != "unknown" }
    }

    var hostVariant: ImageVariant? {
        realPlatforms.first(where: { $0.platform.architecture == "arm64" }) ?? realPlatforms.first
    }

    var displaySize: Int {
        hostVariant?.size ?? 0
    }

    var hostHistory: [ImageHistoryEntry] {
        hostVariant?.config?.history ?? []
    }

    /// The TCP ports the image says it listens on. The runtime leaves them out, but the steps the image was built in name them.
    var exposedPorts: [Int] {
        var ports: [Int] = []
        for step in hostHistory.compactMap(\.createdBy) {
            guard let match = step.firstMatch(of: /^(?:\/bin\/sh -c #\(nop\)\s+)?EXPOSE\s+(.*)$/) else { continue }
            let list = match.1
            // Without a protocol a port is TCP, unless this is one of the forms where numbers mean something else.
            let isPlain = list.allSatisfy { $0.isNumber || $0.isWhitespace || "/tcpud".contains($0) }
            for port in list.matches(of: /\b(\d+)(\/[a-z]+)?/) {
                guard let number = Int(port.1), port.2 == "/tcp" || (port.2 == nil && isPlain), !ports.contains(number) else { continue }
                ports.append(number)
            }
        }
        return ports.sorted()
    }

    var runtimeConfig: ImageRuntimeConfig? {
        hostVariant?.config?.config
    }
}

nonisolated struct ImageConfiguration: Codable, Sendable, Hashable {
    let name: String
    let descriptor: OCIDescriptor
    let creationDate: String
}

nonisolated struct ImageVariant: Codable, Sendable, Hashable {
    let digest: String
    let platform: Platform
    let size: Int
    let config: ImageVariantConfig?
}

nonisolated struct ImageVariantConfig: Codable, Sendable, Hashable {
    let history: [ImageHistoryEntry]?
    let config: ImageRuntimeConfig?
}

nonisolated struct ImageRuntimeConfig: Codable, Sendable, Hashable {
    let env: [String]?
    let cmd: [String]?
    let entrypoint: [String]?
    let workingDir: String?
    let user: String?
    let labels: [String: String]?

    enum CodingKeys: String, CodingKey {
        case env = "Env"
        case cmd = "Cmd"
        case entrypoint = "Entrypoint"
        case workingDir = "WorkingDir"
        case user = "User"
        case labels = "Labels"
    }
}

nonisolated struct ImageHistoryEntry: Codable, Sendable, Hashable {
    let created: String?
    let createdBy: String?
    let comment: String?
    let emptyLayer: Bool?

    enum CodingKeys: String, CodingKey {
        case created, comment
        case createdBy = "created_by"
        case emptyLayer = "empty_layer"
    }

    /// The step as it stood in the Dockerfile, without what the builder wrapped around it.
    var instruction: String? {
        guard var text = createdBy else { return nil }
        if let range = text.range(of: "/bin/sh -c #(nop) ") {
            text.removeSubrange(range)
        } else if let range = text.range(of: "/bin/sh -c ") {
            text.replaceSubrange(range, with: text.hasPrefix("RUN ") ? "" : "RUN ")
        }
        if text.hasSuffix("# buildkit") { text.removeLast(10) }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
