//
//  TVSettings.swift
//  Starlight (Apple TV)
//
//  Settings, in the system's style: Stream and Controllers with the same options and rules as on iPhone and
//  iPad (StreamSettings and StreamOptions in Core; the values stay on this Apple TV), PCs, Steam and
//  artwork, trailers, iCloud and About.
//

import SwiftUI

struct TVSettingsView: View {
    @ObservedObject var model: TVModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        TVStreamSettingsView(model: model)
                    } label: {
                        Label("Stream", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        TVControllerSettingsView(model: model)
                    } label: {
                        Label("Controllers", systemImage: "gamecontroller")
                    }
                }
                Section("PCs") {
                    ForEach(model.library.hosts) { host in
                        NavigationLink {
                            TVPCView(hostId: host.id, model: model)
                        } label: {
                            HStack {
                                Label(host.name, systemImage: "desktopcomputer")
                                Spacer()
                                Text(!host.paired ? "Not paired" : (host.online ? "Online" : "Offline"))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        model.library.command("addHost")
                    } label: {
                        Label("Add PC by Address…", systemImage: "plus")
                    }
                }
                Section {
                    NavigationLink {
                        TVLibrarySettingsView(model: model)
                    } label: {
                        Label("Library", systemImage: "books.vertical")
                    }
                    NavigationLink {
                        TVProfileView(model: model)
                    } label: {
                        Label("iCloud Sync", systemImage: "icloud")
                    }
                }
                Section {
                    NavigationLink {
                        TVAboutView(model: model)
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

/// Reads the settings when it appears and saves every change, like Settings on iPhone and iPad
private final class TVStreamSettingsState: ObservableObject {
    @Published var settings = StreamSettings()
    @Published var options = StreamOptions()
    @Published var resolutions: [StreamResolution] = []
    private var loaded = false
    private weak var library: LibraryStore?

    func load(_ library: LibraryStore) {
        self.library = library
        guard !loaded, let dict = library.settingsProvider?() else { return }
        options = StreamOptions(dict)
        resolutions = StreamResolution.list(from: dict)
        settings = StreamSettings(dict, options: options)
        loaded = true
    }

    func save() {
        guard loaded else { return }
        library?.onSaveSettings?(settings.dictionary(includingOnScreenGamepad: false))
    }
}

struct TVStreamSettingsView: View {
    @ObservedObject var model: TVModel
    @StateObject private var state = TVStreamSettingsState()

    private var resolutionLabel: Binding<String> {
        Binding(
            get: {
                state.resolutions.first { $0.width == state.settings.width && $0.height == state.settings.height }?.label
                    ?? "\(state.settings.width)×\(state.settings.height)"
            },
            set: { label in
                guard let res = state.resolutions.first(where: { $0.label == label }) else { return }
                state.settings.width = res.width
                state.settings.height = res.height
                applyRecommendedBitrate()
            })
    }

    private var bitrates: [Int] {
        let recommended = StreamOptions.recommendedBitrate(width: state.settings.width, height: state.settings.height,
                                                           framerate: state.settings.framerate)
        return StreamOptions.bitrates(recommended: recommended, keeping: [state.settings.bitrate])
    }

    var body: some View {
        List {
            Section("Video") {
                Picker("Resolution", selection: resolutionLabel) {
                    ForEach(state.resolutions, id: \.label) { Text($0.label).tag($0.label) }
                }
                Picker("Frame Rate", selection: $state.settings.framerate) {
                    ForEach(state.options.framerates, id: \.self) { Text("\($0) FPS").tag($0) }
                }
                Picker("Bitrate", selection: $state.settings.bitrate) {
                    ForEach(bitrates, id: \.self) { kbps in
                        Text(bitrateTitle(kbps)).tag(kbps)
                    }
                }
                Picker("Video Codec", selection: $state.settings.codec) {
                    ForEach(state.options.codecs, id: \.self) { Text(StreamOptions.codecName($0)).tag($0) }
                }
                Toggle("HDR", isOn: $state.settings.hdr)
                    .disabled(!state.options.hdrAvailable(codec: state.settings.codec))
                Toggle("Frame Pacing", isOn: $state.settings.framePacing)
            }
            Section("Audio") {
                Picker("Audio Channels", selection: $state.settings.audioConfig) {
                    ForEach(StreamOptions.audioChannels, id: \.self) { Text(StreamOptions.audioName($0)).tag($0) }
                }
                Toggle("Play Audio on PC", isOn: $state.settings.audioOnPC)
            }
            Section {
                Toggle("Optimize Game Settings", isOn: $state.settings.optimizeGames)
                Toggle("Show Statistics", isOn: $state.settings.statsOverlay)
            } footer: {
                Text("These settings stay on this Apple TV. Your iPhone and iPad keep their own.")
            }
        }
        .navigationTitle("Stream")
        .onAppear { state.load(model.library) }
        .onChange(of: state.settings) { _, _ in
            if !state.options.hdrAvailable(codec: state.settings.codec), state.settings.hdr {
                state.settings.hdr = false
            }
            state.save()
        }
        .onChange(of: state.settings.framerate) { _, _ in applyRecommendedBitrate() }
    }

    private func bitrateTitle(_ kbps: Int) -> String {
        let recommended = StreamOptions.recommendedBitrate(width: state.settings.width, height: state.settings.height,
                                                           framerate: state.settings.framerate)
        let label = StreamOptions.bitrateLabel(kbps)
        return kbps == recommended ? "\(label) (Recommended)" : label
    }

    private func applyRecommendedBitrate() {
        state.settings.bitrate = StreamOptions.recommendedBitrate(width: state.settings.width,
                                                                  height: state.settings.height,
                                                                  framerate: state.settings.framerate)
    }
}

struct TVControllerSettingsView: View {
    @ObservedObject var model: TVModel
    @StateObject private var state = TVStreamSettingsState()

    var body: some View {
        List {
            Section {
                Picker("Controller Layout", selection: $state.settings.onscreenControls) {
                    ForEach(StreamOptions.layouts, id: \.self) { Text(StreamOptions.layoutName($0)).tag($0) }
                }
                Toggle("Multi-Controller Mode", isOn: $state.settings.multiController)
                Toggle("Swap A/B and X/Y", isOn: $state.settings.swapABXY)
            } footer: {
                Text("Multi-Controller Mode gives each controller its own player on the PC.")
            }
        }
        .navigationTitle("Controllers")
        .onAppear { state.load(model.library) }
        .onChange(of: state.settings) { _, _ in state.save() }
    }
}

/// Trailers and the Steam and SteamGridDB accounts (both come from iCloud)
struct TVLibrarySettingsView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @AppStorage("StarlightTrailerAutoplay") private var autoplay = "wifi"

    var body: some View {
        List {
            Section {
                Picker("Autoplay Trailers", selection: $autoplay) {
                    Text("Always").tag("always")
                    Text("Wi-Fi Only").tag("wifi")
                    Text("Off").tag("off")
                }
            } footer: {
                Text("Trailers play with sound on the Home carousel.")
            }
            Section {
                HStack {
                    Label("Steam", systemImage: "person.crop.circle")
                    Spacer()
                    Text(steam.cache?.personaName ?? (steam.isConfigured ? "Connected" : "Not set up"))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Label("Game Artwork", systemImage: "photo.on.rectangle")
                    Spacer()
                    Text(model.library.artworkConfigured ? "SteamGridDB" : "Not set up")
                        .foregroundStyle(.secondary)
                }
                Button {
                    model.library.onArtworkCommand?("redownload", "")
                } label: {
                    Label(model.library.artworkBusy ? "Downloading Artwork…" : "Download Artwork Again",
                          systemImage: "arrow.down.circle")
                }
                .disabled(!model.library.artworkConfigured || model.library.artworkBusy)
            } footer: {
                Text("Your Steam account and SteamGridDB key come from your iPhone or iPad through iCloud. Set them up there.")
            }
        }
        .navigationTitle("Library")
    }
}

struct TVAboutView: View {
    @ObservedObject var model: TVModel
    @State private var confirmReset = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(version).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Starlight is based on Moonlight by the Moonlight Game Streaming Project, licensed under the GNU GPL v3.")
            }
            Section {
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Reset Starlight…", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("Erases what Starlight keeps on this Apple TV: PCs and pairing, settings and downloaded artwork. What follows your Apple ID through iCloud comes back, unless you also erase it from iCloud, which resets it on all your devices.")
            }
        }
        .navigationTitle("About")
        .confirmationDialog("Reset Starlight?", isPresented: $confirmReset) {
            Button("Reset This Apple TV", role: .destructive) { model.library.command("resetApp") }
            Button("Reset This Apple TV and iCloud", role: .destructive) { model.library.command("resetAppAndCloud") }
            Button("Cancel", role: .cancel) {}
        }
    }
}
