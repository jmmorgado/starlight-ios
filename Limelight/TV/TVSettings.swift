//
//  TVSettings.swift
//  Starlight (Apple TV)
//
//  Settings, as on iPhone and iPad: your PCs, Streaming, Library (Steam, Game Artwork, trailers, hidden
//  games, iCloud), About and Reset. Stream Settings and Controls are in the Apple TV's Settings app
//  (Settings › Starlight), built from the same settings definition as everywhere else (Core/Settings).
//

import SwiftUI
import UIKit

struct TVSettingsView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var cloud = StarlightCloud.shared
    @AppStorage(TrailerAutoplay.key) private var trailerAutoplay = TrailerAutoplay.platformDefault.rawValue
    @State private var hostMenu: HostItem?
    @State private var confirmReset = false

    private var library: LibraryStore { model.library }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("PCs") {
                    ForEach(library.hosts) { host in
                        Button {
                            hostMenu = host
                        } label: {
                            HStack {
                                Label(host.name, systemImage: "desktopcomputer")
                                Spacer()
                                Text(host.paired ? (host.online ? "Online" : "Offline") : "Not paired")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        library.command("addHost")
                    } label: {
                        Label("Add PC by Address…", systemImage: "plus")
                    }
                }

                Section {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Label("Stream Settings and Controls", systemImage: "slider.horizontal.3")
                            Spacer()
                            Image(systemName: "arrow.up.forward.app")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Streaming")
                } footer: {
                    Text("Opens Starlight in the Apple TV's Settings app. You can also change them during a stream, from the stream menu.")
                }

                Section {
                    NavigationLink {
                        TVSteamSettings()
                    } label: {
                        HStack {
                            Label("Steam", systemImage: "person.crop.circle")
                            Spacer()
                            Text(steam.isConfigured ? (steam.cache?.personaName ?? "Connected") : "Not set up")
                                .foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink {
                        TVArtworkSettings(model: model)
                    } label: {
                        HStack {
                            Label("Game Artwork", systemImage: "photo.on.rectangle.angled")
                            Spacer()
                            Text(library.artworkConfigured ? "SteamGridDB" : "Not set up")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Picker(selection: $trailerAutoplay) {
                        Text("On").tag(TrailerAutoplay.always.rawValue)
                        Text("Off").tag(TrailerAutoplay.off.rawValue)
                    } label: {
                        Label("Autoplay Trailers", systemImage: "play.rectangle")
                    }
                    .pickerStyle(.menu)
                    NavigationLink {
                        TVHiddenGames(model: model)
                    } label: {
                        HStack {
                            Label("Hidden Games", systemImage: "eye.slash")
                            Spacer()
                            Text("\(library.hiddenGames.count)").foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Label("iCloud Sync", systemImage: "icloud")
                        Spacer()
                        Text(cloud.statusText).foregroundStyle(.secondary)
                    }
                    .focusable()
                } header: {
                    Text("Library")
                } footer: {
                    Text("Trailers play with sound on Home and on game pages.")
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(version).foregroundStyle(.secondary)
                    }
                    .focusable()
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
            .navigationTitle("Settings")
        }
        .modifier(TVHostOptions(host: $hostMenu, model: model))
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

/// The Steam account, as on iPhone and iPad (usually already set up there and brought over by iCloud)
private struct TVSteamSettings: View {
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
        List {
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
        .navigationTitle("Steam")
        .confirmationDialog("Disconnect Steam? The API key and the downloaded data are removed from this Apple TV.",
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
        List {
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
        .navigationTitle("Game Artwork")
        .confirmationDialog("Remove the SteamGridDB key from this Apple TV?", isPresented: $confirmRemove,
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
        List {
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
        .navigationTitle("Hidden Games")
    }
}
