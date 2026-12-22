import SwiftUI
import UniformTypeIdentifiers

/// The files as a list with folders that open in place, the way the Finder shows them.
struct FileOutline: NSViewRepresentable {
    struct Actions {
        let open: (FileNode) -> Void
        let preview: (FileNode) -> Void
        let save: ([FileNode]) -> Void
        let delete: ([FileNode]) -> Void
        let add: () -> Void
        let addFolder: () -> Void
    }

    let tree: FileTree
    /// Passed in so that a change to it updates the outline.
    let revision: Int
    let actions: Actions

    func makeCoordinator() -> Coordinator { Coordinator(tree: tree, actions: actions) }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = KeyedOutlineView()
        outline.coordinator = context.coordinator
        context.coordinator.outline = outline
        outline.style = .fullWidth
        outline.rowHeight = 24
        outline.intercellSpacing = NSSize(width: 10, height: 0)
        outline.usesAlternatingRowBackgroundColors = true
        outline.allowsMultipleSelection = true
        outline.autosaveTableColumns = false
        outline.columnAutoresizingStyle = .noColumnAutoresizing
        outline.setAccessibilityLabel(String(localized: "Files"))
        for column in Column.allCases {
            let item = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            item.title = column.title
            item.width = column.width
            item.minWidth = column == .name ? 120 : 50
            item.resizingMask = []
            item.headerCell.alignment = column == .size ? .right : .left
            if let order = column.order { item.sortDescriptorPrototype = NSSortDescriptor(key: order.rawValue, ascending: column == .name) }
            outline.addTableColumn(item)
            if column == .name { outline.outlineTableColumn = item }
        }
        outline.sortDescriptors = [NSSortDescriptor(key: FileEntry.Order.name.rawValue, ascending: true)]
        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.target = context.coordinator
        outline.doubleAction = #selector(Coordinator.openClicked)
        outline.registerForDraggedTypes([.fileURL])
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.setDraggingSourceOperationMask([], forLocal: true)
        let menu = NSMenu()
        menu.delegate = context.coordinator
        outline.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.fitColumns), name: NSView.frameDidChangeNotification, object: scroll.contentView
        )
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.actions = actions
        context.coordinator.show(revision: revision)
    }

    enum Column: String, CaseIterable {
        case name, size, modified, mode

        var title: String {
            switch self {
            case .name: String(localized: "Name")
            case .size: String(localized: "Size")
            case .modified: String(localized: "Date Modified")
            case .mode: String(localized: "Permissions")
            }
        }

        var width: CGFloat {
            switch self {
            case .name: 200
            case .size: 66
            case .modified: 122
            case .mode: 86
            }
        }

        /// Narrower than this, the column makes room for the names.
        var minimumOutlineWidth: CGFloat {
            switch self {
            case .name, .size: 0
            case .modified: 440
            case .mode: 620
            }
        }

        var order: FileEntry.Order? { FileEntry.Order(rawValue: rawValue) }
    }

    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
        let tree: FileTree
        var actions: Actions
        weak var outline: NSOutlineView?
        private var shownRevision = -1
        private var arranged: [String: [FileNode]] = [:]
        private var isShowing = false

        init(tree: FileTree, actions: Actions) {
            self.tree = tree
            self.actions = actions
        }

        func show(revision: Int) {
            guard revision != shownRevision, let outline else { return }
            shownRevision = revision
            isShowing = true
            let selected = Set(tree.selection.map(\.path))
            arranged = [:]
            outline.reloadData()
            restoreOpenFolders(tree.top)
            for folder in tree.opened { outline.expandItem(folder) }
            tree.opened = []
            let trails = tree.revealed
            tree.revealed = []
            for trail in trails { for folder in trail.dropLast() { outline.expandItem(folder) } }
            let targets = trails.compactMap(\.last)
            let rows = (0..<outline.numberOfRows).filter { row in
                guard let node = outline.item(atRow: row) as? FileNode else { return false }
                return targets.isEmpty ? selected.contains(node.path) : targets.contains(node)
            }
            outline.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
            if !targets.isEmpty, let first = rows.first { outline.scrollRowToVisible(first) }
            isShowing = false
            // The selection may have lost items that are gone. Told later, since this runs while the view is being updated.
            Task { self.readSelection() }
        }

        /// The outline forgets the folders that a search took off the screen.
        private func restoreOpenFolders(_ nodes: [FileNode]) {
            for node in nodes where node.isExpanded && node.children != nil {
                outline?.expandItem(node)
                restoreOpenFolders(node.children ?? [])
            }
        }

        /// Columns that don’t fit give way, and the names take what is left. Goes by the scroll view,
        /// since the outline itself grows and shrinks with its columns.
        @objc func fitColumns() {
            guard let outline, let width = outline.enclosingScrollView?.contentView.bounds.width, width > 0 else { return }
            var remaining = width
            for item in outline.tableColumns {
                guard let column = Column(rawValue: item.identifier.rawValue) else { continue }
                item.isHidden = width < column.minimumOutlineWidth
                if !item.isHidden { remaining -= outline.intercellSpacing.width + (column == .name ? 0 : column.width) }
            }
            outline.outlineTableColumn?.width = remaining - 11
        }

        private func children(of item: Any?) -> [FileNode] {
            let node = item as? FileNode
            let key = node?.path ?? ""
            if let known = arranged[key] { return known }
            let nodes = Dictionary(tree.children(of: node).map { ($0.entry.name, $0) }, uniquingKeysWith: { first, _ in first })
            let descriptor = outline?.sortDescriptors.first
            let order = descriptor?.key.flatMap(FileEntry.Order.init) ?? .name
            let sorted = FileEntry.sorted(nodes.values.map(\.entry), by: order, ascending: descriptor?.ascending ?? true).compactMap { nodes[$0.name] }
            arranged[key] = sorted
            return sorted
        }

        // MARK: Contents

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(of: item).count }
        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(of: item)[index] }
        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? FileNode)?.isFolder == true }

        func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            shownRevision = -1
            show(revision: tree.revision)
        }

        func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
            guard let node = item as? FileNode, node.children == nil else { return true }
            Task {
                guard await tree.open(node) else { return }
                arranged[node.path] = nil
                outlineView.reloadItem(node, reloadChildren: true)
                Self.animates { outlineView.animator().expandItem(node) }
            }
            return false
        }

        func outlineViewItemDidExpand(_ notification: Notification) { (notification.userInfo?["NSObject"] as? FileNode)?.isExpanded = true }
        func outlineViewItemDidCollapse(_ notification: Notification) { (notification.userInfo?["NSObject"] as? FileNode)?.isExpanded = false }
        func outlineViewSelectionDidChange(_ notification: Notification) { if !isShowing { readSelection() } }

        private func readSelection() {
            guard let outline else { return }
            let nodes = outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? FileNode }
            if nodes != tree.selection { tree.selection = nodes }
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let node = item as? FileNode, let tableColumn, let column = Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
            if column == .name {
                let cell = outlineView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileNameCell ?? FileNameCell(identifier: tableColumn.identifier)
                cell.show(node, isChanged: tree.changes.contains(node.path))
                cell.textField?.delegate = self
                return cell
            }
            let cell = outlineView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileFactCell ?? FileFactCell(identifier: tableColumn.identifier, alignment: column == .size ? .right : .left)
            cell.textField?.stringValue = switch column {
            case .size: node.entry.kind == .file ? Int64(node.entry.size).formatted(.byteCount(style: .file, spellsOutZero: false)) : "--"
            case .modified: node.entry.modified.map(DateText.exact) ?? ""
            case .mode: node.entry.mode
            case .name: ""
            }
            return cell
        }

        func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any) -> String? {
            tableColumn?.identifier.rawValue == Column.name.rawValue ? (item as? FileNode)?.name : nil
        }

        // MARK: Opening, renaming, deleting

        private var targets: [FileNode] {
            guard let outline else { return [] }
            let row = outline.clickedRow
            if row >= 0, !outline.selectedRowIndexes.contains(row) { return [outline.item(atRow: row) as? FileNode].compactMap(\.self) }
            return selected
        }

        /// What the keyboard acts on: never the row that was clicked last, only what is selected now.
        private var selected: [FileNode] {
            outline.map { outline in outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? FileNode } } ?? []
        }

        @objc func openClicked() {
            guard let outline, let node = outline.item(atRow: outline.clickedRow) as? FileNode else { return }
            open(node)
        }

        func openSelection() { if let node = selected.first { open(node) } }
        func previewSelection() { if let node = selected.first, !node.isFolder { actions.preview(node) } }
        func deleteSelection() { if !selected.isEmpty { actions.delete(selected) } }
        func renameSelection() { rename(selected) }

        private func open(_ node: FileNode) {
            guard node.isFolder else { return actions.open(node) }
            Self.animates { [outline] in
                if outline?.isItemExpanded(node) == true { outline?.animator().collapseItem(node) } else { outline?.animator().expandItem(node) }
            }
        }

        /// The outline’s own animation doesn’t look at Reduce Motion.
        private static func animates(_ change: () -> Void) {
            NSAnimationContext.runAnimationGroup { context in
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { context.duration = 0 }
                change()
            }
        }

        private func rename(_ nodes: [FileNode]) {
            guard let outline, let node = nodes.first, nodes.count == 1 else { return }
            let row = outline.row(forItem: node)
            guard row >= 0, let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileNameCell, let field = cell.textField else { return }
            outline.selectRowIndexes([row], byExtendingSelection: false)
            field.stringValue = node.name
            field.isEditable = true
            outline.window?.makeFirstResponder(field)
            // As in the Finder, the ending stays out of the selection.
            let base = (node.name as NSString).deletingPathExtension
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: ((node.isFolder ? node.name : base) as NSString).length)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            control.abortEditing()
            finishEditing(control)
            return true
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, field.isEditable else { return }
            let name = field.stringValue
            if let node = finishEditing(field) { tree.rename(node, to: name) }
        }

        @discardableResult
        private func finishEditing(_ control: NSControl) -> FileNode? {
            guard let outline, let field = control as? NSTextField, let cell = field.superview as? FileNameCell else { return nil }
            field.isEditable = false
            guard let node = outline.item(atRow: outline.row(for: cell)) as? FileNode else { return nil }
            cell.show(node, isChanged: tree.changes.contains(node.path))
            outline.window?.makeFirstResponder(outline)
            return node
        }

        // MARK: Menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            let nodes = targets
            let isOnItem = (outline?.clickedRow ?? -1) >= 0
            guard isOnItem, let node = nodes.first else {
                menu.addItem(menuItem(String(localized: "Add Files…"), symbol: "plus") { [actions] in actions.add() })
                menu.addItem(menuItem(String(localized: "New Folder…"), symbol: "folder.badge.plus") { [actions] in actions.addFolder() })
                return
            }
            if nodes.count == 1 {
                menu.addItem(menuItem(String(localized: "Open"), symbol: "arrow.up.forward.square") { [weak self] in self?.open(node) })
                if !node.isFolder {
                    menu.addItem(menuItem(String(localized: "Quick Look"), symbol: "eye") { [actions] in actions.preview(node) })
                }
                if tree.matches != nil {
                    menu.addItem(menuItem(String(localized: "Show in Enclosing Folder"), symbol: "folder") { [tree] in Task { await tree.reveal([node.path]) } })
                }
                menu.addItem(.separator())
            }
            menu.addItem(menuItem(String(localized: "Save to Mac…"), symbol: "square.and.arrow.down") { [actions] in actions.save(nodes) })
            menu.addItem(menuItem(nodes.count == 1 ? String(localized: "Copy Path") : String(localized: "Copy Paths"), symbol: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(nodes.map(\.path).joined(separator: "\n"), forType: .string)
            })
            menu.addItem(.separator())
            if nodes.count == 1 {
                menu.addItem(menuItem(String(localized: "Rename"), symbol: "pencil") { [weak self] in
                    self?.outline?.selectRowIndexes([self?.outline?.row(forItem: node) ?? 0], byExtendingSelection: false)
                    self?.rename(nodes)
                })
            }
            menu.addItem(menuItem(String(localized: "Delete…"), symbol: "trash") { [actions] in actions.delete(nodes) })
        }

        private func menuItem(_ title: String, symbol: String, perform: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(runMenuItem), keyEquivalent: "")
            item.target = self
            item.representedObject = perform
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return item
        }

        @objc private func runMenuItem(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }

        // MARK: Dragging

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
            guard let node = item as? FileNode, node.entry.kind != .special else { return nil }
            let promise = FilePromise(files: tree.files, name: node.name, folder: node.folder)
            let type = node.isFolder ? UTType.folder : UTType(filenameExtension: (node.name as NSString).pathExtension) ?? .data
            let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: promise)
            // The provider only holds its delegate weakly.
            provider.userInfo = promise
            return provider
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            guard info.draggingSource as? NSOutlineView !== outlineView, tree.activity == nil else { return [] }
            var folder = item as? FileNode
            if let node = folder, !node.isFolder { folder = outlineView.parent(forItem: node) as? FileNode }
            outlineView.setDropItem(folder, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return .copy
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
            let items = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            guard !items.isEmpty else { return false }
            tree.upload(items, to: (item as? FileNode)?.path ?? tree.files.root)
            return true
        }
    }
}

