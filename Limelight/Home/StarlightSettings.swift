//
//  StarlightSettings.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security

// MARK: - Settings tab

struct SettingsTab: View {
    @ObservedObject var model: HomeModel
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var cloud = StarlightCloud.shared
    /// The screen pushed from the root (also set by ✕ on the controller)
    @State private var route: String?
    /// Read by MainFrameViewController when a pinned game, link or Shortcut launches a game
    @AppStorage("StarlightAutoWake") private var autoWake = true
    @State private var confirmReset = false
    @State private var featureInfo: ServerFeature?
    @State private var controllerFeatureInfo: ConnectedController.Feature?
    @State private var controller = ConnectedController.current()
    /// Read by MainFrameViewController on opening the app and a game page
    @AppStorage("StarlightConnectEarly") private var connectEarly = true
    /// "wifi", "always", "off" (HomeTrailerState)
    @AppStorage(HomeTrailerState.autoplayKey) private var trailerAutoplay = "wifi"
    /// Read by StreamFrameViewController when a stream starts
    @AppStorage("StarlightPiPEnabled") private var pipEnabled = false
    @AppStorage("StarlightPiPAuto") private var pipAuto = true
    @AppStorage("StarlightQuickSuspendAuto") private var quickSuspendAuto = false
    /// 0 = Mirror, 1 = Second Screen. Read by StreamFrameViewController and MainFrameViewController
    @AppStorage("StarlightExternalDisplayMode") private var externalMode = 0
    @AppStorage("StarlightExternalMatchResolution") private var externalMatchResolution = true

