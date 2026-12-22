import Foundation

nonisolated enum RunPlatform: String, Hashable {
    case appleSilicon
    case intel
}

struct RunConfiguration {
    var image = ""
    var name = ""
    var project = ""
    var command = ""
    var cpus = ""
    var memory = ""
    var network = ""
    var dnsDomain = ""
    var environment: [KeyValue] = []
    var ports: [TextItem] = []
    var volumes: [TextItem] = []
    var removeOnExit = false
    var readOnly = false
    var entrypoint = ""
    var user = ""
    var workingDirectory = ""
    var labels: [KeyValue] = []
    var tmpfs: [TextItem] = []
    var platform = RunPlatform.appleSilicon
    var rosetta = true
    var forwardSSHAgent = false
    var restartPolicy = RestartPolicy.never
    var healthCheck: HealthCheck?
    var usesInit = false
    var sharedMemory = ""
    var ulimits: [TextItem] = []
    var addedCapabilities = ""
    var droppedCapabilities = ""
    var dnsServers = ""
    var extraHosts: [TextItem] = []
    var aliases = ""

    /// The health check’s command as text; editing it creates the check, clearing it removes it.
    var healthCommand: String {
        get {
            guard let command = healthCheck?.command else { return "" }
            return command.starts(with: ["/bin/sh", "-c"]) && command.count == 3 ? command[2] : RunConfiguration.sheetCommand(command)
        }
        set {
            if newValue.isEmpty { healthCheck = nil } else { updateHealthCheck { $0.command = HealthCheck.shell(newValue) } }
        }
    }

    mutating func updateHealthCheck(_ change: (inout HealthCheck) -> Void) {
        var check = healthCheck ?? HealthCheck(command: [])
        change(&check)
        healthCheck = check
    }

    nonisolated static func list(_ text: String) -> [String] {
        text.split { $0 == "," || $0.isWhitespace }.map(String.init)
    }

    var hasAdvancedValues: Bool {
        !entrypoint.isEmpty || !user.isEmpty || !workingDirectory.isEmpty
            || labels.contains { !$0.key.isEmpty } || tmpfs.contains { !$0.text.isEmpty }
            || platform == .intel || forwardSSHAgent || usesInit
            || ![sharedMemory, addedCapabilities, droppedCapabilities, dnsServers, aliases].allSatisfy(\.isEmpty)
            || ulimits.contains { !$0.text.isEmpty } || extraHosts.contains { !$0.text.isEmpty }
    }

    var isValid: Bool {
        (user.isEmpty || RunConfiguration.isValidUser(user))
            && (workingDirectory.isEmpty || workingDirectory.hasPrefix("/"))
            && !labels.contains { $0.key == Container.projectLabelKey }
            && !ports.contains(where: \.isHalfPort) && !volumes.contains(where: \.isHalfVolume)
            && !environment.contains { $0.key.isEmpty && !$0.value.isEmpty }
    }

    nonisolated static func isValidUser(_ value: String) -> Bool {
        value.allSatisfy { $0.isLetter || $0.isNumber || "_.:-".contains($0) }
    }

    var arguments: [String] { arguments(hostsFile: nil) }