/// Space, Return and ⌘⌫ do what they do in the Finder.
private final class KeyedOutlineView: NSOutlineView {
    weak var coordinator: FileOutline.Coordinator?

    override func keyDown(with event: NSEvent) {
        let command = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 49 where !command: coordinator?.previewSelection()
        case 36, 76: coordinator?.renameSelection()
        case 51 where command: coordinator?.deleteSelection()
        case 125 where command: coordinator?.openSelection()
        default: super.keyDown(with: event)
        }
    }
}

private final class FileNameCell: NSTableCellView {
    private let target = NSTextField(labelWithString: "")
    private let marker = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.focusRingType = .default
        target.lineBreakMode = .byTruncatingTail
        target.textColor = .secondaryLabelColor
        target.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        target.setContentHuggingPriority(.init(1), for: .horizontal)
        marker.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 6, weight: .regular))
        marker.contentTintColor = .systemOrange
        for view in [icon, name, target, marker] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            target.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 2),
            marker.leadingAnchor.constraint(equalTo: target.trailingAnchor, constant: 4),
            marker.widthAnchor.constraint(equalToConstant: 8),
            marker.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        imageView = icon
        textField = name
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ node: FileNode, isChanged: Bool) {
        // Search results carry their whole path.
        textField?.stringValue = node.entry.name
        textField?.textColor = node.name.hasPrefix(".") ? .secondaryLabelColor : .labelColor
        target.stringValue = node.entry.linkTarget.map { "→ \($0)" } ?? ""
        imageView?.image = FileIcon.image(for: node)
        marker.isHidden = !isChanged
        let change = String(localized: "Changed since the container was created")
        marker.toolTip = change
        toolTip = isChanged ? "\(node.path)\n\(change)" : node.path
        textField?.setAccessibilityLabel(isChanged ? "\(node.entry.name), \(change)" : nil)
    }
}