    /// What isn't obvious from the While Streaming rows, for the options as they're set
    private var whileStreamingFooter: String {
        var lines: [String] = []
        if pipEnabled {
            lines.append("In Picture in Picture you watch the game but can't control it from Starlight.")
        }
        if externalMode == 1 {
            lines.append("Second Screen plays the stream on a connected TV while this device shows the game's art.")
        }
        if let host = model.currentHost, host.paired, host.features.contains("session.quick_suspend") {
            lines.append("Quick Suspend: opening ••• during a game freezes it on the PC, and going back to the game resumes it.")
        }
        return lines.joined(separator: "\n")
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        // Set by the test-build workflow; empty in release builds
        if let label = info?["StarlightBuildLabel"] as? String, !label.isEmpty {
            return "\(short) · \(label)"
        }
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationView {
            ScrollViewReader { proxy in
                List {
                    PCAndControllerSections(model: model, featureInfo: $featureInfo,
                                            controllerFeatureInfo: $controllerFeatureInfo, controller: controller)

                    Section("Streaming") {
                        NavigationLink(tag: "stream", selection: $route) {
                            StreamSettingsView(model: model)
                        } label: {
                            Label("Stream Settings", systemImage: "slider.horizontal.3")
                        }
                        .settingsFocus("set-stream", scope: "settings") { route = "stream" }
                    }

                    Section("PCs") {
                        ForEach(model.hosts) { host in
                            NavigationLink(tag: "pc-\(host.id)", selection: $route) {
                                HostDetailView(model: model, hostId: host.id)
                            } label: {
                                HStack {
                                    Label(host.name, systemImage: "desktopcomputer")
                                    Spacer()
                                    Text(host.paired ? (host.online ? "Online" : "Offline") : "Not paired")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .settingsFocus("set-pc-\(host.id)", scope: "settings") { route = "pc-\(host.id)" }
                        }
                        Button { model.command("addHost") } label: {
                            Label("Add PC by Address…", systemImage: "plus")
                        }
                        .settingsFocus("set-addpc", scope: "settings") { model.command("addHost") }
                    }

                    Section {
                        Toggle(isOn: $autoWake) {
                            Label("Wake PC Automatically", systemImage: "power")
                        }
                        .settingsFocus("set-autowake", scope: "settings", adjust: { autoWake = $0 > 0 }) { autoWake.toggle() }
                        Toggle(isOn: $connectEarly) {
                            Label("Connect Early", systemImage: "bolt.horizontal")
                        }
                        .settingsFocus("set-connectearly", scope: "settings", adjust: { connectEarly = $0 > 0 }) { connectEarly.toggle() }
                    } header: {
                        Text("Connection")
                    } footer: {
                        Text("Wakes the PC with Wake-on-LAN when a shortcut or link starts a game, and as soon as you open Starlight or a game page.")
                    }

                    Section {
                        Toggle(isOn: $pipEnabled) {
                            Label("Picture in Picture", systemImage: "pip")
                        }
                        .settingsFocus("set-pip", scope: "settings", adjust: { pipEnabled = $0 > 0 }) { pipEnabled.toggle() }
                        if pipEnabled {
                            Toggle(isOn: $pipAuto) {
                                Label("Start Automatically", systemImage: "arrow.down.right.and.arrow.up.left")
                            }
                            .settingsFocus("set-pipauto", scope: "settings", adjust: { pipAuto = $0 > 0 }) { pipAuto.toggle() }
                        }
                        Picker(selection: $externalMode) {
                            Text("Mirror").tag(0)
                            Text("Second Screen").tag(1)
                        } label: {
                            Label("External Display", systemImage: "tv")
                        }
                        .settingsFocus("set-external", scope: "settings", adjust: { externalMode = $0 > 0 ? 1 : 0 }) {
                            externalMode = externalMode == 0 ? 1 : 0
                        }
                        if externalMode == 1 {
                            Toggle(isOn: $externalMatchResolution) {
                                Label("Match TV Resolution", systemImage: "rectangle.expand.vertical")
                            }
                            .settingsFocus("set-externalres", scope: "settings", adjust: { externalMatchResolution = $0 > 0 }) { externalMatchResolution.toggle() }
                        }
                        // Rubylight with Quick Suspend on, for the PC chosen on Home
                        if let host = model.currentHost, host.paired, host.features.contains("session.quick_suspend") {
                            Toggle(isOn: $quickSuspendAuto) {
                                Label("Quick Suspend", systemImage: "pause.circle")
                            }
                            .settingsFocus("set-qsauto", scope: "settings", adjust: { quickSuspendAuto = $0 > 0 }) { quickSuspendAuto.toggle() }
                        }
                    } header: {
                        Text("While Streaming")
                    } footer: {
                        if !whileStreamingFooter.isEmpty {
                            Text(whileStreamingFooter)
                        }
                    }

                    Section {
                        NavigationLink(tag: "steam", selection: $route) {
                            SteamSettingsView()
                        } label: {
                            SteamSettingsRow()
                        }
                        .settingsFocus("set-steam", scope: "settings") { route = "steam" }
                        NavigationLink(tag: "artwork", selection: $route) {
                            ArtworkSettingsView(model: model)
                        } label: {
                            HStack {
                                Label("Game Artwork", systemImage: "photo.on.rectangle.angled")
                                Spacer()
                                Text(model.artworkConfigured ? "SteamGridDB" : "Not set up")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .settingsFocus("set-artwork", scope: "settings") { route = "artwork" }
                        Picker(selection: $trailerAutoplay) {
                            Text("Always").tag("always")
                            Text("Wi-Fi Only").tag("wifi")
                            Text("Off").tag("off")
                        } label: {
                            Label("Autoplay Trailers", systemImage: "play.rectangle")
                        }
                        .settingsFocus("set-trailers", scope: "settings", adjust: { delta in
                            let options = ["always", "wifi", "off"]
                            let i = options.firstIndex(of: trailerAutoplay) ?? 1
                            trailerAutoplay = options[min(max(i + delta, 0), options.count - 1)]
                        }) {
                            let options = ["always", "wifi", "off"]
                            let i = options.firstIndex(of: trailerAutoplay) ?? 1
                            trailerAutoplay = options[(i + 1) % options.count]
                        }
                        NavigationLink(tag: "hidden", selection: $route) {
                            HiddenGamesView(model: model)
                        } label: {
                            HStack {
                                Label("Hidden Games", systemImage: "eye.slash")
                                Spacer()
                                Text("\(model.hiddenGames.count)").foregroundStyle(.secondary)
                            }
                        }
                        .settingsFocus("set-hidden", scope: "settings") { route = "hidden" }
                        HStack {
                            Label("iCloud Sync", systemImage: "icloud")
                            Spacer()
                            Text(cloud.statusText).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    } header: {
                        Text("Library")
                    } footer: {
                        Text("Trailers play muted on the Home carousel; Wi-Fi Only skips them on cellular data.")
                    }

                    Section {
                        Button { model.showOnboarding() } label: {
                            Label("Setup Guide", systemImage: "sparkles")
                        }
                        .settingsFocus("set-onboarding", scope: "settings") { model.showOnboarding() }
                        HStack {
                            Text("Version")
                            Spacer()
                            Text(version).foregroundStyle(.secondary)
                        }
                        Text("Starlight is based on Moonlight by the Moonlight Game Streaming Project, licensed under the GNU GPL v3.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("About")
                    }

                    Section {
                        Button(role: .destructive) { confirmReset = true } label: {
                            Label("Reset Starlight…", systemImage: "arrow.counterclockwise")
                                .foregroundStyle(.red)
                        }
                        .settingsFocus("set-reset", scope: "settings") { confirmReset = true }
                    } footer: {
                        Text(cloud.status == .on
                             ? "Erases what Starlight keeps on this device: PCs and pairing, settings and downloaded artwork. What syncs with iCloud (Steam account and keys, pinned and hidden games, recently played and artwork choices) comes back, unless you also erase it from iCloud, which resets it on all your devices. The games on your PC aren't touched. Starlight closes afterwards; open it again to set it up."
                             : "Erases everything Starlight keeps on this device: PCs and pairing, settings, Steam and SteamGridDB keys and artwork. The games on your PC aren't touched. Starlight closes afterwards; open it again to set it up.")
                    }
                    .confirmationDialog("Reset Starlight?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button(cloud.status == .on ? "Reset This Device" : "Erase and Reset", role: .destructive) {
                            model.command("resetApp")
                        }
                        if cloud.status == .on {
                            Button("Reset This Device and iCloud", role: .destructive) { model.command("resetAppAndCloud") }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(cloud.status == .on
                             ? "This device: you'll need to pair your PC again; the rest comes back from iCloud.\nThis Device and iCloud: also erases your Steam account and keys, pinned and hidden games, recently played and artwork choices on all your devices."
                             : "You'll need to pair your PC again and paste your keys again.")
                    }
                }
                .modifier(FocusScrollFollower(proxy: proxy))
                .modifier(TabBarAutoHideScroll())
                .modifier(TopEdgeEffect())
            }
            .modifier(FadingTabTitle(title: "Settings"))
            .starlightToolbar(model)
            .modifier(TabBarAutoHideVisibility())
            .background(
                Color.clear.alert(item: $featureInfo) { feature in
                    Alert(title: Text(feature.title), message: Text(feature.detail), dismissButton: .default(Text("OK")))
                }
            )
            .background(
                Color.clear.alert(item: $controllerFeatureInfo) { feature in
                    Alert(title: Text(feature.title), message: Text(feature.detail), dismissButton: .default(Text("OK")))
                }
            )
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in controller = ConnectedController.current() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in controller = ConnectedController.current() }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Hidden games

struct HiddenGamesView: View {
    @ObservedObject var model: HomeModel
    @Environment(\.dismiss) private var dismiss
    private let scope = "settings-hidden"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    if model.hiddenGames.isEmpty {
                        Text("No hidden games.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.hiddenGames) { game in
                        HStack(spacing: 12) {
                            ArtworkImage(path: game.gridPath, fallbackText: game.name)
                                .frame(width: 40, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text(game.name)
                                .lineLimit(2)
                            Spacer()
                            Button("Show") { model.action("hide", game) }
                                .buttonStyle(.bordered)
                        }
                        .settingsFocus("hidden-\(game.id)", scope: scope) { model.action("hide", game) }
                    }
                } footer: {
                    Text("Hidden games don't appear on Home, in the Library or in Search. Tap Show (or press ✕) to bring one back.\(model.currentHost.map { " Showing games on \($0.name)." } ?? "")")
                }
            }
            .modifier(FocusScrollFollower(proxy: proxy))
        }
        .navigationTitle("Hidden Games")
        .settingsScreen(scope, dismiss: dismiss)
    }
}

// MARK: - PC detail

struct HostDetailView: View {
    @ObservedObject var model: HomeModel
    let hostId: String
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false
    /// Controller: Remove PC needs a second ✕ (dialogs can't be driven by a controller)
    @State private var removeArmed = false
    @ObservedObject private var focus = GameFocus.shared

    private var host: HostItem? { model.hosts.first { $0.id == hostId } }
    private let scope = "settings-pc"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let host = host {
                    Section {
                        HStack {
                            Text("Status")
                            Spacer()
                            Text(host.paired ? (host.online ? "Online" : "Offline") : "Not paired")
                                .foregroundStyle(.secondary)
                        }
                        if !host.address.isEmpty {
                            HStack {
                                Text("Address")
                                Spacer()
                                Text(host.address).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section {
                        if !host.paired {
                            Button { model.hostAction("pair", host) } label: {
                                Label("Pair", systemImage: "link")
                            }
                            .settingsFocus("pc-pair", scope: scope) { model.hostAction("pair", host) }
                        } else {
                            if host.id != model.selectedHost {
                                Button { model.onSelectHost?(host.id) } label: {
                                    Label("Use This PC", systemImage: "checkmark.circle")
                                }
                                .settingsFocus("pc-use", scope: scope) { model.onSelectHost?(host.id) }
                            }
                            ProgressActionButton(title: "Refresh Games", symbol: "arrow.clockwise",
                                                 busy: host.refreshing, failed: host.refreshFailed,
                                                 focusID: "pc-refresh", scope: scope) {
                                model.hostAction("refresh", host)
                            }
                        }
                        if !host.online {
                            Button { model.hostAction("wake", host) } label: {
                                Label("Wake PC", systemImage: "power")
                            }
                            .settingsFocus("pc-wake", scope: scope) { model.hostAction("wake", host) }
                        }
                        Button { model.hostAction("testNetwork", host) } label: {
                            Label("Test Network", systemImage: "network")
                        }
                        .settingsFocus("pc-test", scope: scope) { model.hostAction("testNetwork", host) }
                    }

                    Section {
                        Button(role: .destructive) { confirmRemove = true } label: {
                            Label(removeArmed ? "Press again to remove \(host.name)" : "Remove PC", systemImage: "trash")
                        }
                        .settingsFocus("pc-remove", scope: scope) {
                            if removeArmed {
                                model.hostAction("remove", host)
                            } else {
                                removeArmed = true
                            }
                        }
                    }
                } else {
                    Text("This PC was removed.")
                        .foregroundStyle(.secondary)
                }
            }
            .modifier(FocusScrollFollower(proxy: proxy))
        }
        .navigationTitle(host?.name ?? "PC")
        .settingsScreen(scope, dismiss: dismiss)
        .onChange(of: focus.focusedID) { id in
            if id != "pc-remove" { removeArmed = false }
        }
        .confirmationDialog("Remove \(host?.name ?? "this PC")?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove PC", role: .destructive) {
                if let host = host { model.hostAction("remove", host) }
            }
        } message: {
            Text("You'll need to pair again to stream from it.")
        }
    }
}

// MARK: - Artwork settings

struct ArtworkSettingsView: View {
    @ObservedObject var model: HomeModel
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var confirmRemove = false
    @State private var removeArmed = false
    @FocusState private var keyFocused: Bool
    @ObservedObject private var focus = GameFocus.shared
    private let scope = "settings-artwork"

    private func saveKey() {
        model.onArtworkCommand?("save", key)
        key = ""
    }

    private func redownload() {
        SteamOnlyArtwork.shared.reset()
        model.onArtworkCommand?("redownload", "")
    }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    SecureField(model.artworkConfigured ? "New API key (optional)" : "SteamGridDB API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($keyFocused)
                        .settingsFocus("art-key", scope: scope) { keyFocused = true }
                    ProgressActionButton(title: model.artworkConfigured ? "Download Missing Artwork" : "Save Key & Download",
                                         symbol: "arrow.down.circle",
                                         busy: model.artworkBusy, failed: model.artworkFailed,
                                         enabled: model.artworkConfigured || !key.isEmpty,
                                         focusID: "art-save", scope: scope, action: saveKey)
                } header: {
                    Text("SteamGridDB")
                } footer: {
                    Text(model.artworkConfigured
                         ? "Key saved (…\(model.artworkKeySuffix)). New games get artwork automatically."
                         : "Steam games use Steam's own artwork without a key. A steamgriddb.com key fills in what Steam doesn't have, covers games that aren't on Steam and enables Edit Artwork. Sign in there, open Preferences → API, generate a key and paste it here. It's stored only in this device's Keychain.")
                }

                Section {
                    ProgressActionButton(title: "Re-download All Artwork", symbol: "arrow.triangle.2.circlepath",
                                         busy: model.artworkBusy, failed: model.artworkFailed,
                                         focusID: "art-redownload", scope: scope, action: redownload)
                } footer: {
                    Text("For each image: your choice in Edit Artwork, then Steam's artwork, then SteamGridDB (by Steam appid, or by name for games that aren't on Steam).")
                }

                if model.artworkConfigured {
                    Section {
                        Button(role: .destructive) { confirmRemove = true } label: {
                            Label(removeArmed ? "Press again to remove" : "Remove Key & Artwork", systemImage: "trash")
                        }
                        .settingsFocus("art-remove", scope: scope) {
                            if removeArmed {
                                SteamOnlyArtwork.shared.reset()
                                model.onArtworkCommand?("remove", "")
                                removeArmed = false
                            } else {
                                removeArmed = true
                            }
                        }
                    }
                }
            }
            .modifier(FocusScrollFollower(proxy: proxy))
        }
        .navigationTitle("Game Artwork")
        .onChange(of: keyFocused) { focus.textEditing = $0 }
        .settingsScreen(scope, dismiss: dismiss)
        .onChange(of: focus.focusedID) { id in
            if id != "art-remove" { removeArmed = false }
        }
        .confirmationDialog("Remove the SteamGridDB key and downloaded artwork?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                SteamOnlyArtwork.shared.reset()
                model.onArtworkCommand?("remove", "")
            }
        }
    }
}

// MARK: - Stream settings

extension View {
    /// A choice this device can't use: shown greyed out where iOS can (iOS 17), never picked
    @ViewBuilder func unavailable(_ flag: Bool) -> some View {
        if #available(iOS 17.0, *) {
            selectionDisabled(flag)
        } else {
            self
        }
    }
}

