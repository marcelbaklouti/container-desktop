import Foundation

/// Reads a `docker run …` (or `container run …`) command line from a README or shell history into
/// the Run sheet, noting every option Apple’s runtime can’t honor.
nonisolated enum DockerRunCommand {
    private static let valueFlags: [String: String] = [
        "-e": "--env", "-p": "--publish", "-v": "--volume", "-u": "--user", "-w": "--workdir", "-l": "--label",
        "-m": "--memory", "-c": "--cpu-shares", "-h": "--hostname", "-a": "--attach", "--net": "--network", "--dns-opt": "--dns-option",
    ]
    private static let switches: Set<String> = [
        "--detach", "--interactive", "--tty", "--rm", "--privileged", "--init", "--read-only", "--publish-all",
        "--no-healthcheck", "--oom-kill-disable", "--sig-proxy", "--quiet", "--disable-content-trust", "--rosetta", "--ssh", "--virtualization", "--no-dns",
    ]
    private static let shortSwitches: [Character: String] = ["d": "--detach", "i": "--interactive", "t": "--tty", "P": "--publish-all", "q": "--quiet"]

    static func looksLikeCommand(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).firstMatch(of: /^(\$\s+)?(sudo\s+)?(docker|podman|nerdctl|container)\s+(container\s+)?(run|create)\s/) != nil
    }

    @MainActor
    static func parse(_ text: String) -> (configuration: RunConfiguration, notes: [String])? {
        guard looksLikeCommand(text) else { return nil }
        var words = CommandLineText.words(text)[...]
        while let word = words.popFirst(), word != "run", word != "create" {}

        var configuration = RunConfiguration()
        var notes: [String] = []
        var entrypointArguments: [String] = []

        while let word = words.first, word.hasPrefix("-"), word != "-" {
            words.removeFirst()
            if word == "--" { break }
            var name = word
            var value: String?
            if word.hasPrefix("--") {
                if let separator = word.firstIndex(of: "=") {
                    name = String(word[..<separator])
                    value = String(word[word.index(after: separator)...])
                }
                name = valueFlags[name] ?? name
            } else {
                // Short options can be bundled (`-dit`) and carry their value directly (`-p80:80`).
                var letters = word.dropFirst()
                while let letter = letters.first, let long = shortSwitches[letter] {
                    letters.removeFirst()
                    apply(long, "", to: &configuration, notes: &notes)
                }
                guard let letter = letters.first else { continue }
                name = valueFlags["-\(letter)"] ?? "-\(letter)"
                let rest = letters.dropFirst()
                if !rest.isEmpty { value = String(rest.first == "=" ? rest.dropFirst() : rest) }
            }
            if switches.contains(name) {
                if value != "false" { apply(name, "", to: &configuration, notes: &notes) }
                continue
            }
            guard let argument = value ?? words.popFirst() else { break }
            if name == "--entrypoint" { entrypointArguments = Array(CommandLineText.words(argument).dropFirst()) }
            apply(name, argument, to: &configuration, notes: &notes)
        }

        guard let image = words.popFirst() else { return nil }
        configuration.image = image
        configuration.command = RunConfiguration.sheetCommand(entrypointArguments + words)
        return (configuration, notes)
    }

    @MainActor
    private static func apply(_ name: String, _ value: String, to configuration: inout RunConfiguration, notes: inout [String]) {
        switch name {
        case "--detach", "--interactive", "--quiet", "--sig-proxy", "--attach", "--disable-content-trust", "--pull", "--expose", "--cidfile": break
        case "--tty": break
        case "--rm": configuration.removeOnExit = true
        case "--init": configuration.usesInit = true
        case "--read-only": configuration.readOnly = true
        case "--ssh": configuration.forwardSSHAgent = true
        case "--rosetta": configuration.rosetta = true
        case "--no-healthcheck": configuration.healthCheck = nil
        case "--name": configuration.name = value
        case "--hostname": configuration.aliases = value
        case "--network":
            let network = String(value.prefix { $0 != "," })
            if network == "host" {
                notes.append(String(localized: "Containers can’t share the Mac’s network. Publish the ports you need, and reach the Mac at host.docker.internal."))
            } else if !["bridge", "default"].contains(network) {
                configuration.network = network
            }
        case "--network-alias": configuration.aliases = [configuration.aliases, value].filter { !$0.isEmpty }.joined(separator: ", ")
        case "--env":
            let separator = value.firstIndex(of: "=")
            let key = separator.map { String(value[..<$0]) } ?? value
            let text = separator.map { String(value[value.index(after: $0)...]) } ?? ProcessInfo.processInfo.environment[key] ?? ""
            configuration.environment.append(KeyValue(key: key, value: text))
        case "--env-file":
            let path = ComposePath.resolve(value, against: nil)
            if let text = try? String(contentsOfFile: path, encoding: .utf8), let entries = try? EnvironmentFile.parse(text) {
                configuration.environment += entries.map { KeyValue(key: $0.key, value: $0.value ?? "") }
            } else {
                notes.append(String(localized: "The environment file \(value) couldn’t be read. Add its variables yourself."))
            }
        case "--publish":
            configuration.ports.append(TextItem(text: value.contains(":") ? value : "\(value.prefix { $0 != "/" }):\(value)"))
        case "--volume":
            if value.contains("docker.sock") {
                notes.append(String(localized: "There is no Docker socket to share, so tools that control Docker from inside a container won’t work."))
            } else {
                let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
                let isRelative = parts.count > 1 && parts[0].hasPrefix(".")
                configuration.volumes.append(TextItem(text: parts.count > 1 ? "\(ComposePath.resolve(parts[0], against: nil)):\(parts[1])" : ":\(value)"))
                if isRelative { notes.append(String(localized: "“\(parts[0])” is relative to the folder the command was written for. Replace it with a full path.")) }
            }
        case "--mount": applyMount(value, to: &configuration, notes: &notes)
        case "--tmpfs": configuration.tmpfs.append(TextItem(text: value))
        case "--user": configuration.user = value
        case "--workdir": configuration.workingDirectory = value
        case "--label":
            let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if parts[0] == Container.projectLabelKey { configuration.project = parts.last ?? "" } else {
                configuration.labels.append(KeyValue(key: parts[0], value: parts.count > 1 ? parts[1] : ""))
            }
        case "--entrypoint": configuration.entrypoint = CommandLineText.words(value).first ?? ""
        case "--memory":
            guard let bytes = MemoryText.bytes(value) else { break }
            configuration.memory = MemoryText.compact(max(bytes, MemoryText.minimumBytes))
            if bytes < MemoryText.minimumBytes { notes.append(String(localized: "A container needs at least 200 MB, so \(value) is raised.")) }
        case "--cpus":
            guard let cpus = Double(value) else { break }
            configuration.cpus = String(max(1, Int(cpus.rounded(.up))))
            if cpus != cpus.rounded() { notes.append(String(localized: "Only whole CPUs can be assigned, so \(value) becomes \(configuration.cpus).")) }
        case "--platform": configuration.platform = value.contains("amd64") ? .intel : .appleSilicon
        case "--arch": configuration.platform = value == "amd64" ? .intel : .appleSilicon
        case "--shm-size": configuration.sharedMemory = MemoryText.bytes(value).map(MemoryText.compact) ?? value
        case "--ulimit": configuration.ulimits.append(TextItem(text: value))
        case "--cap-add": configuration.addedCapabilities = [configuration.addedCapabilities, value].filter { !$0.isEmpty }.joined(separator: ", ")
        case "--cap-drop": configuration.droppedCapabilities = [configuration.droppedCapabilities, value].filter { !$0.isEmpty }.joined(separator: ", ")
        case "--privileged":
            configuration.addedCapabilities = "ALL"
            notes.append(String(localized: "Each container already runs in its own virtual machine. It gets every capability, but no access to Mac devices."))
        case "--dns": configuration.dnsServers = [configuration.dnsServers, value].filter { !$0.isEmpty }.joined(separator: ", ")
        case "--dns-domain": configuration.dnsDomain = value
        case "--add-host":
            let host = value.replacing(/^([^:=]+)[:=]/, maxReplacements: 1) { "\($0.1)=" }
            configuration.extraHosts.append(TextItem(text: host))
        case "--restart":
            if let policy = RestartPolicy(value) { configuration.restartPolicy = policy }
        case "--health-cmd": configuration.updateHealthCheck { $0.command = HealthCheck.shell(value) }
        case "--health-interval": configuration.updateHealthCheck { $0.interval = DurationText.seconds(value) ?? $0.interval }
        case "--health-timeout": configuration.updateHealthCheck { $0.timeout = DurationText.seconds(value) ?? $0.timeout }
        case "--health-retries": configuration.updateHealthCheck { $0.retries = Int(value) ?? $0.retries }
        case "--health-start-period": configuration.updateHealthCheck { $0.startPeriod = DurationText.seconds(value) ?? $0.startPeriod }
        case "--publish-all":
            notes.append(String(localized: "Publishing every port at once isn’t available. Add the ports you need."))
        default:
            notes.append(String(localized: "“\(name)” has no equivalent in Apple’s runtime and is left out."))
        }
    }

    @MainActor
    private static func applyMount(_ value: String, to configuration: inout RunConfiguration, notes: inout [String]) {
        var fields: [String: String] = [:]
        for part in value.split(separator: ",") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            fields[pair[0]] = pair.count > 1 ? pair[1] : "true"
        }
        guard let target = fields["target"] ?? fields["destination"] ?? fields["dst"] else { return }
        let source = fields["source"] ?? fields["src"]
        let suffix = ["readonly", "ro"].contains { fields[$0] == "true" } ? ":ro" : ""
        if fields["type"] == "tmpfs" {
            apply("--tmpfs", target, to: &configuration, notes: &notes)
        } else {
            apply("--volume", (source.map { "\($0):" } ?? "") + target + suffix, to: &configuration, notes: &notes)
        }
    }
}