private final class FileFactCell: NSTableCellView {
    init(identifier: NSUserInterfaceItemIdentifier, alignment: NSTextAlignment) {
        super.init(frame: .zero)
        self.identifier = identifier
        let field = NSTextField(labelWithString: "")
        field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        field.textColor = .secondaryLabelColor
        field.alignment = alignment
        field.lineBreakMode = .byTruncatingTail
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        textField = field
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The icons the Finder uses.
private enum FileIcon {
    private static var known: [String: NSImage] = [:]

    static func image(for node: FileNode) -> NSImage {
        let ending = (node.name as NSString).pathExtension.lowercased()
        let key = node.entry.isFolderLike ? "/" : node.entry.isExecutable && ending.isEmpty ? "!" : ending
        if let image = known[key] { return image }
        let type: UTType = switch key {
        case "/": .folder
        case "!": .unixExecutable
        // Files without a known type are nearly always configuration or scripts here.
        default: UTType(filenameExtension: ending).flatMap { $0.isDeclared ? $0 : nil } ?? .plainText
        }
        let image = NSWorkspace.shared.icon(for: type)
        known[key] = image
        return image
    }
}

/// Copies a file out of the container once it has been dropped somewhere.
private nonisolated final class FilePromise: NSObject, NSFilePromiseProviderDelegate, Sendable {
    let files: ContainerFiles
    let name: String
    let folder: String

    init(files: ContainerFiles, name: String, folder: String) {
        self.files = files
        self.name = name
        self.folder = folder
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
        nonisolated(unsafe) let completion = completionHandler
        Task {
            do {
                try await MacArchive.withTemporaryDirectory { directory in
                    guard let copy = try await files.download([name], in: folder, to: directory).first else { return }
                    try FileManager.default.moveItem(at: copy, to: url)
                }
                completion(nil)
            } catch {
                completion(error)
            }
        }
    }
}