/// Moonlight's recommended bitrate (from Moonlight Qt): a factor per resolution (interpolated between the
/// table's rows), times the frame rate over 30 (not linear above 60 fps), at most 100 Mbps. In kbps.
enum StreamBitrate {
    private static let table: [(pixels: Int, factor: Double)] = [
        (640 * 360, 1), (854 * 480, 2), (1280 * 720, 5), (1920 * 1080, 10), (2560 * 1440, 20), (3840 * 2160, 40),
    ]

    static func recommended(width: Int, height: Int, fps: Int) -> Int {
        let frameRateFactor = (fps <= 60 ? Double(fps) : (Double(fps) / 60).squareRoot() * 60) / 30
        let pixels = width * height
        var resolutionFactor = table.last!.factor
        for (i, row) in table.enumerated() where pixels <= row.pixels {
            if pixels == row.pixels || i == 0 {
                resolutionFactor = row.factor
            } else {
                let previous = table[i - 1]
                resolutionFactor = Double(pixels - previous.pixels) / Double(row.pixels - previous.pixels)
                    * (row.factor - previous.factor) + previous.factor
            }
            break
        }
        return min(Int((resolutionFactor * frameRateFactor).rounded()) * 1000, 100_000)
    }

    /// The bitrates to choose from: 5 Mbps, then 10 to 300 in steps of 10, plus the recommended one and any
    /// other value in use. In kbps.
    static func options(recommended: Int, keeping others: [Int] = []) -> [Int] {
        let steps = [5000] + Array(stride(from: 10_000, through: 300_000, by: 10_000))
        return Array(Set(steps + [recommended] + others.filter { $0 > 0 })).sorted()
    }
}

