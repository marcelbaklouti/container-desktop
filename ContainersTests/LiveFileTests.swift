import AppKit
import SwiftUI
import Testing
@testable import Containers

/// See `LiveStackTests` for how to run these.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CONTAINER_LIVE_TESTS"] == "1"), .serialized)
struct LiveFileTests {
    private let client = ContainerCLI()

    @Test(.timeLimit(.minutes(3))) func browsesBacksUpAndDuplicatesVolumes() async throws {
        let store = VolumeStore()
        let original = "container-desktop-live-a", copy = "container-desktop-live-b"
        for name in [original, copy] { _ = try? await client.data(for: ["volume", "delete", name]) }
        _ = try await client.data(for: ["volume", "create", original])
        let workspace = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: workspace.appending(path: "in dir"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }
        try Data("hello".utf8).write(to: workspace.appending(path: "in dir/it's a file.txt"))

        var failure: (any Error)?
        try await VolumeFiles(client: client, volume: original).open { files in
            do {
                try await files.upload([workspace.appending(path: "in dir")], to: files.root)
                let folder = files.root + "/in dir"
                #expect(try await files.list(folder).map(\.name) == ["it's a file.txt"])
                try await files.write(Data("changed".utf8), to: folder + "/it's a file.txt")
                try await files.createDirectory(files.root + "/empty")
                try await files.remove(["empty"], in: files.root)
                let saved = try await files.download(["in dir"], in: files.root, to: workspace)
                #expect(saved.first?.lastPathComponent == "in dir 2")
                #expect(try String(contentsOf: workspace.appending(path: "in dir 2/it's a file.txt"), encoding: .utf8) == "changed")
            } catch { failure = error }
        }
        if let failure { throw failure }

        let volume = try #require(try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]).first { $0.id == original })
        let backup = workspace.appending(path: "backup.tar.gz")
        try await store.backUp(volume, to: backup)
        #expect(store.issue == nil)
        try await store.create(name: copy, from: .backup(backup))
        try await VolumeFiles(client: client, volume: copy).open { files in
            do {
                #expect(try await files.list(files.root).map(\.name) == ["in dir"])
                #expect(try await files.read(files.root + "/in dir/it's a file.txt") == Data("changed".utf8))
            } catch { failure = error }
        }
        if let failure { throw failure }
        for name in [original, copy] { _ = try await client.data(for: ["volume", "delete", name]) }
    }

    /// A volume can only be attached to one running container, so looking at its files must not get in the way of using it.
    @Test(.timeLimit(.minutes(2))) func makesWayForCommandsThatNeedTheVolume() async throws {
        let volume = "container-desktop-live-open", container = "container-desktop-live-user"
        _ = try? await client.data(for: ["delete", "--force", container])
        _ = try? await client.data(for: ["volume", "delete", volume])
        _ = try await client.data(for: ["volume", "create", volume])
        _ = try await client.data(for: ["create", "--name", container, "--volume", "\(volume):/data", "alpine:3.21", "sleep", "300"])

        var opened: [String] = []
        let open = { @MainActor in
            try await VolumeFiles(client: client, volume: volume).open { files in
                opened.append(files.containerID)
                while await OpenVolumes.shared.isOpen(files.containerID) { try? await Task.sleep(for: .milliseconds(50)) }
            }
        }
        func untilOpened(_ count: Int) async throws {
            while opened.count < count { try await Task.sleep(for: .milliseconds(50)) }
        }

        let first = Task { try await open() }
        try await untilOpened(1)
        _ = try await client.data(for: ["start", container])
        try await first.value
        try await open()
        #expect(opened.last == container)

        _ = try await client.data(for: ["delete", "--force", container])
        let second = Task { try await open() }
        try await untilOpened(3)
        _ = try await client.data(for: ["volume", "delete", volume])
        try await second.value
        await #expect(throws: RuntimeError.self) { try await open() }
        #expect(try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]).contains { $0.id == volume } == false)
    }