    func arguments(hostsFile: String?) -> [String] {
        var arguments = ["run", "--detach"]
        if removeOnExit { arguments.append("--rm") }
        if readOnly { arguments.append("--read-only") }
        if !name.isEmpty { arguments += ["--name", name] }
        if !cpus.isEmpty { arguments += ["--cpus", cpus] }
        if !memory.isEmpty { arguments += ["--memory", memory] }
        if !network.isEmpty { arguments += ["--network", network] }
        if !dnsDomain.isEmpty { arguments += ["--dns-domain", dnsDomain] }
        if !entrypoint.isEmpty { arguments += ["--entrypoint", entrypoint] }
        if !user.isEmpty { arguments += ["--user", user] }
        if !workingDirectory.isEmpty { arguments += ["--workdir", workingDirectory] }
        if platform == .intel {
            arguments += ["--arch", "amd64"]
            if rosetta { arguments.append("--rosetta") }
        }
        if forwardSSHAgent { arguments.append("--ssh") }
        for variable in environment where !variable.key.isEmpty {
            arguments += ["--env", "\(variable.key)=\(variable.value)"]
        }
        for port in ports where !port.containerPort.isEmpty && !port.hostPort.isEmpty {
            arguments += ["--publish", port.text]
        }
        for volume in volumes where !volume.volumeSource.isEmpty && !volume.volumeTarget.isEmpty {
            arguments += ["--volume", volume.text]
        }
        for path in tmpfs where !path.text.isEmpty {
            arguments += ["--tmpfs", path.text]
        }
        for label in labels where !label.key.isEmpty && label.key != Container.projectLabelKey {
            arguments += ["--label", "\(label.key)=\(label.value)"]
        }
        if !project.isEmpty {
            arguments += ["--label", "\(Container.projectLabelKey)=\(project)"]
        }
        if usesInit { arguments.append("--init") }
        if !sharedMemory.isEmpty { arguments += ["--shm-size", sharedMemory] }
        for limit in ulimits where !limit.text.isEmpty { arguments += ["--ulimit", limit.text] }
        for capability in Self.list(addedCapabilities) { arguments += ["--cap-add", capability] }
        for capability in Self.list(droppedCapabilities) { arguments += ["--cap-drop", capability] }
        for server in Self.list(dnsServers) { arguments += ["--dns", server] }
        if let hostsFile { arguments += ["--volume", "\(hostsFile):/etc/hosts"] }
        for (key, value) in behaviorLabels { arguments += ["--label", "\(key)=\(value)"] }
        arguments += RegistryScheme.arguments(forReference: image)
        arguments.append("--")
        arguments.append(image)
        if !command.isEmpty {
            arguments += CommandLineText.words(command)
        }
        return arguments
    }

    private var behaviorLabels: [(String, String)] {
        var labels: [(String, String)] = []
        if restartPolicy != .never { labels.append((BehaviorLabel.restartPolicy, restartPolicy.text)) }
        if let healthCheck, !healthCheck.command.isEmpty { labels.append((BehaviorLabel.healthCheck, healthCheck.label)) }
        let names = Self.list(aliases)
        if !names.isEmpty { labels.append((BehaviorLabel.aliases, names.joined(separator: ","))) }
        let hosts = extraHosts.map(\.text).filter { !$0.isEmpty }
        if !hosts.isEmpty { labels.append((BehaviorLabel.extraHosts, hosts.joined(separator: ","))) }
        return labels
    }
}

extension RunConfiguration {
    /// Containers keep time in UTC unless `TZ` says otherwise.
    var usesMacTimeZone: Bool {
        get { environment.contains { $0.key == "TZ" && $0.value == TimeZone.current.identifier } }
        set {
            environment.removeAll { $0.key == "TZ" }
            if newValue { environment.append(KeyValue(key: "TZ", value: TimeZone.current.identifier)) }
        }
    }
}

struct KeyValue: Identifiable, Hashable {
    let id = UUID()
    var key = ""
    var value = ""
}

struct TextItem: Identifiable, Hashable {
    let id = UUID()
    var text = ""

    /// The two halves of a mapping such as `8080:80`, split where the container’s side begins.
    var hostPort: String {
        get { text.lastIndex(of: ":").map { String(text[..<$0]) } ?? "" }
        set { text = "\(newValue):\(containerPort)" }
    }

    var containerPort: String {
        get { text.lastIndex(of: ":").map { String(text[text.index(after: $0)...]) } ?? text }
        set { text = "\(hostPort):\(newValue)" }
    }

    /// Filled in on one side only, which would otherwise be left out without a word.
    var isHalfPort: Bool { hostPort.isEmpty != containerPort.isEmpty }
    var isHalfVolume: Bool { volumeSource.isEmpty != volumeTarget.isEmpty }

    var volumeSource: String {
        get { text.firstIndex(of: ":").map { String(text[..<$0]) } ?? text }
        set { text = "\(newValue):\(volumeTarget)" }
    }

    var volumeTarget: String {
        get { text.firstIndex(of: ":").map { String(text[text.index(after: $0)...]) } ?? "" }
        set { text = "\(volumeSource):\(newValue)" }
    }
}
