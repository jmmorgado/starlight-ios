//
//  TVSettings.swift
//  Starlight (Apple TV)
//
//  Settings, in the same order as on iPhone and iPad: This PC (its server's extras), Controller (with one
//  connected), PCs, Streaming, Connection, While Streaming, Library and About. Stream Settings (Video, Audio,
//  Host) and Controls are separate pages, as on iPhone and in the stream menu, from Core/Settings; options that
//  only make sense on iPhone and iPad (touch, on-screen controls, PiP, external display) aren't here.
//

import SwiftUI
import UIKit
import GameController

struct TVSettingsView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var cloud = StarlightCloud.shared
    @ObservedObject private var pro = ProStore.shared
    @AppStorage(TrailerAutoplay.key) private var trailerAutoplay = TrailerAutoplay.platformDefault.rawValue
    @AppStorage("StarlightAutoWake") private var autoWake = true
    @AppStorage("StarlightQuickSuspendAuto") private var quickSuspendAuto = false
    @State private var hostMenu: HostItem?
    @State private var confirmReset = false
    @State private var featureInfo: ServerFeature?
    @State private var controllerFeatureInfo: ConnectedController.Feature?
    @State private var controller = ConnectedController.current()

    private var library: LibraryStore { model.library }
    private var schema: SettingsSchema { .shared }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        NavigationStack {
            TVSettingsScreen(symbol: "gearshape") {
                TVProSettingsSection()

                TVPCAndControllerSections(library: library, featureInfo: $featureInfo,
                                          controllerFeatureInfo: $controllerFeatureInfo, controller: controller)

                Section("PCs") {
                    ForEach(library.hosts) { host in
                        Button {
                            hostMenu = host
                        } label: {
                            TVValueRow(title: host.name, symbol: "desktopcomputer",
                                       value: host.paired ? (host.online ? "Online" : "Offline") : "Not paired")
                        }
                    }
                    Button {
                        library.command("addHost")
                    } label: {
                        Label("Add PC by Address…", systemImage: "plus")
                    }
                }

                Section("Streaming") {
                    NavigationLink {
                        TVStreamSettingsPage(page: "settings")
                    } label: {
                        Label(schema.page("settings")?.title ?? "Stream Settings", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        TVStreamSettingsPage(page: "controls")
                    } label: {
                        Label(schema.page("controls")?.title ?? "Controls", systemImage: "gamecontroller")
                    }
                }

                Section {
                    Toggle(isOn: $autoWake) {
                        Label("Wake PC Automatically", systemImage: "power")
                    }
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Wakes the PC with Wake-on-LAN as soon as you open Starlight or a game page, so it's ready when you press Play, and when a link starts a game.")
                }

                // Rubylight with Quick Suspend on, as on iPhone
                if library.hosts.contains(where: { $0.paired && $0.features.contains("session.quick_suspend") }) {
                    Section {
                        if pro.isPro {
                            Toggle(isOn: $quickSuspendAuto) {
                                Label("Quick Suspend", systemImage: "pause.circle")
                            }
                        } else {
                            TVProLockedRow(title: "Quick Suspend", symbol: "pause.circle", feature: .rubylight)
                        }
                    } header: {
                        Text("While Streaming")
                    } footer: {
                        Text("Opening the stream menu during a game freezes it on the PC, and going back to the game resumes it.")
                    }
                }

                Section {
                    if pro.isPro {
                        NavigationLink {
                            TVSteamSettings()
                        } label: {
                            TVValueRow(title: "Steam", symbol: "person.crop.circle",
                                       value: steam.isConfigured ? (steam.cache?.personaName ?? "Connected") : "Not set up")
                        }
                        NavigationLink {
                            TVArtworkSettings(model: model)
                        } label: {
                            TVValueRow(title: "Game Artwork", symbol: "photo.on.rectangle.angled",
                                       value: library.artworkConfigured ? "SteamGridDB" : "Not set up")
                        }
                        TVChoiceRow(title: "Autoplay Trailers", symbol: "play.rectangle",
                                    choices: [TVChoice(TrailerAutoplay.always.rawValue, "On"),
                                              TVChoice(TrailerAutoplay.off.rawValue, "Off")],
                                    selection: $trailerAutoplay)
                    } else {
                        TVProLockedRow(title: "Steam", symbol: "person.crop.circle", feature: .steam)
                        TVProLockedRow(title: "Game Artwork", symbol: "photo.on.rectangle.angled", feature: .artwork)
                        TVProLockedRow(title: "Autoplay Trailers", symbol: "play.rectangle", feature: .trailers)
                    }
                    NavigationLink {
                        TVHiddenGames(model: model)
                    } label: {
                        TVValueRow(title: "Hidden Games", symbol: "eye.slash", value: "\(library.hiddenGames.count)")
                    }
                    if pro.isPro {
                        Button {} label: {
                            TVValueRow(title: "iCloud Sync", symbol: "icloud", value: cloud.statusText)
                        }
                    } else {
                        TVProLockedRow(title: "iCloud Sync", symbol: "icloud", feature: .iCloud)
                    }
                } header: {
                    Text("Library")
                } footer: {
                    if pro.isPro { Text("Trailers play with sound on Home and on game pages.") }
                }

                Section {
                    if pro.isPro {
                        Button { pro.ask(nil) } label: {
                            TVValueRow(title: "Starlight Pro", symbol: "star.fill", value: "Unlocked")
                        }
                    }
                    TVProVersionRow(version: version)
                    Button {
                        model.showOnboarding()
                    } label: {
                        Label("Setup Guide", systemImage: "sparkles")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Starlight is based on Moonlight by the Moonlight Game Streaming Project, licensed under the GNU GPL v3.")
                }

                Section {
                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        Label("Reset Starlight…", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text(cloud.status == .on
                         ? "Erases what Starlight keeps on this Apple TV: PCs and pairing, settings and downloaded artwork. What syncs with iCloud (Steam account and keys, pinned and hidden games, recently played and artwork choices) comes back, unless you also erase it from iCloud, which resets it on all your devices. The games on your PC aren't touched."
                         : "Erases everything Starlight keeps on this Apple TV: PCs and pairing, settings, Steam and SteamGridDB keys and artwork. The games on your PC aren't touched.")
                }
            }
        }
        .modifier(TVHostOptions(host: $hostMenu, model: model))
        .alert(item: $featureInfo) { feature in
            Alert(title: Text(feature.title), message: Text(feature.detail), dismissButton: .default(Text("OK")))
        }
        .background(
            Color.clear.alert(item: $controllerFeatureInfo) { feature in
                Alert(title: Text(feature.title), message: Text(feature.detail), dismissButton: .default(Text("OK")))
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in controller = ConnectedController.current() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in controller = ConnectedController.current() }
        .confirmationDialog("Reset Starlight?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button(cloud.status == .on ? "Reset This Apple TV" : "Erase and Reset", role: .destructive) {
                library.command("resetApp")
            }
            if cloud.status == .on {
                Button("Reset This Apple TV and iCloud", role: .destructive) { library.command("resetAppAndCloud") }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(cloud.status == .on
                 ? "This Apple TV: you'll need to pair your PC again; the rest comes back from iCloud.\nThis Apple TV and iCloud: also erases your Steam account and keys, pinned and hidden games, recently played and artwork choices on all your devices."
                 : "You'll need to pair your PC and set up Starlight again.")
        }
    }
}

// MARK: - Native settings pieces (the look of the Apple TV's Settings app)

/// A settings screen like the Apple TV's Settings app: a large symbol on the left, the list on the right
struct TVSettingsScreen<Content: View>: View {
    var symbol: String
    var title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 260, weight: .thin))
                .foregroundStyle(.secondary)
                .frame(width: 600)
                .frame(maxHeight: .infinity)
            List {
                content()
                    // Only the system's focus platter (white when a row is focused), without the row's grey
                    // background showing as an edge around it
                    .listRowBackground(Color.clear)
            }
            .listStyle(.grouped)
            // Room on each side for the focused row, which grows: the system's focus effect isn't cut
            .contentMargins(.horizontal, 40, for: .scrollContent)
            .scrollClipDisabled()
            .frame(width: 1140)
        }
        .navigationTitle(title ?? "")
    }
}

