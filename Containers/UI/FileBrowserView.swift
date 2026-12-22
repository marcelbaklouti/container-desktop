import SwiftUI
import QuickLook

/// Browses and changes the files of a container or volume.
struct FileBrowserView: View {
    @State private var tree: FileTree
    @State private var search = ""
    @State private var editing: EditedFile?
    @State private var preview: URL?
    @State private var previews: URL?
    @State private var pendingDeletion: [FileNode] = []
    @State private var isNamingFolder = false
    @State private var newFolderName = ""

    private static let maximumPreviewSize = 200_000_000

    init(files: ContainerFiles, createdAt: Date? = nil) {
        _tree = State(initialValue: FileTree(files: files, createdAt: createdAt))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            FileOutline(tree: tree, revision: tree.revision, actions: FileOutline.Actions(
                open: open, preview: showPreview, save: save, delete: { pendingDeletion = $0 }, add: chooseUpload, addFolder: nameFolder
            ))
            .overlay { emptyState }
            .errorBar(tree.errorMessage)
            Divider()
            footer
        }
        .task { await tree.reload() }
        .task(id: search) { await tree.search(search.trimmingCharacters(in: .whitespaces)) }
        .onDisappear { if let previews { try? FileManager.default.removeItem(at: previews) } }
        .quickLookPreview($preview)
        .sheet(item: $editing) { file in FileEditorSheet(files: tree.files, file: file) { Task { await tree.reload() } } }
        .alert("New Folder", isPresented: $isNamingFolder) {
            TextField("Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { tree.createFolder(newFolderName) }
                .disabled(newFolderName.isEmpty || newFolderName.contains("/"))
        } message: {
            Text("The folder is created in \(tree.targetFolder).")
        }
        .confirmationDialog(
            pendingDeletion.count == 1 ? "Delete “\(pendingDeletion.first?.name ?? "")”?" : "Delete \(pendingDeletion.count) items?",
            isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
        ) {
            Button("Delete", role: .destructive) { tree.delete(pendingDeletion) }
        } message: {
            Text("This happens right away. You can’t undo it.")
        }
        .confirmationDialog(
            replaced.count == 1 ? "Replace “\(replaced.first ?? "")”?" : "Replace \(replaced.count) items?",
            isPresented: Binding(get: { tree.pendingUpload != nil }, set: { if !$0 { tree.pendingUpload = nil } }),
            presenting: tree.pendingUpload
        ) { upload in
            Button("Replace", role: .destructive) { tree.replace(with: upload) }
        } message: { upload in
            Text("\(upload.folder) already has items with the same name. Replaced files can’t be brought back.")
        }
    }

    private var replaced: [String] { tree.pendingUpload?.replaced ?? [] }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Find by name", text: $search).textFieldStyle(.plain)
            ProgressView().controlSize(.small).opacity(tree.isLoading || tree.activity != nil ? 1 : 0)
            if tree.createdAt != nil {
                Toggle(isOn: Binding(get: { tree.showsOnlyChanges }, set: { isOn in Task { await tree.showOnlyChanges(isOn) } })) {
                    HStack(spacing: 5) {
                        Circle().fill(.orange).frame(width: 6, height: 6)
                        Text("Changed")
                    }
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Show Only What Changed Since the Container Was Created")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
    }

    @ViewBuilder
    private var emptyState: some View {
        if tree.hasLoaded, tree.children(of: nil).isEmpty, tree.errorMessage == nil {
            if tree.showsOnlyChanges {
                ContentUnavailableView("No Changes", systemImage: "circle.dashed", description: Text("Nothing was written since the container was created. What’s in volumes isn’t counted."))
            } else if tree.matches != nil {
                ContentUnavailableView.search(text: search)
            } else {
                ContentUnavailableView("Empty Folder", systemImage: "folder", description: Text("Drop files here to copy them in."))
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("Add Files…", systemImage: "plus", action: chooseUpload)
                .help("Copy Files From This Mac…")
            Button("New Folder…", systemImage: "folder.badge.plus", action: nameFolder)
                .help("New Folder…")
            Button("Save to Mac…", systemImage: "square.and.arrow.down") { save(tree.selection) }
                .help("Save the Selection to This Mac…")
                .disabled(tree.selection.isEmpty)
            Group {
                if let activity = tree.activity { Text(activity) } else { Text(verbatim: selectionText).textSelection(.enabled) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: .infinity)
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await tree.reload() } }
                .help("Refresh")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .disabled(tree.activity != nil)
        .padding(.horizontal, 16)
        .frame(height: 38)
    }

    private var selectionText: String {
        tree.selection.count > 1 ? String(localized: "\(tree.selection.count) selected") : tree.selection.first?.path ?? ""
    }

    private func nameFolder() {
        newFolderName = ""
        isNamingFolder = true
    }

    private func open(_ node: FileNode) {
        tree.perform("Opening…") {
            if node.entry.kind == .link, let folder = try await tree.files.realDirectory(node.path) {
                search = ""
                return await tree.reveal([folder])
            }
            guard node.entry.kind != .special else { return }
            guard node.entry.size <= ContainerFiles.maximumEditableSize else { return try await loadPreview(of: node) }
            let data = try await tree.files.read(node.path)
            guard let text = String(data: data, encoding: .utf8), !text.contains("\0") else { return try await loadPreview(of: node) }
            editing = EditedFile(path: node.path, text: text)
        }
    }

    private func showPreview(_ node: FileNode) {
        guard node.entry.kind != .special else { return }
        tree.perform("Opening…") { try await loadPreview(of: node) }
    }

    /// Quick Look needs a copy on this Mac, which is deleted along with the browser.
    private func loadPreview(of node: FileNode) async throws {
        guard node.entry.size <= Self.maximumPreviewSize else {
            tree.errorMessage = String(localized: "“\(node.name)” is too large to show here. Save it to your Mac instead.")
            return
        }
        let folder = previews ?? FileManager.default.temporaryDirectory.appending(path: "container-desktop-preview-\(UUID().uuidString)", directoryHint: .isDirectory)
        previews = folder
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = place.appending(path: node.name)
        try await tree.files.read(node.path).write(to: file)
        preview = file
    }

    private func chooseUpload() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "The files are copied to \(tree.targetFolder)")
        panel.prompt = String(localized: "Add")
        if panel.runModal() == .OK { tree.upload(panel.urls, to: tree.targetFolder) }
    }

