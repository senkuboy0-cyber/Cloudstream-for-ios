import SwiftUI
import Shared

/// Port of the CloudStream settings screens: General, Player, Subtitles,
/// Providers, Extensions, Updates and About — same categories and options,
/// all persisted through the shared Kotlin AppSettings (NSUserDefaults).
struct SettingsView: View {
    @EnvironmentObject var theme: ThemeManager

    var body: some View {
        NavigationView {
            List {
                Section("General") {
                    NavigationLink("Appearance") {
                        AppearanceSettingsView()
                    }
                    NavigationLink("Preferred media") {
                        PreferredMediaSettingsView()
                    }
                    HStack {
                        Text("App language")
                        Spacer()
                        Text(Kotlin.shared.api.settings.appLanguage.uppercased())
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                    NavigationLink("DNS") {
                        DnsSettingsView()
                    }
                }

                Section("Player") {
                    NavigationLink("Player settings") {
                        PlayerSettingsView()
                    }
                    NavigationLink("Subtitles") {
                        SubtitleSettingsView()
                    }
                }

                Section("Providers") {
                    NavigationLink("Providers") {
                        ProvidersSettingsView()
                    }
                    NavigationLink("Extensions") {
                        ExtensionsInfoView()
                    }
                }

                Section("Updates") {
                    NavigationLink("Updates") {
                        UpdatesSettingsView()
                    }
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("v\(ApiKt.appVersionName())")
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                    NavigationLink("About / Disclaimer") {
                        AboutView()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.scheme.blackBackground)
            .cloudStreamBackground(theme.scheme)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Appearance

struct AppearanceSettingsView: View {
    @EnvironmentObject var theme: ThemeManager

    var body: some View {
        List {
            Section("Theme") {
                ForEach(CloudStreamThemeMode.allCases) { mode in
                    Button {
                        theme.mode = mode.rawValue
                        theme.save()
                    } label: {
                        HStack {
                            Text(mode.rawValue)
                                .foregroundColor(theme.scheme.textColor)
                            Spacer()
                            if theme.mode == mode.rawValue {
                                Image(systemName: "checkmark")
                                    .foregroundColor(theme.scheme.accent)
                            }
                        }
                    }
                }
            }

            Section("Primary color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(Array(CloudStreamTheme.primaryColors.enumerated()), id: \.offset) { index, entry in
                        Button {
                            theme.primaryColorIndex = index
                            theme.save()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: entry.hex))
                                    .frame(width: 40, height: 40)
                                if theme.primaryColorIndex == index {
                                    Circle()
                                        .strokeBorder(theme.scheme.textColor, lineWidth: 2)
                                        .frame(width: 46, height: 46)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Preferred media

struct PreferredMediaSettingsView: View {
    @EnvironmentObject var theme: ThemeManager

    private let options = [(0, "All"), (1, "Movies"), (2, "TV Series")]

    var body: some View {
        List {
            ForEach(options, id: \.0) { value, label in
                Button {
                    Kotlin.shared.api.settings.preferredMedia = Int32(value)
                } label: {
                    HStack {
                        Text(label).foregroundColor(theme.scheme.textColor)
                        Spacer()
                        if Int(Kotlin.shared.api.settings.preferredMedia) == value {
                            Image(systemName: "checkmark").foregroundColor(theme.scheme.accent)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Preferred media")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - DNS

struct DnsSettingsView: View {
    @EnvironmentObject var theme: ThemeManager

    /// Mirrors DohProviders from the Android app.
    private let options = [
        (0, "None (System DNS)"),
        (1, "Google"),
        (2, "Cloudflare"),
        (4, "AdGuard"),
        (6, "Quad9"),
        (7, "DNS.sb"),
    ]

    var body: some View {
        List {
            ForEach(options, id: \.0) { value, label in
                Button {
                    Kotlin.shared.api.settings.dns = Int32(value)
                } label: {
                    HStack {
                        Text(label).foregroundColor(theme.scheme.textColor)
                        Spacer()
                        if Int(Kotlin.shared.api.settings.dns) == value {
                            Image(systemName: "checkmark").foregroundColor(theme.scheme.accent)
                        }
                    }
                }
            }
            Section {
                Text("DNS-over-HTTPS is applied to in-app requests through the Ktor client. Some providers may require a VPN regardless.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("DNS")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Player

struct PlayerSettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @State private var speed: Double = 1.0
    @State private var autoPlayNext = true
    @State private var seekTime = 10
    @State private var maxQuality = 0

    var body: some View {
        List {
            Section("Playback") {
                HStack {
                    Text("Default speed")
                    Spacer()
                    Text("\(speed, specifier: "%.2f")x")
                        .foregroundColor(theme.scheme.grayTextColor)
                }
                Slider(value: $speed, in: 0.25...4, step: 0.25) { _ in
                    Kotlin.shared.api.settings.defaultPlaybackSpeed = Float(speed)
                }

                Toggle("Auto play next episode", isOn: $autoPlayNext)
                    .onChange(of: autoPlayNext) { newValue in
                        Kotlin.shared.api.settings.autoPlayNext = newValue
                    }

                Picker("Double tap seek", selection: $seekTime) {
                    Text("10s").tag(10)
                    Text("30s").tag(30)
                    Text("60s").tag(60)
                }
                .onChange(of: seekTime) { newValue in
                    Kotlin.shared.api.settings.seekTimeSeconds = Int32(newValue)
                }

                Picker("Max quality", selection: $maxQuality) {
                    Text("Auto").tag(0)
                    Text("1080p").tag(1080)
                    Text("720p").tag(720)
                    Text("480p").tag(480)
                }
                .onChange(of: maxQuality) { newValue in
                    Kotlin.shared.api.settings.maxVideoQuality = Int32(newValue)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Player settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            speed = Double(Kotlin.shared.api.settings.defaultPlaybackSpeed)
            autoPlayNext = Kotlin.shared.api.settings.autoPlayNext
            seekTime = Int(Kotlin.shared.api.settings.seekTimeSeconds)
            maxQuality = Int(Kotlin.shared.api.settings.maxVideoQuality)
        }
    }
}

// MARK: - Subtitles

struct SubtitleSettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @State private var textSize = 18
    @State private var textColor = "#FFFFFF"
    @State private var backgroundColor = "#000000"

    private let colors = [
        ("#FFFFFF", "White"),
        ("#000000", "Black"),
        ("#FFFF00", "Yellow"),
        ("#00E5FF", "Cyan"),
        ("#FF6EC7", "Pink"),
    ]

    var body: some View {
        List {
            Section("Size") {
                HStack {
                    Text("Text size")
                    Spacer()
                    Text("\(textSize)").foregroundColor(theme.scheme.grayTextColor)
                }
                Slider(value: Binding(
                    get: { Double(textSize) },
                    set: { newValue in
                        textSize = Int(newValue)
                        Kotlin.shared.api.settings.subtitleTextSize = Int32(textSize)
                    }
                ), in: 12...36, step: 1)
            }

            Section("Text color") {
                ForEach(colors, id: \.0) { hex, label in
                    Button {
                        textColor = hex
                        Kotlin.shared.api.settings.subtitleColor = hex
                    } label: {
                        HStack {
                            Circle().fill(Color(hex: UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF)).frame(width: 18, height: 18)
                            Text(label).foregroundColor(theme.scheme.textColor)
                            Spacer()
                            if textColor == hex {
                                Image(systemName: "checkmark").foregroundColor(theme.scheme.accent)
                            }
                        }
                    }
                }
            }

            Section("Background") {
                Picker("Background color", selection: $backgroundColor) {
                    Text("None").tag("")
                    ForEach(colors, id: \.0) { hex, label in
                        Text(label).tag(hex)
                    }
                }
                .onChange(of: backgroundColor) { newValue in
                    Kotlin.shared.api.settings.subtitleBackgroundColor = newValue
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Subtitles")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            textSize = Int(Kotlin.shared.api.settings.subtitleTextSize)
            textColor = Kotlin.shared.api.settings.subtitleColor
            backgroundColor = Kotlin.shared.api.settings.subtitleBackgroundColor
        }
    }
}

// MARK: - Providers

struct ProvidersSettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @State private var providers: [(String, Bool)] = []

    var body: some View {
        List {
            ForEach(Array(providers.enumerated()), id: \.offset) { index, provider in
                Toggle(provider.0, isOn: Binding(
                    get: { provider.1 },
                    set: { enabled in
                        Kotlin.shared.api.setProviderEnabled(providerName: provider.0, enabled: enabled)
                        providers[index].1 = enabled
                    }
                ))
                .toggleStyle(SwitchToggleStyle(tint: theme.scheme.accent))
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Providers")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let api = Kotlin.shared.api
            let names = (api.providerNames() as? [String]) ?? []
            providers = names.map { ($0, api.isProviderEnabled(providerName: $0)) }
        }
    }
}

/// Port of the Extensions screen: explains how providers work on iOS.
struct ExtensionsInfoView: View {
    @EnvironmentObject var theme: ThemeManager

    var body: some View {
        List {
            Section("Installed providers") {
                ForEach(((Kotlin.shared.api.providerNames() as? [String]) ?? []), id: \.self) { name in
                    HStack {
                        Image(systemName: "puzzlepiece.extension.fill")
                            .foregroundColor(theme.scheme.accent)
                        Text(name).foregroundColor(theme.scheme.textColor)
                        Spacer()
                        Text("Built-in")
                            .font(.system(size: 11))
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                }
            }

            Section("About extensions on iOS") {
                Text("CloudStream extensions (.cs3 files) are Android DEX libraries and cannot be loaded at runtime on iOS — Apple does not allow dynamic code loading.")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
                Text("Instead, providers are written with the exact same MainAPI interface and compiled into the app. Port a provider by adding a Kotlin file implementing MainAPI to the shared module and registering it in registerBuiltinProviders(). See docs/EXTENSIONS.md.")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Extensions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Updates

struct UpdatesSettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @State private var checking = false
    @State private var updateInfo: String?
    @State private var newVersion: String?
    @State private var releaseUrl: String?

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Current version")
                    Spacer()
                    Text("v\(ApiKt.appVersionName())")
                        .foregroundColor(theme.scheme.grayTextColor)
                }

                Button {
                    checkForUpdates()
                } label: {
                    HStack {
                        if checking {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.down")
                        }
                        Text("Check for updates")
                    }
                }
                .disabled(checking)
            }

            if let info = updateInfo {
                Section {
                    Text(info)
                        .font(.system(size: 13))
                        .foregroundColor(theme.scheme.grayTextColor)
                    if let version = newVersion, let url = releaseUrl, let openUrl = URL(string: url) {
                        Button("Download v\(version) from GitHub Releases") {
                            UIApplication.shared.open(openUrl)
                        }
                        .foregroundColor(theme.scheme.accent)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("Updates")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Update available", isPresented: Binding(
            get: { newVersion != nil && updateInfo != nil },
            set: { if !$0 { newVersion = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(updateInfo ?? "")
        }
    }

    private func checkForUpdates() {
        checking = true
        updateInfo = nil
        let urlString = "https://api.github.com/repos/\(ApiKt.appGithubOwner())/\(ApiKt.appGithubRepo())/releases/latest"
        guard let url = URL(string: urlString) else {
            checking = false
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            DispatchQueue.main.async {
                checking = false
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tagName = json["tag_name"] as? String else {
                    updateInfo = "Could not reach GitHub Releases."
                    return
                }
                let cleanTag = tagName.replacingOccurrences(of: "v", with: "")
                let current = ApiKt.appVersionName()
                if cleanTag.compare(current, options: .numeric) == .orderedDescending {
                    newVersion = cleanTag
                    releaseUrl = json["html_url"] as? String
                    updateInfo = "Version v\(cleanTag) is available (current: v\(current))."
                } else {
                    updateInfo = "You are on the latest version (v\(current))."
                }
            }
        }.resume()
    }
}

// MARK: - About

struct AboutView: View {
    @EnvironmentObject var theme: ThemeManager

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("CloudStream for iOS")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(theme.scheme.textColor)
                    Text("Kotlin Multiplatform port of the CloudStream Android app (recloudstream/cloudstream).")
                        .font(.system(size: 13))
                        .foregroundColor(theme.scheme.grayTextColor)
                }
                .padding(.vertical, 4)
            }

            Section("Links") {
                Button("GitHub repository") {
                    if let url = URL(string: "https://github.com/\(ApiKt.appGithubOwner())/\(ApiKt.appGithubRepo())") {
                        UIApplication.shared.open(url)
                    }
                }
                .foregroundColor(theme.scheme.accent)
            }

            Section("Disclaimer") {
                Text("CloudStream does not host or provide any content — it is purely a media browser. All built-in streams are public domain sample videos. Content is supplied by user-installed providers; the developers are not responsible for content accessed through third-party providers.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.scheme.grayTextColor)
            }

            Section("License") {
                Text("Apache License 2.0 — same as the upstream CloudStream project.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.scheme.blackBackground)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