/// The stream options and their rules, in one place for Settings and the stream menu: what can be chosen,
/// what it's called, and what this device supports.
struct StreamOptions: Equatable {
    /// Highest frame rate the screen shows, and what the device decodes in hardware / shows (read from the settings)
    var maxFramerate = 60
    var hevcSupported = true
    var av1Supported = true
    var hdrSupported = true

    init() {}

    /// Reads the device's capabilities from the settings dictionary (maxFramerate, hevcSupported, av1Supported,
    /// hdrSupported)
    init(_ settings: [String: Any]) {
        maxFramerate = (settings["maxFramerate"] as? NSNumber)?.intValue ?? 60
        hevcSupported = (settings["hevcSupported"] as? NSNumber)?.boolValue ?? true
        av1Supported = (settings["av1Supported"] as? NSNumber)?.boolValue ?? true
        hdrSupported = (settings["hdrSupported"] as? NSNumber)?.boolValue ?? true
    }

    // MARK: Frame rate

    static let allFramerates = [30, 60, 120]
    /// 120 FPS only on a screen that goes above 60 Hz
    var framerates: [Int] { Self.allFramerates.filter { $0 <= max(maxFramerate, 60) } }
    func supports(framerate: Int) -> Bool { framerates.contains(framerate) }
    /// A frame rate this screen can't show becomes the fastest it can
    func valid(framerate: Int) -> Int { supports(framerate: framerate) ? framerate : (framerates.last ?? 60) }

    // MARK: Video codec (0 Automatic, 1 H.264, 2 HEVC, 3 AV1)

    static let allCodecs = [0, 1, 2, 3]
    static func codecName(_ codec: Int) -> String {
        ["Automatic", "H.264", "HEVC", "AV1"][min(max(codec, 0), 3)]
    }
    /// Automatic and H.264 always; HEVC and AV1 when decoded in hardware
    var codecs: [Int] { [0, 1] + (hevcSupported ? [2] : []) + (av1Supported ? [3] : []) }
    func supports(codec: Int) -> Bool { codecs.contains(codec) }
    /// A codec this device can't decode becomes Automatic
    func valid(codec: Int) -> Int { supports(codec: codec) ? codec : 0 }

    // MARK: HDR

    /// HDR needs a device that shows it and a codec other than H.264 (it streams in 10-bit HEVC or AV1)
    func hdrAvailable(codec: Int) -> Bool { hdrSupported && codec != 1 }
    func valid(hdr: Bool, codec: Int) -> Bool { hdr && hdrAvailable(codec: codec) }

    // MARK: Bitrate (kbps)

    static func recommendedBitrate(width: Int, height: Int, framerate: Int) -> Int {
        StreamBitrate.recommended(width: width, height: height, fps: framerate)
    }
    static func bitrates(recommended: Int, keeping others: [Int] = []) -> [Int] {
        StreamBitrate.options(recommended: recommended, keeping: others)
    }
    static func bitrateLabel(_ kbps: Int) -> String { String(format: "%g Mbps", Double(kbps) / 1000) }

    // MARK: Audio channels

    static let audioChannels = [2, 6, 8]
    static func audioName(_ channels: Int) -> String {
        [2: "Stereo", 6: "5.1 Surround", 8: "7.1 Surround"][channels] ?? "Stereo"
    }
    static func valid(audioChannels channels: Int) -> Int { audioChannels.contains(channels) ? channels : 2 }

    // MARK: Controller Layout (1 Xbox, 2 DualSense, 3 Nintendo Switch)

    static let layouts = [1, 2, 3]
    static func layoutName(_ layout: Int) -> String {
        [1: "Xbox", 2: "DualSense", 3: "Nintendo Switch"][layout] ?? "Xbox"
    }
    static func valid(layout: Int) -> Int { layouts.contains(layout) ? layout : 1 }
}

/// Mirrors Moonlight's stream settings. Keys exchanged with Objective-C:
/// width, height, framerate, bitrate (kbps), onscreenControls (Controller Layout, 1-3), onScreenGamepad,
/// codec (0 auto, 1 H.264, 2 HEVC, 3 AV1),
/// absoluteTouch, optimizeGames, multiController, swapABXY, audioOnPC, hdr, framePacing, btMouse, statsOverlay,
/// plus read-only resolutions ([{label, width, height}]) and maxFramerate.
struct StreamSettingsView: View {
    @ObservedObject var model: HomeModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var customField: Int?
    private let scope = "settings-stream"

    /// Next / previous value in a list (wraps around for ✕)
    private func step<T: Equatable>(_ value: inout T, in options: [T], by delta: Int, wrap: Bool = false) {
        guard let index = options.firstIndex(of: value) else { value = options.first ?? value; return }
        var next = index + delta
        if wrap { next = (next + options.count) % options.count }
        next = min(max(next, 0), options.count - 1)
        value = options[next]
    }

    private var framerates: [Int] { options.framerates }

    @State private var loaded = false
    @State private var resolutions: [ResolutionOption] = []
    @State private var resolutionIndex = 0
    @State private var customWidth = ""
    @State private var customHeight = ""
    @State private var framerate = 60
    /// What this screen and device support (frame rate, codecs, HDR)
    @State private var options = StreamOptions()
    @State private var bitrateMbps: Double = 20
    /// The bitrate as loaded, kept in the slider's choices even when it isn't one of the steps
    @State private var loadedBitrate = 0
    @State private var onscreenControls = 1
    @State private var onScreenGamepad = true
    /// On-Screen Gamepad turned on or off here (sent with the next save, then it counts as the last change)
    @State private var gamepadEdited = false
    @State private var codec = 0
    @State private var absoluteTouch = false
    @State private var optimizeGames = true
    @State private var multiController = true
    @State private var swapABXY = false
    @State private var audioOnPC = false
    /// Audio channels: 2 Stereo, 6 5.1 Surround, 8 7.1 Surround
    @State private var audioConfig = 2
    @AppStorage("StarlightAlwaysShowMenuButton") private var alwaysShowMenuButton = false
    @State private var hdr = false
    @State private var framePacing = false
    @State private var btMouse = false
    @State private var statsOverlay = false
    /// Per-PC settings: "" = the settings every PC shares; a PC's uuid = that PC
    @State private var selectedHost = ""
    @State private var hostOwn = false

    private var pairedHosts: [HostItem] { model.hosts.filter(\.paired) }
    private var selectedHostItem: HostItem? { pairedHosts.first { $0.id == selectedHost } }
    /// The Video and Host sections show for every PC, or for a PC with its own settings
    private var showsStreamValues: Bool { selectedHost.isEmpty || hostOwn }