    private func save(_ nodes: [FileNode]) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Save Here")
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        tree.perform("Saving…") {
            NSWorkspace.shared.activateFileViewerSelecting(try await tree.save(nodes, to: destination))
        }
    }
}

struct EditedFile: Identifiable {
    let path: String
    let text: String
    var id: String { path }
}

private struct FileEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let files: ContainerFiles
    let file: EditedFile
    let onSave: () -> Void

    @State private var text: String
    @State private var isSaving = false
    @State private var asksToSave = false
    @State private var error: String?

    init(files: ContainerFiles, file: EditedFile, onSave: @escaping () -> Void) {
        self.files = files
        self.file = file
        self.onSave = onSave
        _text = State(initialValue: file.text)
    }

    var body: some View {
        TitledSheet(Text((file.path as NSString).lastPathComponent), subtitle: file.path) {
            VStack(spacing: 0) {
                PlainTextEditor(text: $text, label: String(localized: "File contents"))
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).padding(8)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { if text == file.text { dismiss() } else { asksToSave = true } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Save", while: "Saving…", isWorking: isSaving) { save() }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(text == file.text || isSaving)
                }
            }
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 480)
        .interactiveDismissDisabled(text != file.text)
        .confirmationDialog("Save the changes to “\((file.path as NSString).lastPathComponent)”?", isPresented: $asksToSave) {
            Button("Save") { save() }
            Button("Don’t Save", role: .destructive) { dismiss() }
        } message: {
            Text("Your changes are lost if you don’t save them.")
        }
    }

    private func save() {
        isSaving = true
        error = nil
        Task {
            do {
                try await files.write(Data(text.utf8), to: file.path)
                onSave()
                dismiss()
            } catch {
                self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
                isSaving = false
            }
        }
    }
}

/// Opens a volume for as long as the view is shown.
struct VolumeFilesView: View {
    let volume: String
    @Environment(ContainerStore.self) private var containerStore
    @State private var files: ContainerFiles?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let files {
                FileBrowserView(files: files).id(files.containerID)
            } else if let errorMessage {
                ContentUnavailableView("Couldn’t Open the Volume", systemImage: "externaldrive.badge.exclamationmark", description: Text(errorMessage))
            } else {
                ProgressView("Opening…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: volume) {
            errorMessage = nil
            // It opens again when the container it went through stops, or when a container needed the volume.
            while !Task.isCancelled, errorMessage == nil {
                files = nil
                do {
                    try await VolumeFiles(client: ContainerCLI(), volume: volume).open { opened in
                        files = opened
                        while !Task.isCancelled, await isReachable(opened) { try? await Task.sleep(for: .milliseconds(500)) }
                    }
                } catch is CancellationError {
                } catch {
                    errorMessage = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
                }
            }
        }
    }

    private func isReachable(_ opened: ContainerFiles) async -> Bool {
        if containerStore.containers.contains(where: { $0.id == opened.containerID && $0.isRunning }) { return true }
        return await OpenVolumes.shared.isOpen(opened.containerID)
    }
}
