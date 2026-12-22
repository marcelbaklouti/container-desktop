import SwiftUI

/// Frees disk space in one go, like `docker system prune`.
struct CleanUpSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(SystemController.self) private var system

    @State private var containers = false
    @State private var images = false
    @State private var buildCache = false
    @State private var volumes = false
    @State private var isWorking = false
    @State private var error: String?
    @State private var freed: Int?
    @State private var confirmsVolumes = false

    var body: some View {
        TitledSheet(Text("Free Up Space")) {
            Form {
                Section {
                    Toggle(isOn: $containers) {
                        title("Stopped containers", system.diskUsage?.containers)
                        Text("Deletes everything written inside them, including stopped services of your stacks")
                    }
                    Toggle(isOn: $images) {
                        title("Unused images", system.diskUsage?.images)
                        Text("Images no container uses. Ones you built or saved on this Mac can’t be downloaded again")
                    }
                    Toggle(isOn: $buildCache) {
                        Text("Build cache")
                        Text("The next build starts from scratch")
                    }
                    Toggle(isOn: $volumes) {
                        title("Unused volumes", system.diskUsage?.volumes)
                        Text("Deletes their data for good")
                    }
                } footer: {
                    if let freed {
                        Label(freed == 0 ? "There was nothing to delete" : "Freed \(size(freed))", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                    } else {
                        Text(selectedBytes > 0 ? "Frees \(size(selectedBytes))" : buildCache ? "Frees the build cache" : "Choose what to delete")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking || freed != nil)
            .task { await system.refresh() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if freed == nil { Button("Cancel") { dismiss() }.disabled(isWorking) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if freed == nil {
                        WorkingButton("Free Up Space", while: "Deleting…", isWorking: isWorking, role: .destructive) {
                            if volumes { confirmsVolumes = true } else { Task { await cleanUp() } }
                        }
                        .disabled(isWorking || !(containers || images || buildCache || volumes))
                    } else {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .confirmationDialog("Delete the data in unused volumes?", isPresented: $confirmsVolumes) {
                Button("Delete", role: .destructive) { Task { await cleanUp() } }
            } message: {
                Text(containers ? "This includes the volumes of the stopped containers you’re deleting. You can’t undo this." : "You can’t undo this.")
            }
        }
        .frame(width: 460, height: 420)
        .interactiveDismissDisabled(isWorking)
    }

    private func title(_ text: LocalizedStringKey, _ entry: DiskUsageEntry?) -> some View {
        HStack {
            Text(text)
            Spacer()
            if let entry {
                Text(entry.reclaimable == 0 ? String(localized: "Nothing") : size(entry.reclaimable)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private var selectedBytes: Int {
        guard let usage = system.diskUsage else { return 0 }
        return (containers ? usage.containers.reclaimable : 0) + (images ? usage.images.reclaimable : 0) + (volumes ? usage.volumes.reclaimable : 0)
    }

    private func size(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file, spellsOutZero: false)) }

    private func cleanUp() async {
        isWorking = true
        error = nil
        freed = nil
        defer { isWorking = false }
        let before = system.diskUsage?.totalBytes ?? 0
        let selectedBefore = selectedBytes
        // Containers go first: they are what keeps images and volumes in use.
        var commands: [[String]] = []
        if containers { commands.append(["prune"]) }
        if buildCache { commands.append(["builder", "delete", "--force"]) }
        if images { commands.append(["image", "prune", "--all"]) }
        if volumes { commands.append(["volume", "prune"]) }
        let client = ContainerCLI()
        for command in commands {
            do {
                _ = try await client.data(for: command)
            } catch let RuntimeError.commandFailed(_, _, message) where command.first == "builder" && message.localizedCaseInsensitiveContains("not found") {
                continue
            } catch {
                self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            }
        }
        await system.refresh()
        await appModel.containers.refresh()
        // Running containers keep writing meanwhile, so the total alone would show too little.
        if error == nil { freed = max(0, selectedBefore - selectedBytes, before - (system.diskUsage?.totalBytes ?? before)) }
    }
}
