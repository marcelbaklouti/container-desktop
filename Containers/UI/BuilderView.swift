import SwiftUI
import Foundation

struct BuilderView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var containers
    @State private var client = ContainerCLI()
    @State private var showsBuild = false
    @State private var confirmingClear = false
    @State private var requestedRun: String?
    @State private var running: RunRequest?
    @State private var work: LocalizedStringKey?
    @State private var unreachable = false
    @State private var errorMessage: String?

    private var images: ImageStore { appModel.images }
    private var isWorking: Bool { work != nil || appModel.builderIsRunning == nil }
    private var isRunning: Bool { appModel.builderIsRunning == true }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if isRunning {
                        Button("Stop") { Task { await run(["builder", "stop"], as: "Stopping…") } }.disabled(isWorking)
                    } else {
                        Button("Start") { Task { await run(["builder", "start"], as: "Starting…") } }.disabled(isWorking)
                    }
                } label: {
                    HStack(spacing: 12) {
                        SymbolTile("hammer.fill", color: .orange, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Builder").font(.headline)
                            StatusBadge(
                                text: unreachable ? "Unavailable" : work ?? (isWorking ? "Checking…" : isRunning ? "Running" : "Stopped"),
                                tint: unreachable || isWorking ? .orange : isRunning ? .green : .gray,
                                isBusy: !unreachable && isWorking
                            )
                        }
                    }
                }
            } footer: {
                Text("The builder turns a Dockerfile into an image. It starts by itself when you build something, so you can leave it stopped.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent {
                    Button("Build…") { showsBuild = true }.buttonStyle(.glassProminent)
                } label: {
                    Text("Build an image")
                    Text("From a folder with a Dockerfile")
                }
                LabeledContent {
                    Button("Clear…") { confirmingClear = true }.disabled(isWorking)
                } label: {
                    Text("Build cache")
                    Text("Makes repeated builds fast. Clear it to free up space or when a build uses something outdated")
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Builder")
        .task { await refresh() }
        .refreshCommand { await refresh() }
        .newItemCommand("Build Image…") { showsBuild = true }
        .sheet(isPresented: $showsBuild, onDismiss: {
            Task { await refresh() }
            if let reference = requestedRun { running = RunRequest(reference: reference, images: images.images) }
            requestedRun = nil
        }) {
            BuildImageSheet(store: images) { requestedRun = $0 }
        }
        .sheet(item: $running) { RunContainerSheet(store: containers, configuration: $0.configuration) }
        .confirmationDialog("Clear the build cache?", isPresented: $confirmingClear) {
            Button("Clear", role: .destructive) { Task { await clearCache() } }
        } message: {
            Text("The next build starts from scratch. Your images stay.")
        }
    }

    /// The cache lives inside the builder, which is created again by the next build.
    private func clearCache() async {
        await run(["builder", "delete", "--force"], as: "Clearing…")
        if errorMessage?.localizedCaseInsensitiveContains("not found") == true { errorMessage = nil }
    }

    private func refresh() async {
        do {
            appModel.builderIsRunning = try await client.builderIsRunning()
            unreachable = false
        } catch {
            appModel.builderIsRunning = false
            unreachable = true
        }
    }

    private func run(_ arguments: [String], as title: LocalizedStringKey) async {
        work = title
        errorMessage = nil
        do {
            _ = try await client.data(for: arguments)
        } catch {
            errorMessage = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        }
        await refresh()
        work = nil
    }
}
