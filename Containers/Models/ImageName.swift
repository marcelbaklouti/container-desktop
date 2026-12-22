import Foundation

nonisolated enum ImageName {
    /// Shortens a fully-qualified image reference for display by dropping the
    /// default `docker.io/` registry and the `library/` namespace of official
    /// images. Other registries (ghcr.io, quay.io, …) are kept intact.
    static func short(_ reference: String) -> String {
        var result = reference
        if result.hasPrefix("docker.io/") {
            result.removeFirst("docker.io/".count)
            if result.hasPrefix("library/") {
                result.removeFirst("library/".count)
            }
        }
        return result
    }

    /// The reference without its tag and digest.
    static func repository(_ reference: String) -> String {
        let name = reference.split(separator: "@").first.map(String.init) ?? reference
        guard let colon = name.lastIndex(of: ":"), !name[colon...].contains("/") else { return name }
        return String(name[..<colon])
    }

    /// The words of an image’s name, last one first: the end says what it is, the start who made it.
    static func words(in reference: String) -> [String] {
        repository(short(reference)).lowercased().split { !$0.isLetter && !$0.isNumber }.reversed().map(String.init)
    }

    /// Appends `:latest` when the reference has neither tag nor digest. Only the last path
    /// component can carry a tag — the colon in `localhost:5000/app` is a registry port.
    static func withDefaultTag(_ reference: String) -> String {
        let lastComponent = reference.split(separator: "/").last ?? ""
        return lastComponent.contains(":") || lastComponent.contains("@") ? reference : "\(reference):latest"
    }
}

/// `container` 1.3.0 stopped falling back to plain HTTP, which local development registries need.
/// Only loopback registries opt back in, so credentials and images never cross a network unencrypted.
nonisolated enum RegistryScheme {
    static func arguments(forReference reference: String) -> [String] {
        guard let slash = reference.firstIndex(of: "/") else { return [] }
        return arguments(forServer: String(reference[..<slash]))
    }

    static func arguments(forServer server: String) -> [String] {
        let isLoopback = server.wholeMatch(of: /(localhost|127\.\d+\.\d+\.\d+|\[::1\])(:\d+)?/) != nil
        return isLoopback ? ["--scheme", "http"] : []
    }
}