    struct ResolutionOption: Hashable {
        let label: String
        let width: Int
        let height: Int
    }

    private var customIndex: Int { resolutions.count }

    /// The chosen stream size (nil while a custom size is incomplete)
    private var chosenSize: (width: Int, height: Int)? {
        if resolutionIndex < resolutions.count {
            return (resolutions[resolutionIndex].width, resolutions[resolutionIndex].height)
        }
        if let w = Int(customWidth), let h = Int(customHeight), w >= 256, h >= 256 {
            return (w, h)
        }
        return nil
    }

    private var recommendedBitrate: Int? {
        chosenSize.map { StreamOptions.recommendedBitrate(width: $0.width, height: $0.height, framerate: framerate) }
    }

    private var bitrateOptions: [Int] {
        StreamOptions.bitrates(recommended: recommendedBitrate ?? 20_000, keeping: [loadedBitrate])
    }

    /// The slider moves through the bitrate choices (5, 10, 20 … 300 Mbps and the recommended one)
    private var bitrateIndex: Binding<Double> {
        Binding(get: {
            let options = bitrateOptions
            let current = Int(bitrateMbps * 1000)
            return Double(options.firstIndex(of: current) ?? options.firstIndex { $0 >= current } ?? options.count - 1)
        }, set: { index in
            let options = bitrateOptions
            bitrateMbps = Double(options[min(max(Int(index.rounded()), 0), options.count - 1)]) / 1000
        })
    }

    private var codecs: [Int] { options.codecs }
    private var hdrAvailable: Bool { options.hdrAvailable(codec: codec) }

    /// A new resolution or frame rate: the bitrate goes to the recommended one (a bitrate set by hand stays until then)
    private func applyRecommendedBitrate() {
        guard loaded, let recommended = recommendedBitrate else { return }
        bitrateMbps = Double(recommended) / 1000
    }

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            if !pairedHosts.isEmpty {
                Section {
                    Picker("Settings For", selection: $selectedHost) {
                        Text("All PCs").tag("")
                        ForEach(pairedHosts) { host in
                            Text(host.name).tag(host.id)
                        }
                    }
                    .settingsFocus("st-host", scope: scope, adjust: { delta in
                        let ids = [""] + pairedHosts.map(\.id)
                        step(&selectedHost, in: ids, by: delta)
                    }) {
                        let ids = [""] + pairedHosts.map(\.id)
                        step(&selectedHost, in: ids, by: 1, wrap: true)
                    }
                    if selectedHost != "" {
                        switchRow("Own Settings for This PC", $hostOwn, id: "st-hostown")
                    }
                } footer: {
                    if selectedHost.isEmpty {
                        Text("A PC can have its own resolution, frame rate, bitrate and video settings. Choose it above.")
                    } else if hostOwn {
                        Text("Video and Host settings below apply only to this PC. Controls and the statistics overlay are the same for every PC.")
                    } else {
                        Text("This PC uses the settings for All PCs.")
                    }
                }
            }


