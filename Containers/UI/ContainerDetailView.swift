import SwiftUI
import AppKit

struct ContainerDetailView: View {
    let container: Container
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStatsStore.self) private var stats
    @Environment(ContainerStore.self) private var store
    @State private var showsMore = false
    /// Nil until the image has been read, so its own variables don’t flash up as if someone had set them.
    @State private var imageVariables: Set<String>?

    private var configuration: ContainerConfiguration { container.configuration }

    var body: some View {
        Form {
            Section { FactStrip(facts: facts).id(container.id) }

            if !configuration.publishedPorts.isEmpty || container.hostname != nil {
                Section("Connect") {
                    if let connection {
                        AddressRow(address: connection.masked, detail: "For your app or database client", copied: connection.text)
                    }
                    ForEach(configuration.publishedPorts, id: \.self) { port in
                        AddressRow(
                            address: "localhost:\(String(port.hostPort))",
                            detail: port.hostPort == port.containerPort ? nil : "Port \(String(port.containerPort)) in the container",
                            opensInBrowser: store.looksRunning(container) && WebPort.isLikely(port.containerPort)
                        )
                    }
                    if let hostname = container.hostname {
                        AddressRow(address: hostname, detail: "Local domain")
                    }
                }
            }

            Section {
                if !store.looksRunning(container), let explanation = appModel.restarts.exits[container.id]?.explanation {
                    LabeledContent("Stopped because", value: explanation)
                }
                LabeledContent("Restart automatically", value: container.restartPolicy.title)
                if let check = container.healthCheck {
                    LabeledContent {
                        Text(healthResult)
                    } label: {
                        Text("Health check")
                        Text(check.command.joined(separator: " ")).font(.caption.monospaced()).lineLimit(3)
                    }
                }
                DateRow("Created", configuration.creationDate)
            }

            if !visibleMounts.isEmpty {
                Section("Storage") {
                    ForEach(visibleMounts, id: \.self) { mount in
                        MountRow(mount: mount)
                    }
                }
            }

            // Both wait for the image, so that nothing slides down when the environment is known.
            if let imageVariables {
                let own = environment.filter { !imageVariables.contains($0) }
                if !own.isEmpty {
                    Section("Environment") {
                        ForEach(own, id: \.self) { EnvironmentRow(variable: $0) }
                    }
                }

                Section("More", isExpanded: $showsMore) {
                    LabeledContent("Command") {
                        Text(([configuration.initProcess.executable] + configuration.initProcess.arguments).joined(separator: " "))
                            .font(.callout.monospaced())
                            .lineLimit(6)
                    }
                    LabeledContent("Working folder", value: configuration.initProcess.workingDirectory)
                    LabeledContent("Platform", value: "\(configuration.platform.os)/\(configuration.platform.architecture)")
                    ForEach(container.status?.networks ?? [], id: \.network) { network in
                        LabeledContent("Network", value: network.network)
                        if let ipv4 = network.ipv4Address { LabeledContent("IPv4", value: ipv4) }
                        if let ipv6 = network.ipv6Address { LabeledContent("IPv6", value: ipv6) }
                        if let mac = network.macAddress { LabeledContent("MAC", value: mac) }
                    }
                    ForEach(environment.filter(imageVariables.contains), id: \.self) { EnvironmentRow(variable: $0) }
                    ForEach(labels, id: \.key) { key, value in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(key).font(.caption).foregroundStyle(.secondary)
                            Text(value).font(.callout)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
        .task(id: container.id) { imageVariables = Set(await store.imageDefaults(for: container)?.env ?? []) }
    }

    private var connection: ConnectionAddress? {
        let ports = Dictionary(configuration.publishedPorts.map { ($0.containerPort, $0.hostPort) }, uniquingKeysWith: { first, _ in first })
        return ConnectionAddress(image: configuration.image.reference, environment: configuration.initProcess.environment, ports: ports)
    }

    private var healthResult: LocalizedStringKey {
        guard container.isRunning else { return "–" }
        return switch appModel.health.states[container.id] {
        case .healthy: "Passed"
        case .unhealthy: "Failed"
        case .starting, nil: "Checking…"
        }
    }

    private var facts: [Fact] {
        let resources = configuration.resources
        let bytes = ByteCountFormatStyle(style: .memory)
        let cpu = stats.cpu(for: container.id).map { CPUText.whole($0) }
        let memory = stats.memory(for: container.id).map { bytes.format(Int64($0)) }
        guard store.looksRunning(container) else {
            return [
                Fact("CPU", resources.cpus.formatted(), resources.cpus == 1 ? String(localized: "core") : String(localized: "cores")),
                Fact("Memory", bytes.format(Int64(resources.memoryInBytes)), String(localized: "at most")),
                Fact("Exit Code", appModel.restarts.exits[container.id]?.code.formatted(.number.grouping(.never)) ?? "–", String(localized: "last run")),
            ]
        }
        let uptime = container.status?.startedDate.flatMap(DateText.uptimeParts)
        return [
            Fact("CPU", cpu ?? "–", resources.cpus == 1 ? String(localized: "of 1 core") : String(localized: "of \(resources.cpus) cores")),
            Fact("Memory", memory ?? "–", String(localized: "of \(bytes.format(Int64(resources.memoryInBytes)))")),
            Fact("Running For", uptime?.value ?? "–", uptime?.unit ?? ""),
        ]
    }

    /// The hosts file is mounted by the app itself to make container names work.
    private var visibleMounts: [ContainerMount] {
        configuration.mounts.filter { $0.destination != "/etc/hosts" }
    }

    private var environment: [String] { configuration.initProcess.environment.sorted() }

    private var labels: [(key: String, value: String)] {
        configuration.labels.filter { !BehaviorLabel.all.contains($0.key) }.sorted { $0.key < $1.key }
    }
}

private struct CopyButton: View {
    /// What is copied, for people who can’t see which row the button is in.
    let name: String
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            AccessibilityNotification.Announcement("Copied").post()
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 16)
        }
        .buttonStyle(.borderless)
        .help(copied ? "Copied" : "Copy")
        .accessibilityLabel("Copy \(name)")
        .task(id: copied) {
            guard copied, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            copied = false
        }
    }
}

