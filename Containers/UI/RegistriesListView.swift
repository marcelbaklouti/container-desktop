import SwiftUI

struct RegistriesListView: View {
    @Environment(AppModel.self) private var appModel
    @State private var searchText = ""
    @State private var selection: Set<String> = []
    @State private var showLogin = false
    @State private var pendingLogout: [RegistryLogin] = []

    private var store: RegistryStore { appModel.registries }

    var body: some View {
        List(selection: $selection) {
            ForEach(filteredLogins) { login in
                HStack(spacing: 12) {
                    SymbolTile("person.badge.key.fill", color: .green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(login.hostname).font(.headline)
                        if let username = login.username {
                            Text("Signed in as \(username)").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Sign Out") { pendingLogout = [login] }
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(login.hostname)
                .accessibilityValue(login.username.map { String(localized: "Signed in as \($0)") } ?? String(localized: "Signed in"))
                .accessibilityAction(named: "Sign Out") { pendingLogout = [login] }
                .tag(login.id)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { pendingLogout = [login] } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
        }
        .itemMenu(isEmpty: selection.isEmpty) { registryMenu(selection) }
        .contextMenu(forSelectionType: String.self) { ids in
            registryMenu(ids)
        }
        .onDeleteCommand {
            pendingLogout = store.logins.filter { selection.contains($0.id) }
        }
        .onChange(of: store.logins) { _, items in
            let trimmed = selection.intersection(Set(items.map(\.id)))
            if trimmed != selection { selection = trimmed }
        }
        .overlay { emptyState }
        .navigationTitle("Registries")
        .areaSearch(text: $searchText, prompt: "Filter registries")
        .toolbar {
            ToolbarItem {
                Button { showLogin = true } label: { Label("Sign In", systemImage: "plus") }
                    .help("Sign In to a Registry…")
                    .accessibilityLabel("Sign In to a Registry")
            }
        }
        .newItemCommand("Sign In to a Registry…") { showLogin = true }
        .refreshCommand { await store.refresh() }
        .task { await store.refresh() }
        .sheet(isPresented: $showLogin) { RegistryLoginSheet(store: store) }
        .confirmationDialog(pendingLogout.count == 1 ? "Sign out of \(pendingLogout.first?.hostname ?? "")?" : "Sign out of \(pendingLogout.count) registries?", isPresented: logoutBinding) {
            Button("Sign Out", role: .destructive) {
                let hostnames = pendingLogout.map(\.hostname)
                pendingLogout = []
                Task { await store.logout(hostnames) }
            }
        } message: {
            Text("Private images there can’t be downloaded or updated until you sign in again.")
        }
        .issueAlert(issueBinding) { remedy in
            Task { await appModel.perform(remedy) }
        }
    }

    private var filteredLogins: [RegistryLogin] {
        store.logins.filter { searchText.isEmpty || $0.hostname.localizedCaseInsensitiveContains(searchText) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.hasLoaded {
            ProgressView().controlSize(.large)
        } else if store.logins.isEmpty {
            EmptyStateGuide(
                icon: "person.badge.key",
                title: "No Registries",
                message: "Public images need no account. Sign in to Docker Hub, GitHub, or another registry to download private images and push your own.",
                primaryLabel: "Sign In",
                primaryAction: { showLogin = true },
                shortcuts: [
                    KeyboardHint(label: "Sign in to a registry", keys: "⌘N"),
                    KeyboardHint(label: "Help", keys: "⌘?"),
                    KeyboardHint(label: "Settings", keys: "⌘,"),
                ]
            )
        } else if filteredLogins.isEmpty, !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    @ViewBuilder
    private func registryMenu(_ ids: Set<String>) -> some View {
        let selected = store.logins.filter { ids.contains($0.id) }
        if !selected.isEmpty {
            Button(role: .destructive) { pendingLogout = selected } label: {
                Label(selected.count == 1 ? "Sign Out…" : "Sign Out of \(selected.count)…", systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
    }

    private var logoutBinding: Binding<Bool> {
        Binding(get: { !pendingLogout.isEmpty }, set: { if !$0 { pendingLogout = [] } })
    }

    private var issueBinding: Binding<RuntimeIssue?> {
        Binding(get: { store.issue }, set: { store.issue = $0 })
    }
}

struct RegistryLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: RegistryStore

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text("Sign In to a Registry")) {
            Form {
                Section {
                    TextField("Server", text: $server, prompt: Text("docker.io"))
                        .textContentType(.URL)
                    TextField("Username", text: $username)
                        .textContentType(.username)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                } footer: {
                    Text("Docker Hub and GitHub want an access token here instead of your password.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isWorking) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Sign In", while: "Signing in…", isWorking: isWorking) { Task { await login() } }
                        .disabled(server.isEmpty || username.isEmpty || password.isEmpty || isWorking)
                }
            }
        }
        .frame(width: 460, height: 340)
        .interactiveDismissDisabled(isWorking)
    }

    private func login() async {
        isWorking = true
        error = nil
        do {
            try await store.login(server: server, username: username, password: password)
            dismiss()
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isWorking = false
        }
    }
}