    @Test(.timeLimit(.minutes(2)), arguments: ["alpine:3.21", "nginx:latest"]) func opensFindsAndRenamesFiles(image: String) async throws {
        let name = "container-desktop-live-files"
        _ = try? await client.data(for: ["delete", "--force", name])
        _ = try await client.data(for: ["run", "--detach", "--name", name, "--entrypoint", "sleep", image, "600"])
        let tree = FileTree(files: ContainerFiles(client: client, containerID: name, root: "/"), createdAt: .now)
        await tree.reload()
        #expect(tree.errorMessage == nil)
        try await tree.files.createDirectory("/opt/new [dir]")
        try await tree.files.write(Data("\"quoted\"".utf8), to: "/opt/new [dir]/a*b.txt")
        try await tree.files.rename("/opt/new [dir]/a*b.txt", to: "/opt/new [dir]/c*d.txt")
        await #expect(throws: (any Error).self) { try await tree.files.rename("/opt/new [dir]", to: "/etc") }
        #expect(try await tree.files.search("[DIR]").map(\.name) == ["/opt/new [dir]"])
        #expect(try await tree.files.search("c*d").map(\.name) == ["/opt/new [dir]/c*d.txt"])
        #expect(try await tree.files.realDirectory("/opt/../opt") == "/opt")
        #expect(try await tree.files.realDirectory("/etc/passwd") == nil)
        await tree.reload()
        #expect(tree.changes.contains("/opt/new [dir]/c*d.txt"))
        #expect(tree.changes.contains("/opt"))
        #expect(!tree.changes.contains("/etc/hosts"))
        await tree.reveal(["/opt/new [dir]/c*d.txt"])
        #expect(tree.revealed.first?.map(\.path) == ["/opt", "/opt/new [dir]", "/opt/new [dir]/c*d.txt"])
        await tree.showOnlyChanges(true)
        #expect(tree.opened.map(\.path).filter { $0.hasPrefix("/opt") } == ["/opt", "/opt/new [dir]"])
        #expect(!tree.children(of: nil).contains { $0.name == "etc" })
        _ = try await client.data(for: ["delete", "--force", name])
    }