            if showsStreamValues {
            Section("Video") {
                Picker("Resolution", selection: $resolutionIndex) {
                    ForEach(Array(resolutions.enumerated()), id: \.offset) { index, res in
                        Text("\(res.label) · \(res.width)×\(res.height)").tag(index)
                    }
                    Text("Custom").tag(customIndex)
                }
                .settingsFocus("st-res", scope: scope, adjust: { step(&resolutionIndex, in: Array(0...customIndex), by: $0) }) {
                    step(&resolutionIndex, in: Array(0...customIndex), by: 1, wrap: true)
                }
                if resolutionIndex == customIndex {
                    HStack {
                        TextField("Width", text: $customWidth).keyboardType(.numberPad)
                            .focused($customField, equals: 0)
                        Text("×").foregroundStyle(.secondary)
                        TextField("Height", text: $customHeight).keyboardType(.numberPad)
                            .focused($customField, equals: 1)
                    }
                    .settingsFocus("st-custom", scope: scope) { customField = 0 }
                }
                Picker("Frame Rate", selection: $framerate) {
                    ForEach(StreamOptions.allFramerates, id: \.self) { fps in
                        Text("\(fps) FPS").tag(fps).unavailable(!options.supports(framerate: fps))
                    }
                }
                .pickerStyle(.segmented)
                .settingsFocus("st-fps", scope: scope, adjust: { step(&framerate, in: framerates, by: $0) }) {
                    step(&framerate, in: framerates, by: 1, wrap: true)
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Bitrate")
                        Spacer()
                        Text(String(format: "%.1f Mbps", bitrateMbps)).foregroundStyle(.secondary)
                    }
                    Slider(value: bitrateIndex, in: 0...Double(max(bitrateOptions.count - 1, 1)), step: 1)
                    if let recommended = recommendedBitrate {
                        Text(String(format: "Recommended: %g Mbps", Double(recommended) / 1000))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .settingsFocus("st-bitrate", scope: scope, adjust: { delta in
                    let options = bitrateOptions
                    let index = options.firstIndex(of: Int(bitrateMbps * 1000)) ?? 0
                    bitrateMbps = Double(options[min(max(index + delta, 0), options.count - 1)]) / 1000
                }) {}
                Picker("Video Codec", selection: $codec) {
                    ForEach(StreamOptions.allCodecs, id: \.self) { c in
                        Text(StreamOptions.codecName(c)).tag(c).unavailable(!options.supports(codec: c))
                    }
                }
                .settingsFocus("st-codec", scope: scope, adjust: { step(&codec, in: codecs, by: $0) }) {
                    step(&codec, in: codecs, by: 1, wrap: true)
                }
                if hdrAvailable {
                    switchRow("HDR", $hdr, id: "st-hdr")
                } else {
                    // Greyed out and off: the device can't show HDR, or H.264 is chosen
                    Toggle("HDR", isOn: .constant(false))
                        .disabled(true)
                        .settingsFocus("st-hdr", scope: scope, adjust: { _ in }) {}
                }
                switchRow("Smoothest Video (frame pacing)", $framePacing, id: "st-pacing")
            }

            }

            if selectedHost.isEmpty {
            Section {
                Picker("Touch Mode", selection: $absoluteTouch) {
                    Text("Touchpad").tag(false)
                    Text("Touchscreen").tag(true)
                }
                .pickerStyle(.segmented)
                .settingsFocus("st-touch", scope: scope, adjust: { absoluteTouch = $0 > 0 }) { absoluteTouch.toggle() }
                Picker("Controller Layout", selection: $onscreenControls) {
                    ForEach(StreamOptions.layouts, id: \.self) { Text(StreamOptions.layoutName($0)).tag($0) }
                }
                .settingsFocus("st-osc", scope: scope, adjust: { step(&onscreenControls, in: StreamOptions.layouts, by: $0) }) {
                    step(&onscreenControls, in: StreamOptions.layouts, by: 1, wrap: true)
                }
                switchRow("On-Screen Gamepad", Binding(get: { onScreenGamepad }, set: { on in
                    onScreenGamepad = on
                    gamepadEdited = true
                    save()
                }), id: "st-gamepad")
                switchRow("Multi-Controller Mode", $multiController, id: "st-multi")
                switchRow("Swap A/B and X/Y Buttons", $swapABXY, id: "st-swap")
                switchRow("Bluetooth Mouse Support", $btMouse, id: "st-mouse")
                switchRow("Always Show Menu Button", $alwaysShowMenuButton, id: "st-menubutton")
            } header: {
                Text("Controls")
            } footer: {
                Text("Controller Layout follows the last controller you connected, or your choice here, whichever came last. On-Screen Gamepad turns off when a controller, keyboard or mouse connects, and back on when they're all disconnected (in Touchscreen mode it stays off); turned on or off here, it stays so until something is connected or disconnected. Its ••• opens the stream menu; Always Show Menu Button keeps the ••• at the top centre without it. Otherwise, hold the top centre of the screen.")
            }
            }

            if showsStreamValues {
            Section {
                Picker("Audio Channels", selection: $audioConfig) {
                    ForEach(StreamOptions.audioChannels, id: \.self) { Text(StreamOptions.audioName($0)).tag($0) }
                }
                .settingsFocus("st-channels", scope: scope, adjust: { step(&audioConfig, in: StreamOptions.audioChannels, by: $0) }) {
                    step(&audioConfig, in: StreamOptions.audioChannels, by: 1, wrap: true)
                }
                switchRow("Play Audio on PC", $audioOnPC, id: "st-audio")
            } header: {
                Text("Audio")
            } footer: {
                Text("Surround needs a sound output with that many channels, like a TV or receiver over HDMI. Otherwise it plays in stereo.")
            }

            Section("Host") {
                switchRow("Optimize Game Settings", $optimizeGames, id: "st-optimize")
                if selectedHost.isEmpty {
                    switchRow("Statistics Overlay", $statsOverlay, id: "st-stats")
                }
            }
            }
        }
        .modifier(FocusScrollFollower(proxy: proxy))
        }
        .navigationTitle("Stream Settings")
        .onChange(of: customField) { GameFocus.shared.textEditing = $0 != nil }
        .settingsScreen(scope, dismiss: dismiss)
        .onAppear { load() }
        .onChange(of: selectedHost) { _ in
            loaded = false
            load(force: true)
        }
        .onChange(of: hostOwn) { own in
            guard loaded, !selectedHost.isEmpty else { return }
            loaded = false
            _ = model.hostSettingsRequest?(own ? "own" : "shared", selectedHost, nil)
            load(force: true)
        }
        .onDisappear(perform: save)
        .onChange(of: resolutionIndex) { _ in
            applyRecommendedBitrate()
            save()
        }
        .onChange(of: customWidth) { _ in applyRecommendedBitrate() }
        .onChange(of: customHeight) { _ in applyRecommendedBitrate() }
        .onChange(of: framerate) { fps in
            if !options.supports(framerate: fps) {
                // Greyed out (picked where iOS can't grey a choice): back to the fastest this screen shows
                framerate = options.valid(framerate: fps)
                return
            }
            applyRecommendedBitrate()
            save()
        }
        .onChange(of: codec) { newCodec in
            if !options.supports(codec: newCodec) {
                codec = options.valid(codec: newCodec)
                return
            }
            if !hdrAvailable { hdr = false }
            save()
        }
        .onChange(of: hdr) { _ in save() }
        .onChange(of: framePacing) { _ in save() }
        .onChange(of: absoluteTouch) { touchscreen in
            // On-Screen Gamepad follows the touch mode, as it does when something connects
            onScreenGamepad = !touchscreen && Self.noControllerKeyboardOrMouse
            save()
        }
        .onChange(of: onscreenControls) { _ in save() }
        .onChange(of: multiController) { _ in save() }
        .onChange(of: swapABXY) { _ in save() }
        .onChange(of: btMouse) { _ in save() }
        .onChange(of: optimizeGames) { _ in save() }
        .onChange(of: audioOnPC) { _ in save() }
        .onChange(of: audioConfig) { _ in save() }
        .onChange(of: statsOverlay) { _ in save() }
    }

    /// Nothing that turns the on-screen gamepad off is connected (a controller, keyboard or mouse)
    private static var noControllerKeyboardOrMouse: Bool {
        !GCController.controllers().contains { $0.extendedGamepad != nil } && GCMouse.mice().isEmpty && GCKeyboard.coalesced == nil
    }

    /// A switch row: ✕ flips it, ← off, → on
    private func switchRow(_ title: String, _ value: Binding<Bool>, id: String) -> some View {
        Toggle(title, isOn: value)
            .settingsFocus(id, scope: scope, adjust: { value.wrappedValue = $0 > 0 }) { value.wrappedValue.toggle() }
    }

    private func load(force: Bool = false) {
        guard !loaded || force else { return }
        let fetched: [String: Any]?
        if selectedHost.isEmpty {
            fetched = model.settingsProvider?()
        } else {
            fetched = model.hostSettingsRequest?("get", selectedHost, nil)
        }
        guard let settings = fetched else { return }
        hostOwn = !selectedHost.isEmpty && ((settings["hostOwnSettings"] as? NSNumber)?.boolValue ?? false)
        let list = (settings["resolutions"] as? [[String: Any]] ?? []).compactMap { dict -> ResolutionOption? in
            guard let label = dict["label"] as? String,
                  let w = (dict["width"] as? NSNumber)?.intValue,
                  let h = (dict["height"] as? NSNumber)?.intValue else { return nil }
            return ResolutionOption(label: label, width: w, height: h)
        }
        resolutions = list
        let width = (settings["width"] as? NSNumber)?.intValue ?? 1920
        let height = (settings["height"] as? NSNumber)?.intValue ?? 1080
        if let match = list.firstIndex(where: { $0.width == width && $0.height == height }) {
            resolutionIndex = match
        } else {
            resolutionIndex = list.count
            customWidth = "\(width)"
            customHeight = "\(height)"
        }
        options = StreamOptions(settings)
        framerate = (settings["framerate"] as? NSNumber)?.intValue ?? 60
        loadedBitrate = (settings["bitrate"] as? NSNumber)?.intValue ?? 20000
        bitrateMbps = Double(loadedBitrate) / 1000.0
        let layout = (settings["onscreenControls"] as? NSNumber)?.intValue ?? 1
        onscreenControls = StreamOptions.valid(layout: layout)
        onScreenGamepad = (settings["onScreenGamepad"] as? NSNumber)?.boolValue ?? true
        let savedCodec = (settings["codec"] as? NSNumber)?.intValue ?? 0
        // A codec this device can't decode shows (and is saved) as Automatic
        codec = options.valid(codec: savedCodec)
        framerate = options.valid(framerate: framerate)
        absoluteTouch = (settings["absoluteTouch"] as? NSNumber)?.boolValue ?? false
        optimizeGames = (settings["optimizeGames"] as? NSNumber)?.boolValue ?? true
        multiController = (settings["multiController"] as? NSNumber)?.boolValue ?? true
        swapABXY = (settings["swapABXY"] as? NSNumber)?.boolValue ?? false
        audioOnPC = (settings["audioOnPC"] as? NSNumber)?.boolValue ?? false
        let channels = (settings["audioConfig"] as? NSNumber)?.intValue ?? 2
        audioConfig = StreamOptions.valid(audioChannels: channels)
        hdr = options.valid(hdr: (settings["hdr"] as? NSNumber)?.boolValue ?? false, codec: codec)
        framePacing = (settings["framePacing"] as? NSNumber)?.boolValue ?? false
        btMouse = (settings["btMouse"] as? NSNumber)?.boolValue ?? false
        statsOverlay = (settings["statsOverlay"] as? NSNumber)?.boolValue ?? false
        // Let the onChange handlers fired by the assignments above pass before saving is allowed
        DispatchQueue.main.async { loaded = true }
    }

    private func save() {
        guard loaded, let size = chosenSize else { return }
        let width = size.width
        let height = size.height
        var values: [String: Any] = [
            "width": width,
            "height": height,
            "framerate": framerate,
            "bitrate": Int(bitrateMbps * 1000),
            "onscreenControls": onscreenControls,
            "codec": codec,
            "absoluteTouch": absoluteTouch,
            "optimizeGames": optimizeGames,
            "multiController": multiController,
            "swapABXY": swapABXY,
            "audioOnPC": audioOnPC,
            "audioConfig": audioConfig,
            "hdr": hdr,
            "framePacing": framePacing,
            "btMouse": btMouse,
            "statsOverlay": statsOverlay
        ]
        if gamepadEdited {
            values["onScreenGamepad"] = onScreenGamepad
            gamepadEdited = false
        }
        if selectedHost.isEmpty {
            model.onSaveSettings?(values)
        } else if hostOwn {
            _ = model.hostSettingsRequest?("save", selectedHost, values)
        }
    }
}


