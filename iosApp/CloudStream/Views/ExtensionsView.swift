import SwiftUI

/// Port of the Settings Extensions screen: lists installed extensions,
/// repositories and providers, and installs new extensions from a
/// repository (repo.json) or a direct .cs3 URL. Extensions run through the
/// embedded CS3 engine (see docs/EXTENSIONS.md).
struct ExtensionsView: View {
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var store = ExtensionStore.shared

    @State private var addSheetOpen = false
    @State private var repositoryUrl = ""
    @State private var directUrl = ""
    @State private var repositoryEntries: [RepositoryExtension] = []
    @State private var repositoryLoadError: String?
    @State private var loadingRepository = false
    @State private var message: String?

    var body: some View {
        List {
            installedSection
            repositoriesSection
            providersSection
            if let message {
                Section {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            }
            aboutSection
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Extensions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    addSheetOpen = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundColor(theme.scheme.accent)
                }
            }
        }
        .sheet(isPresented: $addSheetOpen) {
            AddExtensionSheet(
                repositoryUrl: $repositoryUrl,
                directUrl: $directUrl,
                onAddRepository: { loadRepository() },
                onInstallDirect: { installDirect() }
            )
            .environmentObject(theme)
        }
    }

    // MARK: Sections

    private var installedSection: some View {
        Section("Installed extensions") {
            if store.installed.isEmpty {
                Text("No extensions installed yet. Add one with the + button.")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
            ForEach(store.installed) { extension_ in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "puzzlepiece.extension.fill")
                            .foregroundColor(theme.scheme.accent)
                        Text(extension_.name)
                            .foregroundColor(theme.scheme.textColor)
                        Spacer()
                        // Extensions that ask for settings open their own
                        // screen (the engine's openSettings → ui events).
                        if extension_.hasSettings {
                            Button {
                                Task {
                                    do {
                                        try await store.openSettings(for: extension_)
                                    } catch {
                                        store.reportError(error)
                                    }
                                }
                            } label: {
                                Image(systemName: "gearshape")
                                    .foregroundColor(theme.scheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        // An extension may leave windows in the background
                        // (its Support button): open them again here.
                        if !(store.supportPopups[extension_.path] ?? []).isEmpty {
                            Button {
                                Task {
                                    do {
                                        try await store.openSupportPopups(for: extension_)
                                    } catch {
                                        store.reportError(error)
                                    }
                                }
                            } label: {
                                Image(systemName: "lifepreserver")
                                    .foregroundColor(theme.scheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        Text("v\(extension_.version)")
                            .font(.system(size: 11))
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                    Text("\(extension_.providerNames.count) provider(s)")
                        .font(.system(size: 11))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
                .swipeActions {
                    Button(role: .destructive) {
                        Task {
                            await store.uninstall(extension_)
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        Task { await store.reload(extension_) }
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                }
            }
            if store.isInstalling {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Installing…")
                        .font(.system(size: 13))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            }
            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
            }
        }
    }

    private var repositoriesSection: some View {
        Section("Repositories") {
            if store.repositories.isEmpty {
                Text("No repositories added. Add one with the + button (a CloudStream repo.json URL).")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
            ForEach(store.repositories) { repository in
                HStack {
                    Image(systemName: "list.bullet")
                        .foregroundColor(theme.scheme.accent)
                    Text(repository.name)
                        .foregroundColor(theme.scheme.textColor)
                    Spacer()
                    Button("Browse") {
                        repositoryUrl = repository.url
                        loadRepository()
                    }
                    .font(.system(size: 12))
                    .foregroundColor(theme.scheme.accent)
                }
                .swipeActions {
                    Button(role: .destructive) {
                        store.removeRepository(repository)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var repositoryListing: some View {
        Section {
            if loadingRepository {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("Loading repository…")
                        .font(.system(size: 13))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            } else if let repositoryLoadError {
                Text(repositoryLoadError)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
            }
            ForEach(repositoryEntries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(entry.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(theme.scheme.textColor)
                        Spacer()
                        Text(entry.languageLabel)
                            .font(.system(size: 11))
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                    if !entry.descriptionText.isEmpty {
                        Text(entry.descriptionText)
                            .font(.system(size: 12))
                            .foregroundColor(theme.scheme.grayTextColor)
                            .lineLimit(2)
                    }
                    HStack {
                        Text(entry.statusLabel)
                            .font(.system(size: 11))
                            .foregroundColor(statusColor(entry.statusColor))
                        Spacer()
                        Button("Install") {
                            install(entry)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.scheme.accent)
                    }
                }
            }
        } header: {
            Text("Repository extensions")
        }
    }

    @ViewBuilder
    private var providersSection: some View {
        if !store.providers.isEmpty {
            Section("Active extension providers") {
                ForEach(store.providers) { provider in
                    HStack {
                        Image(systemName: "play.tv.fill")
                            .foregroundColor(theme.scheme.accent)
                        Text(provider.name)
                            .foregroundColor(theme.scheme.textColor)
                        Spacer()
                        Text(provider.lang.uppercased())
                            .font(.system(size: 11))
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                }
            }
        }
        // Keep browsing possible with extensions installed: the listing
        // shows while loading, on error, and whenever entries came back.
        if store.providers.isEmpty || loadingRepository || repositoryLoadError != nil || !repositoryEntries.isEmpty {
            repositoryListing
        }
    }

    private var aboutSection: some View {
        Section("About extensions on iOS") {
            Text("Extensions are real CloudStream .cs3 plugins. They run inside the app in an embedded OpenJDK Zero VM — their DEX code is converted to JVM classes and executed, exactly like on Android. Searches, loading and video links all go through the extension itself.")
                .font(.system(size: 13))
                .foregroundColor(theme.scheme.grayTextColor)
        }
    }

    // MARK: Actions

    private func statusColor(_ status: Int) -> Color {
        switch status {
        case 1: return .green
        case 2: return .yellow
        case 3: return .red
        default: return .gray
        }
    }

    private func loadRepository() {
        let url = repositoryUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        loadingRepository = true
        repositoryLoadError = nil
        repositoryEntries = []
        Task {
            do {
                let repository = ExtensionRepository(url: url, name: URL(string: url)?.host ?? url, iconUrl: nil)
                store.addRepository(url: url, name: repository.name, iconUrl: nil)
                let entries = try await store.extensions(in: repository)
                await MainActor.run {
                    repositoryEntries = entries
                    loadingRepository = false
                    addSheetOpen = false
                }
            } catch {
                await MainActor.run {
                    repositoryLoadError = error.localizedDescription
                    loadingRepository = false
                }
            }
        }
    }

    private func install(_ entry: RepositoryExtension) {
        message = "Installing \(entry.name)…"
        Task {
            do {
                try await store.installFromURL(entry.url)
                await MainActor.run {
                    message = "\(entry.name) installed — its providers are now searchable."
                }
            } catch {
                await MainActor.run {
                    message = "Install failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private func installDirect() {
        let url = directUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        addSheetOpen = false
        message = "Installing…"
        Task {
            do {
                try await store.installFromURL(url)
                await MainActor.run {
                    message = "Extension installed."
                    directUrl = ""
                }
            } catch {
                await MainActor.run {
                    message = "Install failed: \(error.localizedDescription)"
                }
            }
        }
    }
}

/// Sheet with two fields: a repository URL and a direct .cs3 URL.
struct AddExtensionSheet: View {
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @Binding var repositoryUrl: String
    @Binding var directUrl: String
    let onAddRepository: () -> Void
    let onInstallDirect: () -> Void

    var body: some View {
        NavigationView {
            Form {
                Section("Add a repository") {
                    TextField("https://example.com/repo.json", text: $repositoryUrl)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    Button("Load repository") {
                        onAddRepository()
                    }
                }
                Section("Install a single extension") {
                    TextField("https://example.com/extension.cs3", text: $directUrl)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    Button("Install extension") {
                        onInstallDirect()
                    }
                }
                Section {
                    Text("CloudStream repositories are JSON lists of extensions (repo.json). Their entries can be installed with one tap; direct .cs3 links install as they are.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            }
            .navigationTitle("Add extensions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