    @Test(.timeLimit(.minutes(2))) func restartsAFailingContainerUntilItIsStopped() async throws {
        let name = "container-desktop-live-crash"
        _ = try? await client.data(for: ["delete", "--force", name])
        var configuration = RunConfiguration()
        configuration.name = name
        configuration.image = "alpine:3.21"
        configuration.command = "false"
        configuration.restartPolicy = .always
        let store = ContainerStore()
        try await store.run(configuration)
        let container = try #require(store.containers.first { $0.id == name })
        let supervisor = RestartSupervisor(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        var reported: (ContainerExit?, Bool)?
        try await Task.sleep(for: .seconds(1))
        supervisor.containerExited(container) { reported = ($0, $1) }
        try await Task.sleep(for: .seconds(4))
        #expect(reported?.0?.code == 1)
        #expect(reported?.1 == true)
        #expect(supervisor.isRestarting(name))
        supervisor.cancel(name)
        #expect(!supervisor.isRestarting(name))
        try await store.commit(container, to: "container-desktop-live:test")
        _ = try await client.data(for: ["image", "delete", "container-desktop-live:test"])
        _ = try await client.data(for: ["delete", "--force", name])
    }

    @Test(.timeLimit(.minutes(2))) func answersTheKeysOfTheFinder() async throws {
        let name = "container-desktop-live-keys"
        _ = try? await client.data(for: ["delete", "--force", name])
        _ = try await client.data(for: ["run", "--detach", "--name", name, "--entrypoint", "sleep", "alpine:3.21", "600"])
        let tree = FileTree(files: ContainerFiles(client: client, containerID: name, root: "/opt"), createdAt: .now)
        try await tree.files.write(Data("a".utf8), to: "/opt/notes.txt")
        await tree.reload()
        var opened: [String] = [], previewed: [String] = [], deleted: [String] = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HostedOutline(tree: tree, actions: .init(
            open: { opened.append($0.name) }, preview: { previewed.append($0.name) }, save: { _ in },
            delete: { deleted += $0.map(\.name) }, add: {}, addFolder: {}
        )))
        window.contentView?.layoutSubtreeIfNeeded()
        let outline = try #require(window.contentView.flatMap(Self.outline))
        try await Self.wait { outline.numberOfRows == 1 }
        outline.selectRowIndexes([0], byExtendingSelection: false)
        window.makeFirstResponder(outline)

        outline.keyDown(with: try Self.key(49, " "))
        outline.keyDown(with: try Self.key(51, "\u{7F}", .command))
        outline.keyDown(with: try Self.key(125, "\u{F701}", .command))
        #expect(previewed == ["notes.txt"])
        #expect(deleted == ["notes.txt"])
        #expect(opened == ["notes.txt"])

        outline.keyDown(with: try Self.key(36, "\r"))
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(editor.string == "notes.txt")
        #expect((editor.string as NSString).substring(with: editor.selectedRange()) == "notes")
        editor.insertText("letters", replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
        try await Self.wait { tree.roots.map(\.name) == ["letters.txt"] }
        #expect(tree.errorMessage == nil)
        try await Self.wait { tree.selection.map(\.name) == ["letters.txt"] }
        window.close()
        _ = try await client.data(for: ["delete", "--force", name])
    }

    @Test(.timeLimit(.minutes(2))) func returnsFromASearchToWhereItWas() async throws {
        let name = "container-desktop-live-search"
        _ = try? await client.data(for: ["delete", "--force", name])
        _ = try await client.data(for: ["run", "--detach", "--name", name, "--entrypoint", "sleep", "alpine:3.21", "600"])
        let tree = FileTree(files: ContainerFiles(client: client, containerID: name, root: "/opt"), createdAt: nil)
        for folder in ["/opt/docs", "/opt/deep"] { try await tree.files.createDirectory(folder) }
        try await tree.files.write(Data("a".utf8), to: "/opt/docs/a.txt")
        try await tree.files.write(Data("b".utf8), to: "/opt/deep/found.txt")
        await tree.reload()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HostedOutline(tree: tree, actions: .init(
            open: { _ in }, preview: { _ in }, save: { _ in }, delete: { _ in }, add: {}, addFolder: {}
        )))
        window.contentView?.layoutSubtreeIfNeeded()
        let outline = try #require(window.contentView.flatMap(Self.outline))
        func shown() -> [String] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? FileNode)?.path } }
        try await Self.wait { shown() == ["/opt/deep", "/opt/docs"] }
        outline.expandItem(outline.item(atRow: 1))
        try await Self.wait { shown() == ["/opt/deep", "/opt/docs", "/opt/docs/a.txt"] }

        await tree.search("found")
        try await Self.wait { shown() == ["/opt/deep/found.txt"] }
        outline.selectRowIndexes([0], byExtendingSelection: false)
        await tree.search("")
        try await Self.wait { shown() == ["/opt/deep", "/opt/deep/found.txt", "/opt/docs", "/opt/docs/a.txt"] }
        try await Self.wait { tree.selection.map(\.path) == ["/opt/deep/found.txt"] }

        window.close()
        _ = try await client.data(for: ["delete", "--force", name])
    }

    private struct HostedOutline: View {
        let tree: FileTree
        let actions: FileOutline.Actions

        var body: some View { FileOutline(tree: tree, revision: tree.revision, actions: actions) }
    }

    private static func outline(in view: NSView) -> NSOutlineView? {
        (view as? NSOutlineView) ?? view.subviews.lazy.compactMap(outline).first
    }

    private static func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    private static func wait(until condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(condition())
    }
}