// MARK: - Server extras (Rubylight)

/// An extra a PC's server offers this device, with what it does (Settings › Stream Settings › This PC)
struct ServerFeature: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let detail: String
    /// The PC has it on for this device (otherwise shown greyed, with where to turn it on)
    let enabled: Bool

    /// Rubylight's extras that Starlight uses, on or off on this PC
    static func offered(by host: HostItem) -> [ServerFeature] {
        let has = { (feature: String) in host.features.contains(feature) }
        return [
            ServerFeature(id: "continue", title: "Continue Here", symbol: "arrow.down.forward.and.arrow.up.backward",
                detail: "Moves a game another of your devices is playing to this one. The game gets a screen of its own on the PC, at this device's resolution, and the other device's stream ends. Handoff uses it too: continue a stream on your iPad and the game moves there.\n\nShown as the main button when the other device isn't streaming, and in ••• while it is.",
                enabled: has("session.continue_here")),
            ServerFeature(id: "join", title: "Join", symbol: "person.2.fill",
                detail: "Plays a game another device is streaming, beside it: you see the same picture and play with your own controller, as another player.\n\nThe PC may ask the player first, depending on Play together in Rubylight's settings.",
                enabled: has("session")),
            ServerFeature(id: "guests", title: "Guests", symbol: "person.crop.circle.badge.checkmark",
                detail: "While you play, a device that asks to join brings up Guests in the stream menu: let it in or not. There you also choose what each guest may do (watch only, controller, or controller with keyboard and mouse), and kick or block them."
                    + (has("session.guests") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Play together → Ask the player."),
                enabled: has("session.guests")),
            ServerFeature(id: "curtain", title: "Launch Curtain", symbol: "theatermasks.fill",
                detail: "While a game starts, its art covers the stream instead of the PC's desktop, store windows and splash screens. It says what the PC is doing and lifts as soon as the game is in front. If Steam or Windows needs you, it says so and shows the PC's screen. It never lasts more than 45 seconds."
                    + (has("session.launch_curtain") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Launch curtain."),
                enabled: has("session.launch_curtain")),
            ServerFeature(id: "suspend", title: "Quick Suspend", symbol: "pause.circle.fill",
                detail: "Freezes the game on the PC, so it stays cool and quiet, and picks it up later from this device or another. Use Quick Suspend in the stream menu, or turn on Quick Suspend in Settings › While Streaming to suspend whenever the menu opens. Stop Streaming leaves a suspended game suspended until a device resumes it (or the PC's grace period ends, 2 hours by default). The PC refuses games with anti-cheat, guests or co-op.\n\nNever used for Handoff or Continue Here."
                    + (has("session.quick_suspend") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Quick Suspend → When a device asks."),
                enabled: has("session.quick_suspend")),
        ]
    }
}

// MARK: - Buttons that start a refresh / download

/// A Settings button for work that takes a while (refresh, download), all with system pieces:
/// on tap the icon bounces with a light haptic; while working a spinner sits on the right and the
/// button is disabled; at the end the icon turns into ✓ (or a warning) for two seconds with a
/// success (or error) haptic.
struct ProgressActionButton: View {
    let title: String
    let symbol: String
    /// The work is running (reported by the app)
    let busy: Bool
    /// The last run failed
    let failed: Bool
    var enabled = true
    let focusID: String
    let scope: String
    let action: () -> Void

    enum Outcome { case success, failure }
    @State private var taps = 0
    @State private var pending = false
    @State private var sawBusy = false
    @State private var outcome: Outcome?

    private var working: Bool { busy || pending }

    private func trigger() {
        guard enabled, !working else { return }
        taps += 1
        outcome = nil
        pending = true
        sawBusy = false
        action()
        // If the app never reports work (nothing to do), stop the spinner quietly
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if pending && !sawBusy && !busy { pending = false }
        }
    }

    private func finish() {
        pending = false
        outcome = failed ? .failure : .success
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { outcome = nil }
        }
    }

    private var iconName: String {
        switch outcome {
        case .success: return "checkmark.circle.fill"
        case .failure: return "exclamationmark.triangle.fill"
        case nil: return symbol
        }
    }

    var body: some View {
        Button(action: trigger) {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: iconName)
                        .foregroundStyle(outcome == .success ? SL.statusOnline : outcome == .failure ? SL.statusWarn : Color.accentColor)
                        .modifier(ActionSymbolEffects(taps: taps, outcome: outcome))
                }
                Spacer()
                if working {
                    ProgressView()
                        .transition(.opacity)
                }
            }
            .animation(.default, value: working)
        }
        .disabled(!enabled || working)
        .settingsFocus(focusID, scope: scope) { trigger() }
        .onChange(of: busy) { isBusy in
            if isBusy {
                sawBusy = true
            } else if sawBusy || pending {
                finish()
            }
        }
    }
}

