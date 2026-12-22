import SwiftUI
import AppKit

struct BuildImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: ImageStore
    /// Called when someone wants to run the image that was just built.
    let onRun: (String) -> Void

    @State private var run = CommandRun()
    @State private var folder: URL?
    @State private var dockerfiles: [String] = []
    @State private var dockerfile = ""
    @State private var tag = ""
    @State private var platform: BuildPlatform = .native
    @State private var target = ""
    @State private var noCache = false
    @State private var pullsNewerImages = false
    @State private var forwardsSSH = false
    @State private var buildArgs: [KeyValue] = []
    @State private var secrets: [KeyValue] = []
    @State private var showsOptions = false
    @State private var isTargeted = false

    var body: some View {
        TitledSheet(Text("Build Image")) {
            Group {
                if let folder {
                    form(folder)
                } else {
                    dropZone
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                choose(url)
                return true
            } isTargeted: { isTargeted = $0 }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if run.isRunning {
                        Button("Stop") { run.cancel() }
                    } else {
                        Button(run.hasSucceeded ? "Done" : "Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if run.hasSucceeded {
                        Button("Run…") {
                            onRun(imageName)
                            dismiss()
                        }
                        .buttonStyle(.glassProminent)
                    } else {
                        Button("Build") { Task { await build() } }
                            .buttonStyle(.glassProminent)
                            .disabled(folder == nil || dockerfile.isEmpty || imageName.isEmpty || run.isRunning)
                    }
                }
            }
        }
        .frame(width: 600, height: 480)
        .interactiveDismissDisabled(run.isRunning)
    }

    private var imageName: String { tag.trimmingCharacters(in: .whitespaces) }

    private var dropZone: some View {
        ContentUnavailableView {
            Label("Choose Your Project", systemImage: "folder.badge.plus")
        } description: {
            Text("Drop the folder with your Dockerfile here.")
        } actions: {
            Button("Choose Folder…") { chooseFolder() }
                .buttonStyle(.glassProminent)
        }
        .background {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        }
        .padding(20)
    }

    private func form(_ folder: URL) -> some View {
        Form {
            Section {
                LabeledContent {
                    Button("Change…") { chooseFolder() }
                } label: {
                    HStack(spacing: 12) {
                        SymbolTile("folder.fill", color: .blue, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(folder.lastPathComponent).font(.headline)
                            Text((folder.path as NSString).abbreviatingWithTildeInPath)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                if dockerfiles.isEmpty {
                    Label {
                        Text("This folder has no Dockerfile. Choose the folder that holds one.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                } else if dockerfiles.count > 1 {
                    Picker("Dockerfile", selection: $dockerfile) {
                        ForEach(dockerfiles, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            Section {
                TextField("Image name", text: $tag, prompt: Text("my-app"))
                Picker("Runs on", selection: $platform) {
                    ForEach(BuildPlatform.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Options", isExpanded: $showsOptions) {
                TextField("Stop at stage", text: $target, prompt: Text("Last stage"))
                Toggle("Build without the cache", isOn: $noCache)
                Toggle("Check for newer base images", isOn: $pullsNewerImages)
                Toggle(isOn: $forwardsSSH) {
                    Text("Share SSH keys")
                    Text("For steps that use RUN --mount=type=ssh")
                }
                ForEach($buildArgs) { $arg in
                    HStack {
                        TextField("Argument", text: $arg.key, prompt: Text("Name"))
                        TextField("Value", text: $arg.value, prompt: Text("Value")).labelsHidden()
                        RemoveButton("Remove Build Argument") { buildArgs.removeAll { $0.id == arg.id } }
                    }
                }
                ForEach($secrets) { $secret in
                    HStack {
                        TextField("Secret", text: $secret.key, prompt: Text("Name"))
                        TextField("File", text: $secret.value, prompt: Text("File")).labelsHidden()
                        Button("Choose…") { if let path = chooseFile() { secret.value = path } }
                        RemoveButton("Remove Secret") { secrets.removeAll { $0.id == secret.id } }
                    }
                }
                HStack {
                    Button { buildArgs.append(KeyValue()) } label: { Label("Add Argument", systemImage: "plus") }
                    Button { secrets.append(KeyValue()) } label: { Label("Add Secret", systemImage: "plus") }
                        .help("Available to RUN --mount=type=secret and never stored in the image")
                }
            }
        }
        .formStyle(.grouped)
        .disabled(run.isRunning)
        .progressBar(run, startingTitle: "Starting the Builder…", finishedTitle: "Built \(imageName)")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = String(localized: "Choose the folder with your Dockerfile")
        if panel.runModal() == .OK, let url = panel.url { choose(url) }
    }

    private func choose(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        let directory = isDirectory.boolValue ? url : url.deletingLastPathComponent()
        dockerfiles = BuildFolder.dockerfiles(in: directory)
        dockerfile = isDirectory.boolValue ? dockerfiles.first ?? "" : url.lastPathComponent
        if !isDirectory.boolValue, !dockerfiles.contains(dockerfile) { dockerfiles.append(dockerfile) }
        if tag.isEmpty || tag == folder.map(BuildFolder.imageName) { tag = BuildFolder.imageName(directory) }
        folder = directory
    }

    private func chooseFile() -> String? {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func build() async {
        guard let folder else { return }
        var arguments = ["build", "--progress", "plain", "-t", imageName, "-f", folder.appending(path: dockerfile).path]
        if !target.isEmpty { arguments += ["--target", target] }
        for value in platform.values { arguments += ["--platform", value] }
        if noCache { arguments.append("--no-cache") }
        if pullsNewerImages { arguments.append("--pull") }
        if forwardsSSH { arguments += ["--ssh", "default"] }
        for arg in buildArgs where !arg.key.isEmpty {
            arguments += ["--build-arg", "\(arg.key)=\(arg.value)"]
        }
        for secret in secrets where !secret.key.isEmpty && !secret.value.isEmpty {
            arguments += ["--secret", "id=\(secret.key),src=\(secret.value)"]
        }
        arguments.append(folder.path)
        await run.run(arguments)
        await store.refresh()
    }
}

nonisolated enum BuildFolder {
    static func dockerfiles(in folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { name in
            let lower = name.lowercased()
            return ["dockerfile", "containerfile"].contains { lower == $0 || lower.hasPrefix("\($0).") || lower.hasSuffix(".\($0)") }
                && !lower.hasSuffix(".dockerignore")
        }
        .sorted { ($0.count, $0) < ($1.count, $1) }
    }

    /// A valid image name from the folder’s: lowercase, with anything else turned into dashes.
    static func imageName(_ folder: URL) -> String {
        folder.lastPathComponent.lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
            .joined(separator: "-")
    }
}

/// Takes one entry out of a list in a form.
struct RemoveButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "minus.circle.fill")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .opacity(isEnabled ? 1 : 0.4)
        .help(title)
        .accessibilityLabel(title)
    }
}

enum BuildPlatform: String, CaseIterable, Identifiable {
    case native
    case intel
    case both

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .native: "Apple Silicon"
        case .intel: "Intel"
        case .both: "Both"
        }
    }

    var values: [String] {
        switch self {
        case .native: ["linux/arm64"]
        case .intel: ["linux/amd64"]
        case .both: ["linux/arm64", "linux/amd64"]
        }
    }
}

struct PushImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let reference: String

    @State private var run = CommandRun()

    private var name: String { ImageName.short(reference) }

    private var destination: String {
        let first = name.split(separator: "/").first.map(String.init) ?? ""
        return name.contains("/") && (first.contains(".") || first.contains(":")) ? first : "Docker Hub"
    }

    var body: some View {
        TitledSheet(Text("Push Image")) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    ImageTile(reference: name, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.title3.weight(.semibold)).textSelection(.enabled)
                        Text("Uploads to \(destination)").foregroundStyle(.secondary)
                    }
                }
                if !name.contains("/") {
                    Label("Docker Hub needs your account in the name, like you/\(name). Close this, choose Tag… for the image, and push the new name.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if run.hasStarted {
                    CommandProgressView(run: run, startingTitle: "Connecting…", finishedTitle: "Pushed to \(destination)")
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if run.isRunning {
                        Button("Stop") { run.cancel() }
                    } else if !run.hasSucceeded {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if run.hasSucceeded {
                        Button("Done") { dismiss() }
                    } else {
                        Button("Push") { Task { await push() } }
                            .buttonStyle(.glassProminent)
                            .disabled(run.isRunning || !name.contains("/"))
                    }
                }
            }
        }
        .frame(width: 520, height: 360)
        .interactiveDismissDisabled(run.isRunning)
    }

    private func push() async {
        await run.run(["image", "push", "--progress", "plain"] + RegistryScheme.arguments(forReference: reference) + [reference])
    }
}
