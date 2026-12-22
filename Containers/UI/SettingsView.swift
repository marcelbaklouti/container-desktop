import SwiftUI
import ServiceManagement

enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Sets it for the whole app: every window, sheet, and the menu bar.
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum SettingsTab: String {
    case general
    case defaults
    case notifications
    case updates
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("defaultCPUs") private var defaultCPUs = ""
    @AppStorage("defaultMemory") private var defaultMemory = ""
    @AppStorage("defaultsToMacTimeZone") private var defaultsToMacTimeZone = false
    @AppStorage("startSystemOnOpen") private var startSystemOnOpen = true
    @AppStorage("notifyExits") private var notifyExits = true
    @AppStorage("notifyDaemon") private var notifyDaemon = true
    @AppStorage("notifyUpdates") private var notifyUpdates = true
    @AppStorage("autoDownloadUpdates") private var autoDownloadUpdates = true
    @AppStorage("pollInterval") private var pollIntervalRaw = PollInterval.standard.rawValue
    @AppStorage("settingsTab") private var tab = SettingsTab.general
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginItemError: String?
    @Environment(AppUpdater.self) private var updater

    var body: some View {
        TabView(selection: $tab) {
            Form {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { appearance in
                        Text(appearance.label).tag(appearance)
                    }
                }
                .onChange(of: appearance) { _, value in value.apply() }
                Section {
                    Toggle(isOn: $openAtLogin) {
                        Text("Open at login")
                        Text(loginItemError ?? String(localized: "Keeps your containers a click away in the menu bar."))
                            .foregroundStyle(loginItemError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    }
                    .onChange(of: openAtLogin) { _, enabled in
                        updateLoginItem(enabled: enabled)
                    }
                    Toggle(isOn: $startSystemOnOpen) {
                        Text("Start the container system when the app opens")
                        Text("Containers that restart automatically start with it. Automatic restarts and health checks need Container Desktop to be open; the menu bar is enough.")
                    }
                }
                Picker(selection: $pollIntervalRaw) {
                    Text("Fast").tag(PollInterval.fast.rawValue)
                    Text("Normal").tag(PollInterval.standard.rawValue)
                    Text("Relaxed").tag(PollInterval.relaxed.rawValue)
                } label: {
                    Text("Refresh rate")
                    Text("Fast shows changes sooner and uses slightly more energy.")
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }
            .tag(SettingsTab.general)

            Form {
                Section {
                    CPUPicker(selection: $defaultCPUs)
                    MemoryPicker(selection: $defaultMemory)
                    Toggle("Use this Mac’s time zone", isOn: $defaultsToMacTimeZone)
                } header: {
                    Text("New Containers")
                } footer: {
                    Text("Used for containers and stacks you start here. Automatic follows Defaults in System, which also apply to the command line. Without this Mac’s time zone, containers and their logs use UTC.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Defaults", systemImage: "slider.horizontal.3") }
            .tag(SettingsTab.defaults)

            Form {
                Section("Notify Me When") {
                    Toggle("A container stops unexpectedly", isOn: $notifyExits)
                    Toggle("The container system stops", isOn: $notifyDaemon)
                    Toggle("An update is available", isOn: $notifyUpdates)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Notifications", systemImage: "bell") }
            .tag(SettingsTab.notifications)

            Form {
                Section {
                    LabeledContent("Current Version", value: updater.currentVersion)
                    LabeledContent("Latest Version", value: updater.latestVersion ?? "–")
                    Toggle("Download updates automatically", isOn: $autoDownloadUpdates)
                    updateRow
                }
            }
            .formStyle(.grouped)
            .task { await updater.checkForUpdates() }
            .tabItem { Label("Updates", systemImage: "arrow.down.circle") }
            .tag(SettingsTab.updates)
        }
        .frame(width: 560, height: 420)
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            openAtLogin = SMAppService.mainApp.status == .enabled
            loginItemError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var updateRow: some View {
        switch updater.phase {
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.secondary)
            }
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: fraction)
                Text("Downloading… \(String(Int(fraction * 100)))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .verifying:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Verifying…").foregroundStyle(.secondary)
            }
        case .readyToInstall(let version):
            LabeledContent {
                Button("Restart to Update") {
                    Task { await updater.installStagedUpdate() }
                }
            } label: {
                Label("Version \(version) is ready to install.", systemImage: "checkmark.seal")
            }
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Installing update…").foregroundStyle(.secondary)
            }
        case .failed(let message):
            LabeledContent {
                Button("Try Again") {
                    Task {
                        await updater.checkForUpdates()
                        if updater.isUpdateAvailable { await updater.stageUpdate() }
                    }
                }
            } label: {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        case .idle:
            if updater.isUpdateAvailable {
                Button {
                    Task { await updater.stageUpdate() }
                } label: {
                    Label("Download Update", systemImage: "arrow.down.circle")
                }
            } else if updater.latestVersion != nil {
                Label("Container Desktop is up to date.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Button("Check for Updates") { Task { await updater.checkForUpdates() } }
            }
        }
    }
}
