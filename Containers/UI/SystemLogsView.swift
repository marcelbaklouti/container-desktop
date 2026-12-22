import SwiftUI

/// What the runtime’s own services write, for when something goes wrong below the containers.
struct SystemLogsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var buffer = LogBuffer()
    @State private var search = LogSearchModel()
    @State private var follow = true
    @State private var errorMessage: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        TitledSheet(Text("System Log")) {
            VStack(spacing: 0) {
                if search.isActive { LogSearchBar(search: search, focus: $searchFocused) }
                LogPane(entries: buffer.entries, search: search, follow: $follow, inset: 20)
                    .overlay { if buffer.entries.isEmpty, errorMessage == nil { EmptyLogView(description: "The container system hasn’t written anything in the last 30 minutes.") } }
                    .onChange(of: buffer.entries) { _, entries in search.update(entries: entries) }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red).padding(8)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        } accessory: {
            HStack {
                Toggle(isOn: $follow) { Label("Follow", systemImage: "arrow.down.to.line") }
                    .toggleStyle(.button)
                    .help(follow ? "Stop Following New Lines" : "Follow New Lines")
                Button {
                    search.isActive = true
                    searchFocused = true
                } label: { Label("Find", systemImage: "magnifyingglass") }
                    .help("Find")
                    .keyboardShortcut("f", modifiers: .command)
                Button { LogExporter.save(buffer.entries, suggestedName: "container-system.log") } label: {
                    Label("Save…", systemImage: "square.and.arrow.down")
                }
                .help("Save…")
            }
            .labelStyle(.iconOnly)
        }
        .frame(minWidth: 820, minHeight: 520)
        .task {
            do {
                // Following skips the history, so that comes first.
                for arguments in [["--last", "30m"], ["--follow"]] {
                    for try await line in try await ContainerCLI().lines(for: ["system", "logs"] + arguments) {
                        if let readable = SystemLogLine.readable(line) { buffer.append(readable) }
                    }
                    try Task.checkCancellation()
                }
            } catch is CancellationError {
            } catch {
                errorMessage = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            }
            buffer.flushNow()
        }
    }
}