private struct AddressRow: View {
    let address: String
    var detail: LocalizedStringKey?
    /// What the Copy button puts on the clipboard, if it isn’t the address as shown.
    var copied: String?
    var opensInBrowser = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                if opensInBrowser {
                    Button("Open") {
                        if let url = URL(string: "http://\(address)") { openURL(url) }
                    }
                    .buttonStyle(.link)
                    .accessibilityLabel("Open \(address) in Your Browser")
                }
                CopyButton(name: address, text: copied ?? address)
            }
        } label: {
            Text(address).lineLimit(2).truncationMode(.middle).help(address)
            if let detail { Text(detail) }
        }
    }
}

private struct MountRow: View {
    let mount: ContainerMount
    @Environment(AppModel.self) private var appModel

    private var source: String {
        if let name = mount.type.volume?.name { return name }
        if mount.type.tmpfs != nil { return String(localized: "In memory") }
        return (mount.source as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        LabeledContent {
            if let volume = mount.type.volume {
                Button("Show") {
                    appModel.navigator.area = .volumes
                    appModel.navigator.volumeSelection = [volume.name]
                }
                    .buttonStyle(.link)
                    .accessibilityLabel("Show the volume \(volume.name)")
            } else if mount.type.virtiofs != nil {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: mount.source)]) }
                    .buttonStyle(.link)
            }
        } label: {
            Text(source).lineLimit(1).truncationMode(.middle).help(source)
            Text(mount.destination)
        }
    }
}

private struct EnvironmentRow: View {
    let variable: String
    @State private var isRevealed = false

    private var parts: (name: String, value: String) {
        guard let equals = variable.firstIndex(of: "=") else { return (variable, "") }
        return (String(variable[..<equals]), String(variable[variable.index(after: equals)...]))
    }

    var body: some View {
        let (name, value) = parts
        let isSecret = SecretName.matches(name) && !value.isEmpty
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                if isSecret, !isRevealed {
                    Text(verbatim: "••••••••").accessibilityLabel("Hidden")
                } else {
                    Text(value).font(.callout.monospaced()).lineLimit(4)
                }
            }
            Spacer(minLength: 0)
            if isSecret {
                Button { isRevealed.toggle() } label: { Image(systemName: isRevealed ? "eye.slash" : "eye") }
                    .buttonStyle(.borderless)
                    .help(isRevealed ? "Hide" : "Show")
                    .accessibilityLabel(isRevealed ? "Hide \(name)" : "Show \(name)")
            }
            CopyButton(name: name, text: value)
        }
    }
}

nonisolated enum SecretName {
    static func matches(_ name: String) -> Bool {
        let words = name.uppercased().split(separator: "_")
        return words.contains { ["PASSWORD", "PASS", "PASSWD", "PWD", "SECRET", "TOKEN", "KEY", "CREDENTIALS"].contains($0) } && name.uppercased() != "PWD"
    }
}