/// A row with a value on the right (and a chevron when it's a link, drawn by the system)
struct TVValueRow: View {
    let title: String
    var symbol: String?
    let value: String

    var body: some View {
        HStack {
            if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct TVChoice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }

    init(_ value: Value, _ title: String) {
        self.value = value
        self.title = title
    }
}

/// A choice, as in the Apple TV's Settings app: the value on the right; opens the list of values
struct TVChoiceRow<Value: Hashable>: View {
    let title: String
    var symbol: String?
    let choices: [TVChoice<Value>]
    @Binding var selection: Value
    var disabled = false

    var body: some View {
        NavigationLink {
            TVChoiceList(title: title, choices: choices, selection: $selection)
        } label: {
            TVValueRow(title: title, symbol: symbol,
                       value: choices.first { $0.value == selection }?.title ?? "")
        }
        .disabled(disabled)
    }
}

private struct TVChoiceList<Value: Hashable>: View {
    let title: String
    let choices: [TVChoice<Value>]
    @Binding var selection: Value
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TVSettingsScreen(symbol: "checklist", title: title) {
            Section {
                ForEach(choices) { choice in
                    Button {
                        selection = choice.value
                        dismiss()
                    } label: {
                        HStack {
                            Text(choice.title)
                            Spacer()
                            if choice.value == selection {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Stream Settings or Controls: the sections and options of the settings definition (Core/Settings), with this
/// Apple TV's values (kept where Settings › Starlight and the stream menu keep them)
struct TVStreamSettingsPage: View {
    /// nil: every section (Stream Settings, as on iPhone); "settings" or "controls": only that page's
    let page: String?
    @State private var settings = TVStreamSettingsStore.load()
    private let options = StreamOptions.device()
    private var schema: SettingsSchema { .shared }

    private var recommended: Int {
        StreamOptions.recommendedBitrate(width: settings.width, height: settings.height, framerate: settings.framerate)
    }

    var body: some View {
        TVSettingsScreen(symbol: page == "controls" ? "gamecontroller" : "slider.horizontal.3",
                         title: schema.page(page ?? "settings")?.title) {
            ForEach(schema.sections(page: page)) { section in
                Section {
                    ForEach(section.items, id: \.self) { key in
                        row(key)
                    }
                } header: {
                    Text(section.title)
                } footer: {
                    if let footer = section.footer { Text(footer) }
                }
            }
        }
        .onChange(of: settings) { _, new in TVStreamSettingsStore.save(new) }
    }

    @ViewBuilder private func row(_ key: SettingKey) -> some View {
        let title = schema.title(key)
        switch key {
        case .resolution:
            TVChoiceRow(title: title,
                        choices: TVStreamSettingsStore.resolutions.map { TVChoice($0.value, $0.title) },
                        selection: Binding(
                            get: { TVStreamSettingsStore.resolutionIndex(width: settings.width, height: settings.height) },
                            set: { index in
                                let size = TVStreamSettingsStore.sizes[index] ?? (1920, 1080)
                                settings.width = size.width
                                settings.height = size.height
                                settings.bitrate = recommended
                            }))
        case .framerate:
            TVChoiceRow(title: title,
                        choices: options.framerates.map { TVChoice($0, schema.label(.framerate, $0) ?? "\($0) FPS") },
                        selection: Binding(get: { settings.framerate },
                                           set: { settings.framerate = $0; settings.bitrate = recommended }))
        case .bitrate:
            TVChoiceRow(title: title,
                        choices: StreamOptions.bitrates(recommended: recommended, keeping: [settings.bitrate]).map {
                            TVChoice($0, $0 == recommended ? StreamOptions.bitrateLabel($0) + " (Recommended)"
                                                           : StreamOptions.bitrateLabel($0))
                        },
                        selection: $settings.bitrate)
        case .codec:
            TVChoiceRow(title: title,
                        choices: options.codecs.map { TVChoice($0, StreamOptions.codecName($0)) },
                        selection: Binding(get: { settings.codec }, set: { codec in
                            settings.codec = codec
                            if !options.hdrAvailable(codec: codec) { settings.hdr = false }
                        }))
        case .hdr:
            Toggle(title, isOn: $settings.hdr)
                .disabled(!options.hdrAvailable(codec: settings.codec))
        case .framePacing: Toggle(title, isOn: $settings.framePacing)
        case .audioChannels:
            TVChoiceRow(title: title,
                        choices: StreamOptions.audioChannels.map { TVChoice($0, StreamOptions.audioName($0)) },
                        selection: $settings.audioConfig)
        case .audioOnPC: Toggle(title, isOn: $settings.audioOnPC)
        case .optimizeGames: Toggle(title, isOn: $settings.optimizeGames)
        case .statsOverlay: Toggle(title, isOn: $settings.statsOverlay)
        case .multiController: Toggle(title, isOn: $settings.multiController)
        case .swapABXY: Toggle(title, isOn: $settings.swapABXY)
        case .btMouse: Toggle(title, isOn: $settings.btMouse)
        case .controllerLayout, .touchMode, .onScreenGamepad, .alwaysShowMenuButton:
            // Touch screen only (not offered on Apple TV)
            EmptyView()
        }
    }
}

/// The Steam account, as on iPhone and iPad (usually already set up there and brought over by iCloud)
struct TVSteamSettings: View {
    @ObservedObject private var steam = SteamManager.shared
    @State private var key = ""
    @State private var profile = ""
    @State private var confirmRemove = false

    private var canConnect: Bool {
        !steam.busy && (steam.hasKey || !key.isEmpty) && (steam.steamID != nil || !profile.isEmpty)
    }

    private var updatedText: String {
        guard let date = steam.cache?.updated else { return "Never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    var body: some View {
        TVSettingsScreen(symbol: "person.crop.circle", title: "Steam") {
            Section {
                SecureField(steam.hasKey ? "New API key (optional)" : "Steam Web API key", text: $key)
                TextField(steam.steamID ?? "SteamID64 or profile name", text: $profile)
                Button {
                    let enteredKey = key
                    let enteredProfile = profile
                    Task {
                        await steam.configure(apiKey: enteredKey, profile: enteredProfile)
                        if steam.errorMessage == nil || steam.cache != nil {
                            key = ""
                            profile = ""
                        }
                    }
                } label: {
                    HStack {
                        Label(steam.isConfigured ? "Save & Test" : "Connect", systemImage: "checkmark.circle")
                        if steam.busy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!canConnect)
            } header: {
                Text("Steam account")
            } footer: {
                Text("Usually set up on your iPhone or iPad and brought here by iCloud. Get a key at steamcommunity.com/dev/apikey; for your SteamID, the name in your profile URL. Your profile's \u{201C}Game details\u{201D} must be Public for playtime and achievements.")
            }

            if let error = steam.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(TV.warn)
                }
            }

            if steam.isConfigured {
                Section("Status") {
                    row("Account", steam.cache?.personaName ?? "—")
                    row("SteamID", steam.steamID ?? "—")
                    row("API key", "…" + steam.keySuffix)
                    row("Games owned", steam.cache.map { "\($0.owned.count)" } ?? "—")
                    row("Played in the last 2 weeks", steam.cache.map { "\($0.recent.count)" } ?? "—")
                    row("Updated", updatedText)
                }
                Section {
                    Button {
                        Task { await steam.refreshNow() }
                    } label: {
                        Label("Refresh Now", systemImage: "arrow.clockwise")
                    }
                    .disabled(steam.busy)
                    Button(role: .destructive) {
                        confirmRemove = true
                    } label: {
                        Label("Disconnect Steam", systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .confirmationDialog("Disconnect Steam? The API key is removed from all your devices and the downloaded data from this Apple TV.",
                            isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { steam.remove() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .focusable()
    }
}

/// SteamGridDB, as on iPhone and iPad
private struct TVArtworkSettings: View {
    @ObservedObject var model: TVModel
    @State private var key = ""
    @State private var confirmRemove = false

    private var library: LibraryStore { model.library }

    var body: some View {
        TVSettingsScreen(symbol: "photo.on.rectangle.angled", title: "Game Artwork") {
            Section {
                SecureField(library.artworkConfigured ? "New API key (optional)" : "SteamGridDB API key", text: $key)
                Button {
                    library.onArtworkCommand?("save", key)
                    key = ""
                } label: {
                    HStack {
                        Label(library.artworkConfigured ? "Download Missing Artwork" : "Save Key & Download",
                              systemImage: "arrow.down.circle")
                        if library.artworkBusy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(library.artworkBusy || (!library.artworkConfigured && key.isEmpty))
            } header: {
                Text("SteamGridDB")
            } footer: {
                Text(library.artworkConfigured
                     ? "Key saved (…\(library.artworkKeySuffix)). New games get artwork automatically."
                     : "Steam games use Steam's own artwork without a key. A steamgriddb.com key fills in what Steam doesn't have and covers games that aren't on Steam. It's usually set up on your iPhone or iPad and brought here by iCloud.")
            }

            Section {
                Button {
                    SteamOnlyArtwork.shared.reset()
                    library.onArtworkCommand?("redownload", "")
                } label: {
                    Label("Re-download All Artwork", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(library.artworkBusy)
                if library.artworkConfigured {
                    Button(role: .destructive) {
                        confirmRemove = true
                    } label: {
                        Label("Remove Key", systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .confirmationDialog("Remove the SteamGridDB key from all your devices?", isPresented: $confirmRemove,
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { library.onArtworkCommand?("remove", "") }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Hidden games on the current PC; Show brings one back
private struct TVHiddenGames: View {
    @ObservedObject var model: TVModel

    var body: some View {
        TVSettingsScreen(symbol: "eye.slash", title: "Hidden Games") {
            Section {
                if model.library.hiddenGames.isEmpty {
                    Text("No hidden games.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.library.hiddenGames) { game in
                    Button {
                        model.library.action("hide", game)
                    } label: {
                        HStack {
                            Text(game.name)
                            Spacer()
                            Text("Show").foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Hidden games don't appear on Home, in the Library or in Search.")
            }
        }
    }
}

// MARK: - This PC and Controller (top of Settings, as on iPhone and iPad)

/// What the chosen PC's server offers, and what the connected controller can do with it
struct TVPCAndControllerSections: View {
    @ObservedObject var library: LibraryStore
    @Binding var featureInfo: ServerFeature?
    @Binding var controllerFeatureInfo: ConnectedController.Feature?
    let controller: ConnectedController?
    @ObservedObject private var pro = ProStore.shared

    private var host: HostItem? {
        guard let host = library.currentHost, host.paired else { return nil }
        return host
    }

    @ViewBuilder var body: some View {
        if let host, !host.server.isEmpty {
            Section {
                Button {} label: {
                    TVValueRow(title: "Server",
                               value: host.serverVersion.isEmpty ? host.server : "\(host.server) \(host.serverVersion)")
                }
                ForEach(ServerFeature.offered(by: host)) { feature in
                    Button { featureInfo = feature } label: {
                        HStack {
                            Label(feature.title, systemImage: feature.symbol)
                                .opacity(feature.note == nil ? 1 : 0.45)
                            Spacer()
                            if let note = feature.note {
                                Text(note).foregroundStyle(.secondary)
                            }
                            Image(systemName: "info.circle")
                        }
                    }
                }
            } header: {
                Text("This PC")
            }
        }
        if let controller {
            Section {
                Button {} label: {
                    TVValueRow(title: controller.name, symbol: "gamecontroller.fill", value: controller.kindName)
                }
                ForEach(controller.features) { feature in
                    let support = ConnectedController.support(feature.id, host: host)
                    Button { controllerFeatureInfo = feature } label: {
                        HStack {
                            Label(feature.title, systemImage: feature.symbol)
                                .opacity(support == .unsupported ? 0.45 : 1)
                            Spacer()
                            if host != nil {
                                switch support {
                                case .supported: EmptyView()
                                case .unsupported: Text("Not supported by this PC").foregroundStyle(.secondary)
                                case .unknown: Text("Confirmed when you stream").foregroundStyle(.secondary)
                                }
                            }
                            Image(systemName: "info.circle")
                        }
                    }
                }
            } header: {
                Text("Controller")
            }
        }
    }
}
