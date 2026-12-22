import Foundation

/// Apple’s runtime doesn’t resolve plain container names. Each container the app launches gets its
/// own `/etc/hosts`, kept up to date with the containers it shares a network with, so `db:5432`
/// works as it does in Docker — and `host.docker.internal` reaches the Mac.
@MainActor
final class HostsFiles {
    nonisolated static let directory = AppSupport.directory.appending(path: "Hosts", directoryHint: .isDirectory)

    private var written: [String: String] = [:]

    /// Creates a hosts file for a container about to launch on `networks`.
    nonisolated static func create(
        serviceNames: [String], networks: [String], project: String?, extraHosts: [String], among containers: [Container]
    ) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: UUID().uuidString)
        let text = contents(own: [], ownNames: serviceNames, networks: Set(networks), project: project, extraHosts: extraHosts, among: containers)
        try Data(text.utf8).write(to: url)
        return url.path
    }

    func sync(_ containers: [Container]) {
        var used: Set<String> = []
        for container in containers {
            guard let path = Self.path(for: container) else { continue }
            used.insert(path)
            let text = Self.contents(for: container, among: containers)
            guard written[path] != text else { continue }
            if Self.overwrite(path, with: text) { written[path] = text }
        }
        removeUnused(keeping: used)
    }

    /// Rewrites in place: the container has this very file mounted, so replacing it would detach it.
    nonisolated private static func overwrite(_ path: String, with text: String) -> Bool {
        guard let handle = FileHandle(forWritingAtPath: path) else { return false }
        defer { try? handle.close() }
        do {
            try handle.write(contentsOf: Data(text.utf8))
            try handle.truncate(atOffset: UInt64(text.utf8.count))
            return true
        } catch {
            return false
        }
    }

    /// Files belong to a launch in progress until their container appears, hence the grace period.
    private func removeUnused(keeping used: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !used.contains(file.path) {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
            guard modified.timeIntervalSinceNow < -3600 else { continue }
            try? FileManager.default.removeItem(at: file)
            written[file.path] = nil
        }
    }

    nonisolated static func path(for container: Container) -> String? {
        container.configuration.mounts.first { $0.destination == "/etc/hosts" && $0.source.hasPrefix(directory.path + "/") }?.source
    }

    nonisolated static func contents(for container: Container, among containers: [Container]) -> String {
        let attachments = container.isRunning ? container.status?.networks ?? [] : []
        return contents(
            own: attachments.compactMap(\.address),
            ownNames: names(of: container),
            networks: Set(container.configuration.networks.map(\.network)),
            project: container.project,
            extraHosts: container.configuration.labels[BehaviorLabel.extraHosts]?.split(separator: ",").map(String.init) ?? [],
            among: containers.filter { $0.id != container.id },
            gateway: attachments.lazy.compactMap(\.ipv4Gateway).first
        )
    }

    nonisolated private static func contents(
        own: [String], ownNames: [String], networks: Set<String>, project: String?, extraHosts: [String],
        among containers: [Container], gateway: String? = nil
    ) -> String {
        var lines = ["127.0.0.1 localhost", "::1 localhost ip6-localhost ip6-loopback"]
        // Until the runtime assigns an address, the container still has to find itself by name.
        lines += (own.isEmpty ? ["127.0.0.1"] : own).map { "\($0) \(ownNames.joined(separator: " "))" }

        let peers = containers.filter(\.isRunning).sorted { left, right in
            let leftIsSibling = left.project == project, rightIsSibling = right.project == project
            return leftIsSibling == rightIsSibling ? left.id < right.id : leftIsSibling
        }
        for peer in peers {
            for attachment in peer.status?.networks ?? [] where networks.contains(attachment.network) {
                if let address = attachment.address { lines.append("\(address) \(names(of: peer).joined(separator: " "))") }
            }
        }

        let gateway = gateway ?? peers.lazy.flatMap { $0.status?.networks ?? [] }.first { networks.contains($0.network) }?.ipv4Gateway
        if let gateway { lines.append("\(gateway) host.docker.internal gateway.docker.internal host.container.internal") }
        for host in extraHosts {
            guard let separator = host.firstIndex(of: "=") else { continue }
            let value = String(host[host.index(after: separator)...])
            guard let address = value == "host-gateway" ? gateway : value else { continue }
            lines.append("\(address) \(host[..<separator])")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    nonisolated private static func names(of container: Container) -> [String] {
        var names = [container.id]
        let aliases = container.configuration.labels[BehaviorLabel.aliases]?.split(separator: ",").map(String.init) ?? []
        for name in [container.serviceName].compactMap(\.self) + aliases where !names.contains(name) { names.append(name) }
        return names
    }
}

nonisolated enum AppSupport {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Container Desktop", directoryHint: .isDirectory)
}

nonisolated extension ContainerNetworkStatus {
    /// The IPv4 address without its prefix length.
    var address: String? {
        ipv4Address.map { String($0.prefix { $0 != "/" }) }
    }
}
