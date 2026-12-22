import SwiftUI
import AppKit

@main
struct ContainersApp: App {
    @State private var appModel = AppModel()
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environment(appModel)
                .environment(appModel.system)
                .environment(appModel.containers)
                .environment(appModel.stats)
                .environment(appModel.installer)
                .task { await appModel.launch() }
                .onAppear { appearance.apply() }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1200, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            // ⌘N belongs to the area in front rather than to "New Window".
            CommandGroup(replacing: .newItem) { NewItemCommands(appModel: appModel) }
            CommandGroup(after: .textEditing) {
                FindCommand()
                QuickOpenCommand(appModel: appModel)
            }
            CommandMenu("Actions") { ItemMenuCommands() }
            CommandGroup(after: .sidebar) {
                InspectorCommand()
                RefreshCommand()
                ListCommands(appModel: appModel)
                Divider()
                areaCommands
                Divider()
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Container Desktop") { showAboutPanel() }
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: appModel.updater)
            }
            CommandGroup(replacing: .help) {
                HelpMenuButton()
            }
        }

        WindowGroup("Container", id: "container", for: String.self) { $containerID in
            ContainerWindow(containerID: containerID ?? "")
                .environment(appModel)
                .environment(appModel.system)
                .environment(appModel.containers)
                .environment(appModel.stats)
        }
        .defaultSize(width: 820, height: 640)
        .windowResizability(.contentMinSize)

        WindowGroup("Stack Logs", id: "stack-logs", for: String.self) { $stackName in
            StackLogsWindow(stackName: stackName ?? "")
                .environment(appModel)
                .environment(appModel.containers)
                .environment(appModel.stats)
        }
        .windowResizability(.contentMinSize)

        Window("Container Desktop Help", id: "help") {
            HelpView()
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarContentView()
                .environment(appModel)
                .environment(appModel.system)
                .environment(appModel.containers)
                .environment(appModel.stats)
        } label: {
            Group {
            if appModel.runningCount > 0 {
                Label(String(appModel.runningCount), systemImage: appModel.daemonRunning ? "shippingbox.fill" : "shippingbox")
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: appModel.daemonRunning ? "shippingbox.fill" : "shippingbox")
            }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(menuBarDescription)
            .task { await appModel.launch() }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appModel.updater)
        }
    }

    private var menuBarDescription: String {
        guard appModel.daemonRunning else { return String(localized: "Container Desktop, container system stopped") }
        return appModel.runningCount == 1
            ? String(localized: "Container Desktop, 1 container running")
            : String(localized: "Container Desktop, \(appModel.runningCount) containers running")
    }

    /// ⌘1…⌘9 and ⌘0 jump straight to a sidebar area, Mail-style.
    @ViewBuilder
    private var areaCommands: some View {
        let areas = Area.resources + Area.tools
        ForEach(Array(areas.enumerated()), id: \.element) { index, area in
            Button {
                _ = appModel.navigator.open(area)
            } label: {
                Text(area.titleKey)
            }
            .keyboardShortcut(KeyEquivalent(Character("\((index + 1) % 10)")), modifiers: .command)
        }
    }
}

private struct CheckForUpdatesButton: View {
    let updater: AppUpdater
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Check for Updates…") {
            UserDefaults.standard.set(SettingsTab.updates.rawValue, forKey: "settingsTab")
            openSettings()
            Task { await updater.checkForUpdates() }
        }
    }
}

private struct HelpMenuButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Container Desktop Help") {
            openWindow(id: "help")
        }
        .keyboardShortcut("?", modifiers: .command)
    }
}

/// Standard macOS About panel, with the copyright (from Info.plist) plus the
/// legally-required "not affiliated with Apple" notice in the credits.
@MainActor
private func showAboutPanel() {
    let notice = "Not affiliated with, endorsed by, or sponsored by Apple Inc. "
        + "Apple, macOS, and Apple Silicon are trademarks of Apple Inc.\n\n"
        + "Product logos identify the software in an image and belong to their owners. Artwork from Simple Icons; "
        + "Debian, Forgejo, Jenkins, PHP, Rocky Linux, Ruby, and Rust logos under Creative Commons Attribution-ShareAlike, "
        + "OpenTelemetry under Creative Commons Attribution."
    NSApplication.shared.orderFrontStandardAboutPanel(options: [
        .credits: NSAttributedString(
            string: notice,
            attributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
    ])
    NSApplication.shared.activate(ignoringOtherApps: true)
}