/// iOS 17+: the symbol bounces on tap and swaps with the system animation; haptics follow the result
private struct ActionSymbolEffects: ViewModifier {
    let taps: Int
    let outcome: ProgressActionButton.Outcome?

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .sensoryFeedback(.impact(weight: .light), trigger: taps)
                .sensoryFeedback(trigger: outcome) { _, new in
                    switch new {
                    case .success: return .success
                    case .failure: return .error
                    case nil: return nil
                    }
                }
        } else {
            content
        }
    }
}


// MARK: - This PC and Controller (top of Settings)

/// What the PC chosen on Home offers (its server's extras) and what the connected controller can do with it.
/// First in Settings, so it's visible straight away.
struct PCAndControllerSections: View {
    @ObservedObject var model: HomeModel
    @Binding var featureInfo: ServerFeature?
    @Binding var controllerFeatureInfo: ConnectedController.Feature?
    let controller: ConnectedController?

    private var host: HostItem? {
        guard let host = model.currentHost, host.paired else { return nil }
        return host
    }

    @ViewBuilder var body: some View {
        if let host = model.currentHost, host.paired, !host.server.isEmpty {
            Section {
                HStack {
                    Text("Server")
                    Spacer()
                    Text(host.serverVersion.isEmpty ? host.server : "\(host.server) \(host.serverVersion)")
                        .foregroundStyle(.secondary)
                }
                ForEach(ServerFeature.offered(by: host)) { feature in
                    HStack {
                        Label(feature.title, systemImage: feature.symbol)
                            .opacity(feature.enabled ? 1 : 0.45)
                        Spacer()
                        if !feature.enabled {
                            Text("Off on the PC")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button { featureInfo = feature } label: {
                            Image(systemName: "info.circle")
                                .slFont(20)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("About \(feature.title)")
                    }
                    .settingsFocus("set-feature-\(feature.id)", scope: "settings") { featureInfo = feature }
                }
            } header: {
                Text("This PC")
            }
        }

        controllerSection
    }

    @ViewBuilder private var controllerSection: some View {
        Section {
            if let controller {
                HStack {
                    Label(controller.name, systemImage: "gamecontroller.fill")
                    Spacer()
                    Text(controller.kindName)
                        .foregroundStyle(.secondary)
                }
                if controller.features.isEmpty {
                    Text("Buttons and sticks only")
                        .foregroundStyle(.secondary)
                }
                ForEach(controller.features) { feature in
                    let support = ConnectedController.support(feature.id, host: host)
                    HStack {
                        Label(feature.title, systemImage: feature.symbol)
                            .opacity(support == .unsupported ? 0.45 : 1)
                        Spacer()
                        if host != nil {
                            switch support {
                            case .supported:
                                EmptyView()
                            case .unsupported:
                                Text("Not supported by this PC")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            case .unknown:
                                Text("Confirmed when you stream")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button { controllerFeatureInfo = feature } label: {
                            Image(systemName: "info.circle")
                                .slFont(20)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("About \(feature.title)")
                    }
                    .settingsFocus("set-pad-\(feature.id)", scope: "settings") { controllerFeatureInfo = feature }
                }
            } else {
                Label("No controller connected", systemImage: "gamecontroller")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Controller")
        }
    }
}

// MARK: - Connected controller (Settings › Controller)

/// The controller connected to this device and the extras it has; whether a PC supports each one comes from
/// Rubylight (which supports them all) or from what the PC did in earlier streams
struct ConnectedController {
    struct Feature: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let detail: String
    }

    enum Support { case supported, unsupported, unknown }

    let name: String
    let kindName: String
    let features: [Feature]

    static func current() -> ConnectedController? {
        guard let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil }) else { return nil }
        let names = "\(pad.productCategory) \(pad.vendorName ?? "")".lowercased()
        let kindName: String
        if pad.extendedGamepad is GCDualSenseGamepad || names.contains("dualsense") {
            kindName = "DualSense"
        } else if pad.extendedGamepad is GCDualShockGamepad || names.contains("dualshock") {
            kindName = "DualShock 4"
        } else if pad.extendedGamepad is GCXboxGamepad || names.contains("xbox") {
            kindName = "Xbox"
        } else if names.contains("switch") || names.contains("joy-con") || names.contains("nintendo") || names.contains("pro controller") {
            kindName = "Nintendo Switch"
        } else {
            kindName = "Controller"
        }

        var features: [Feature] = []
        if pad.extendedGamepad is GCDualSenseGamepad {
            features.append(Feature(id: "adaptiveTriggers", title: "Adaptive Triggers", symbol: "l2.button.roundedtop.horizontal",
                detail: "The trigger resistance a game asks for (a bow, an accelerator, a weapon) reaches the controller. The triggers go back to normal when you leave the stream, open the menu or disconnect the controller."))
        }
        if pad.physicalInputProfile.dpads[GCInputDualShockTouchpadOne] != nil {
            features.append(Feature(id: "touchpad", title: "Touchpad", symbol: "hand.point.up.left",
                detail: "Up to two fingers on the touchpad, and its click, reach the PC as the controller's touchpad, for games that use it and for Steam Input."))
        }
        if let motion = pad.motion, motion.hasRotationRate {
            features.append(Feature(id: "motion", title: "Motion (Gyro)", symbol: "gyroscope",
                detail: "The controller's gyroscope and accelerometer reach the PC when a game asks for them, for aiming and steering by moving the controller."))
        }
        if pad.light != nil {
            features.append(Feature(id: "lightbar", title: "Light Bar", symbol: "lightbulb.fill",
                detail: "The light bar takes the colour the game sets (health, team, police lights)."))
        }
        if pad.haptics != nil {
            features.append(Feature(id: "rumble", title: "Vibration", symbol: "waveform",
                detail: "The game's vibration reaches the controller. HD vibration, the speaker and the microphone stay on the device: iOS doesn't let apps use them."))
        }
        return ConnectedController(name: pad.vendorName ?? kindName, kindName: kindName, features: features)
    }

    static func support(_ feature: String, host: HostItem?) -> Support {
        guard let host else { return .unknown }
        if feature == "rumble" || host.server == "Rubylight" { return .supported }
        let seen = (UserDefaults.standard.dictionary(forKey: "StarlightHostControllerFeatures")?[host.id] as? [String: Any])?[feature] as? Bool
        switch seen {
        case true?: return .supported
        case false?: return .unsupported
        default: return .unknown
        }
    }
}
