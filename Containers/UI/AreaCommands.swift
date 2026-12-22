import SwiftUI

/// What the menu bar offers for the area in front: File › New…, View › Refresh, Edit › Find, and the Actions menu.
struct AreaCommand {
    let title: LocalizedStringKey
    let action: () -> Void
}

extension FocusedValues {
    @Entry var newItem: AreaCommand?
    @Entry var refreshArea: AreaCommand?
    @Entry var findInList: AreaCommand?
    @Entry var findInLogs: AreaCommand?
    /// The context menu of what is selected.
    @Entry var itemMenu: AnyView?
}

extension View {
    func newItemCommand(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        focusedSceneValue(\.newItem, AreaCommand(title: title, action: action))
    }

    func refreshCommand(_ action: @escaping () async -> Void) -> some View {
        focusedSceneValue(\.refreshArea, AreaCommand(title: "Refresh") { Task { await action() } })
    }

    func findInLogsCommand(_ action: @escaping () -> Void) -> some View {
        focusedSceneValue(\.findInLogs, AreaCommand(title: "Find", action: action))
    }

    /// Offers the actions of the selection in the menu bar too, where they can be found and used from the keyboard.
    func itemMenu(isEmpty: Bool, @ViewBuilder _ menu: () -> some View) -> some View {
        focusedSceneValue(\.itemMenu, isEmpty ? nil : AnyView(menu()))
    }

    /// The filter field of an area, which ⌘F goes to.
    func areaSearch(text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        modifier(AreaSearch(text: text, prompt: prompt))
    }

    /// The details of the selection. Whether they are shown is one choice for all areas, and it stays.
    func itemInspector(
        hasSelection: Bool,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        modifier(ItemInspector(hasSelection: hasSelection, inspector: content))
    }
}

private struct AreaSearch: ViewModifier {
    @Binding var text: String
    let prompt: LocalizedStringKey
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .searchable(text: $text, prompt: Text(prompt))
            .searchFocused($isFocused)
            .focusedSceneValue(\.findInList, AreaCommand(title: "Find") { isFocused = true })
    }
}

private struct ItemInspector<Inspector: View>: ViewModifier {
    @AppStorage("showsInspector") private var isShown = true
    let hasSelection: Bool
    @ViewBuilder let inspector: () -> Inspector

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: Binding(get: { isShown && hasSelection }, set: { if hasSelection { isShown = $0 } })) {
                Group {
                    if hasSelection { inspector() } else { Color.clear }
                }
                // Wide enough for the five tabs of a container. In less they are squeezed only at the next click, which moves
                // the tab that is being clicked.
                .inspectorColumnWidth(min: 340, ideal: 362, max: 760)
            }
            .toolbar {
                ToolbarItem {
                    Button { isShown.toggle() } label: { Label(isShown && hasSelection ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.right") }
                        .help(isShown && hasSelection ? "Hide Inspector" : "Show Inspector")
                        .disabled(!hasSelection)
                }
            }
    }
}

struct NewItemCommands: View {
    let appModel: AppModel
    @FocusedValue(\.newItem) private var newItem

    var body: some View {
        Button(newItem?.title ?? "New") {
            if let area = appModel.navigator.area, appModel.navigator.open(area) { newItem?.action() }
        }
        .keyboardShortcut("n", modifiers: .command)
        .disabled(newItem == nil)
        // The Stacks area already offers it above. ⇧⌘N works there through its toolbar button.
        if appModel.navigator.area != .stacks {
            Button("Launch Stack…") {
                if appModel.navigator.open(.stacks) { appModel.navigator.wantsComposeFile = true }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(!appModel.daemonRunning)
        }
        if appModel.dockerAvailability != .notInstalled {
            Button("Migrate from Docker…") {
                if appModel.navigator.open(.containers) { appModel.navigator.wantsMigration = true }
            }
            .disabled(!appModel.daemonRunning)
        }
    }
}

struct RefreshCommand: View {
    @FocusedValue(\.refreshArea) private var refresh

    var body: some View {
        Button("Refresh") { refresh?.action() }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(refresh == nil)
    }
}

/// Searches the log when one is shown, and the list otherwise.
struct FindCommand: View {
    @FocusedValue(\.findInLogs) private var findInLogs
    @FocusedValue(\.findInList) private var findInList

    var body: some View {
        Button("Find…") { (findInLogs ?? findInList)?.action() }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(findInLogs == nil && findInList == nil)
    }
}

struct QuickOpenCommand: View {
    let appModel: AppModel

    var body: some View {
        Button("Go To…") {
            MainWindow.show()
            if appModel.navigator.open(appModel.navigator.area ?? .containers) { appModel.navigator.isQuickOpenShown = true }
        }
        .keyboardShortcut("k", modifiers: .command)
        .disabled(!appModel.daemonRunning)
    }
}

struct InspectorCommand: View {
    @AppStorage("showsInspector") private var isShown = true

    var body: some View {
        Button(isShown ? "Hide Inspector" : "Show Inspector") { isShown.toggle() }
            .keyboardShortcut("i", modifiers: [.command, .option])
    }
}

/// How the list in front is sorted and filtered, as its toolbar menu offers it too.
struct ListCommands: View {
    let appModel: AppModel
    @AppStorage("showsRunningOnly") private var runningOnly = false
    @AppStorage("imageOrder") private var imageOrder = ListOrder.name
    @AppStorage("volumeOrder") private var volumeOrder = ListOrder.name

    var body: some View {
        if appModel.daemonRunning {
            switch appModel.navigator.area {
            case .containers: Toggle("Show Running Only", isOn: $runningOnly)
            case .images: ListOrderPicker(order: $imageOrder)
            case .volumes: ListOrderPicker(order: $volumeOrder)
            default: EmptyView()
            }
        }
    }
}

struct ItemMenuCommands: View {
    @FocusedValue(\.itemMenu) private var itemMenu

    var body: some View {
        if let itemMenu { itemMenu } else { Text("Nothing Selected") }
    }
}

/// Deletes the selection from a menu or with ⌘⌫, which keeps its usual meaning while text is being edited.
struct DeleteMenuButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive) {
            if let editor = NSApp.keyWindow?.firstResponder as? NSText {
                editor.doCommand(by: #selector(NSResponder.deleteToBeginningOfLine(_:)))
            } else {
                action()
            }
        } label: {
            Label(title, systemImage: "trash")
        }
        .keyboardShortcut(.delete, modifiers: .command)
    }
}

struct ListOrderPicker: View {
    @Binding var order: ListOrder

    var body: some View {
        Picker(selection: $order) {
            Text("Name").tag(ListOrder.name)
            Text("Size").tag(ListOrder.size)
            Text("Date Created").tag(ListOrder.date)
        } label: {
            Label("Sort By", systemImage: "arrow.up.arrow.down")
        }
        .pickerStyle(.menu)
    }
}
