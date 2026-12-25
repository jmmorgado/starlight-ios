//
//  TVOnboarding.swift
//  Starlight (Apple TV)
//
//  The setup guide on Apple TV, the same steps as on iPhone and iPad (StarlightOnboarding.swift): the software
//  for the PC, finding and pairing the PC, letting Starlight list the games, Starlight Pro and Steam, a controller and how to
//  get around in a stream. What the phone would share or open is a QR code here: the host's download page,
//  and the PC's own pairing page (to type the PIN from a phone). Shown on the first launch without a paired PC,
//  and again from Settings › About › Setup Guide.
//
//  TVPCPicker is the "find your PC" list, also used by the Home when no PC is chosen.
//

import SwiftUI
import UIKit
import GameController
import CoreImage.CIFilterBuiltins

enum TVOnboardingStep: Int, CaseIterable {
    case welcome, pcSoftware, findPC, pair, games, pro, steam, controller, playing, done

    /// Position in the progress dots (1...8); the welcome screen has none
    var progress: Int { min(rawValue, 8) }
}

struct TVOnboardingView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var pro = ProStore.shared
    @State private var step: TVOnboardingStep = .welcome
    @State private var forward = true
    @State private var chosenHostID: String?
    @State private var streamingApp: StreamingApp = .rubylight
    @State private var steamSheet = false
    /// Game controllers connected (not the Siri Remote, which has no extended gamepad)
    @State private var gamepads = TVOnboardingView.connectedGamepads()
    @FocusState private var focus: String?

    private var library: LibraryStore { model.library }

    /// The app to install on the PC
    enum StreamingApp: CaseIterable {
        case rubylight, vibepollo, sunshine
        var name: String {
            switch self {
            case .vibepollo: return "Vibepollo"
            case .rubylight: return "Rubylight"
            case .sunshine: return "Sunshine"
            }
        }
        var url: String {
            switch self {
            case .vibepollo: return "https://github.com/Nonary/Vibepollo/releases"
            case .rubylight: return "https://github.com/RamazanKara/Rubylight/releases"
            case .sunshine: return "https://github.com/LizardByte/Sunshine/releases"
            }
        }
        var detail: String {
            switch self {
            case .rubylight: return "Launch curtain, guests and Quick Suspend (with Starlight Pro)"
            case .vibepollo: return "Virtual display and automatic resolution"
            case .sunshine: return "The original, for any PC"
            }
        }
    }

    private static let steamKeyURL = "https://steamcommunity.com/dev/apikey"

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(white: 0.23), Color(white: 0.11), Color(white: 0.03)],
                           center: UnitPoint(x: 0.78, y: 0.3), startRadius: 20, endRadius: 1600)
                .ignoresSafeArea()
            Group {
                if step == .welcome {
                    welcome
                } else {
                    page
                }
            }
            .id(step)
            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        }
        .environment(\.colorScheme, .dark)
        // Back: one step back; on the first step, out of the guide
        .onExitCommand {
            if step == .welcome { model.finishOnboarding() } else { goBack() }
        }
        .onChange(of: library.hosts) { _, hosts in
            // Pairing done on the PC: on by itself
            if step == .pair, let id = chosenHostID, hosts.first(where: { $0.id == id })?.paired == true {
                model.pairing = nil
                go(to: .games)
            }
        }
        .onChange(of: pro.isPro) { _, isPro in
            // Bought or restored: on to Steam, which comes with it
            if isPro, step == .pro { go(to: .steam) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in gamepads = Self.connectedGamepads() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in gamepads = Self.connectedGamepads() }
        .sheet(isPresented: $steamSheet) {
            NavigationStack { TVSteamSettings() }
        }
    }

    // MARK: Navigation

    private func go(to target: TVOnboardingStep, forward isForward: Bool = true) {
        forward = isForward
        var target = target
        if target == .pro && pro.isPro {
            target = isForward ? .steam : .games
        }
        // Steam comes with Pro; already set up (it came through iCloud from another device): nothing to ask
        if target == .steam && !pro.isPro {
            target = isForward ? .controller : .pro
        } else if target == .steam && steam.isConfigured && steam.errorMessage == nil {
            target = isForward ? .controller : .games
        }
        DispatchQueue.main.async {
            withAnimation(.smooth(duration: 0.45)) { step = target }
        }
    }

    private func goBack() {
        switch step {
        case .pair:
            cancelPairing()
        case .games:
            go(to: .findPC, forward: false)
        default:
            if let previous = TVOnboardingStep(rawValue: step.rawValue - 1) { go(to: previous, forward: false) }
        }
    }

    private func cancelPairing() {
        library.command("cancelPairing")
        model.pairing = nil
        go(to: .findPC, forward: false)
    }

    private var chosenHost: HostItem? { library.hosts.first { $0.id == chosenHostID } }

    /// Choosing a PC: one not paired yet pairs (its PIN shows on the next step), a paired one is used
    private func choose(_ host: HostItem) {
        chosenHostID = host.id
        if host.paired {
            library.onSelectHost?(host.id)
            go(to: .games)
        } else {
            model.pairing = nil
            library.onSelectHost?(host.id)
            go(to: .pair)
        }
    }

    // MARK: Layout

    private var welcome: some View {
        VStack(spacing: 34) {
            Image(systemName: "sparkles")
                .font(.system(size: 110, weight: .semibold))
                .foregroundStyle(TV.accent)
            Text("Starlight")
                .font(.system(size: 76, weight: .bold))
            Text("Your PC game library on Apple TV. Set it up in a couple of minutes.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1100)
            Text("You'll need your PC turned on and on the same network.")
                .font(.callout)
                .foregroundStyle(.tertiary)
            HStack(spacing: 30) {
                Button("Get Started") { go(to: .pcSoftware) }
                    .tvButton()
                    .focused($focus, equals: "start")
                Button("Skip") { model.finishOnboarding() }
                    .tvButton()
            }
            .padding(.top, 20)
        }
        .defaultFocus($focus, "start")
    }

    /// Every other step: what it's about on the left, what to do on the right, and the way on at the bottom
    private var page: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 90) {
                VStack(alignment: .leading, spacing: 26) {
                    progressDots
                    Text(title)
                        .font(.system(size: 60, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 620, alignment: .leading)
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 22) {
                    card
                }
                .padding(44)
                .frame(width: 1000, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 40, style: .continuous).fill(Color.white.opacity(0.08)))
                .focusSection()
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 90)

            HStack(spacing: 30) {
                Button("Back") { goBack() }
                    .tvButton()
                Spacer()
                actions
            }
            .frame(width: 1710)
            .padding(.bottom, 70)
            .focusSection()
        }
    }

    private var progressDots: some View {
        HStack(spacing: 12) {
            ForEach(1...8, id: \.self) { dot in
                Capsule()
                    .fill(dot <= step.progress ? TV.accent : Color.white.opacity(0.25))
                    .frame(width: dot == step.progress ? 44 : 14, height: 14)
            }
        }
    }

    private var title: String {
        switch step {
        case .welcome: return "Starlight"
        case .pcSoftware: return "Software for Your PC"
        case .findPC: return "Find Your PC"
        case .pair: return "Pair This Apple TV"
        case .games: return "Your Games"
        case .pro: return "Starlight Pro"
        case .steam: return "Steam"
        case .controller: return "Controller"
        case .playing: return "While You Play"
        case .done: return "All Set"
        }
    }

    private var subtitle: String {
        switch step {
        case .welcome: return ""
        case .pcSoftware:
            return "Your PC streams its games with one of these free apps. Pick one, scan the code with your phone and install it on the PC."
        case .findPC:
            return "Starlight looks for PCs on this network. Choose yours, or add it by its address."
        case .pair:
            return "Starlight shows a PIN. Type it on the PC's web page, on the PC itself or from your phone with the code."
        case .games:
            return "Let this Apple TV list the games your PC shares, and do a few more things on it."
        case .pro:
            return "Optional: streaming is free, and Pro adds what's around your games. One purchase for Apple TV, iPhone and iPad."
        case .steam:
            return "Optional: your Steam library, playtime, achievements and trailers on every game."
        case .controller:
            return "A game controller plays the games and gets you around Starlight."
        case .playing:
            return "How to reach the stream menu and get back to Starlight."
        case .done:
            return "You can change all of this in Settings, and open this guide again from Settings › About."
        }
    }

    @ViewBuilder private var actions: some View {
        switch step {
        case .welcome:
            EmptyView()
        case .pcSoftware:
            Button("Continue") { go(to: .findPC) }.tvButton()
        case .findPC:
            if let host = chosenHost, host.paired {
                Button("Continue") { go(to: .games) }.tvButton()
            } else {
                Button("Skip") { go(to: .pro) }.tvButton()
            }
        case .pair:
            EmptyView()
        case .games:
            Button("Continue") { go(to: .pro) }.tvButton()
        case .pro:
            Button("Not Now") { go(to: .controller) }.tvButton()
        case .steam:
            Button(steam.isConfigured ? "Continue" : "Skip") { go(to: .controller) }.tvButton()
        case .controller:
            Button("Continue") { go(to: .playing) }.tvButton()
        case .playing:
            Button("Continue") { go(to: .done) }.tvButton()
        case .done:
            Button("Start Playing") { model.finishOnboarding() }.tvButton()
        }
    }

    // MARK: Steps

    @ViewBuilder private var card: some View {
        switch step {
        case .welcome: EmptyView()
        case .pcSoftware: softwareCard
        case .findPC: TVPCPicker(model: model, chosen: chosenHostID) { choose($0) }
        case .pair: pairCard
        case .games: gamesCard
        case .pro: proCard
        case .steam: steamCard
        case .controller: controllerCard
        case .playing: playingCard
        case .done: doneCard
        }
    }

    private var softwareCard: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(spacing: 16) {
                ForEach(StreamingApp.allCases, id: \.self) { app in
                    Button {
                        streamingApp = app
                    } label: {
                        // All three the same size, the text on the left
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(app.name).font(.headline)
                                Text(app.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 16)
                            Image(systemName: "checkmark").opacity(app == streamingApp ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                    }
                }
            }
            .frame(width: 520)
            VStack(spacing: 14) {
                TVQRCode(text: streamingApp.url)
                    .frame(width: 300, height: 300)
                Text("\(streamingApp.name) on GitHub")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var pairCard: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let error = model.pairing?.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(TV.warn)
                Button("Try Again") {
                    if let host = chosenHost { choose(host) }
                }
                .tvButton()
            } else {
                HStack(alignment: .top, spacing: 40) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("PIN").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if let pin = model.pairing?.pin {
                            Text(pin)
                                .font(.system(size: 110, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .tracking(16)
                                .foregroundStyle(TV.accent)
                        } else {
                            HStack(spacing: 14) {
                                ProgressView()
                                Text("Getting a PIN…").foregroundStyle(.secondary)
                            }
                            .frame(height: 130)
                        }
                        numbered(1, "On the PC, open the web page of Rubylight, Vibepollo or Sunshine (localhost:47990), or scan the code.")
                        numbered(2, "Go to PIN, type the code and give this Apple TV a name.")
                    }
                    if let address = chosenHost?.address, !address.isEmpty {
                        VStack(spacing: 12) {
                            TVQRCode(text: "https://\(Self.hostOnly(address)):47990/pin")
                                .frame(width: 260, height: 260)
                            Text("The PC's pairing page")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Your phone may warn about the page's certificate: the PC makes its own, it's safe to go on.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                                .frame(width: 300)
                        }
                    }
                }
                if model.pairing?.pin != nil {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Waiting for \(chosenHost?.name ?? "your PC")…").foregroundStyle(.secondary)
                    }
                }
            }
        }
        // Nothing focusable while waiting: the Back button below takes the focus
        .focusable(model.pairing?.error == nil)
        .focusEffectDisabled()
    }

    /// The address without a port (the web page has its own)
    static func hostOnly(_ address: String) -> String {
        if address.hasPrefix("[") { return String(address.prefix { $0 != "]" }) + "]" }
        if address.filter({ $0 == ":" }).count == 1 { return String(address.split(separator: ":")[0]) }
        return address
    }

    private var hostGames: [GameItem] {
        guard let id = chosenHostID ?? library.selectedHost else { return [] }
        return library.games.filter { $0.host == id && $0.isInstalled }
    }

    private var gamesCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("In Rubylight › Devices (Vibepollo › Client Management) › this Apple TV, turn on:")
                .font(.callout)
            permission("list.bullet.rectangle", "List applications", "Lets Starlight show your games", on: !hostGames.isEmpty)
            permission("play.rectangle", "Launch and quit apps", "Starts and closes games from Starlight", on: nil)
            permission("hand.raised", "Input", "Controller, keyboard and mouse in the game", on: nil)
            if hostGames.isEmpty {
                Text(chosenHost?.permissionDenied == true
                     ? "\(chosenHost?.name ?? "Your PC") isn't sharing its games yet. Turn on List applications, then refresh."
                     : "Looking for games on \(chosenHost?.name ?? "your PC")…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let host = chosenHost {
                    Button("Refresh Games") { library.hostAction("refresh", host) }.tvButton()
                }
            } else {
                Label("\(hostGames.count) games found on \(chosenHost?.name ?? "your PC")", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(TV.online)
                HStack(spacing: 16) {
                    ForEach(hostGames.prefix(5)) { game in
                        TVArtwork(path: game.artPath("grid"), contentMode: .fill)
                            .frame(width: 160, height: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
        }
        .focusable(hostGames.isEmpty == false || chosenHost == nil)
        .focusEffectDisabled()
    }

    private func permission(_ symbol: String, _ title: String, _ detail: String, on: Bool?) -> some View {
        HStack(spacing: 18) {
            Image(systemName: symbol).font(.title3).frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if on == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(TV.online) }
        }
    }

    private var proCard: some View {
        VStack(alignment: .leading, spacing: 30) {
            TVProFeatureList()
            TVProPurchaseButtons()
        }
        .task { await pro.loadProduct() }
    }

    private var steamCard: some View {
        VStack(alignment: .leading, spacing: 24) {
            if steam.isConfigured && steam.errorMessage == nil {
                Label("Steam connected", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(TV.online)
                if let count = steam.cache?.owned.count, count > 0 {
                    Text("\(count) games in your Steam collection.").foregroundStyle(.secondary)
                }
            } else {
                HStack(alignment: .top, spacing: 40) {
                    VStack(alignment: .leading, spacing: 18) {
                        numbered(1, "Get a free Web API key on steamcommunity.com (scan the code).")
                        numbered(2, "Add it in Starlight on your iPhone or iPad, in Settings › Steam: it reaches this Apple TV through iCloud.")
                        numbered(3, "Or type it here, with your profile link.")
                        Button("Enter on This Apple TV") { steamSheet = true }
                            .tvButton()
                    }
                    VStack(spacing: 12) {
                        TVQRCode(text: Self.steamKeyURL)
                            .frame(width: 260, height: 260)
                        Text("Steam Web API key").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    static func connectedGamepads() -> [GCController] {
        GCController.controllers().filter { $0.extendedGamepad != nil }
    }

    /// The Siri Remote (always there on Apple TV) and the game controllers connected, by name
    private var controllerCard: some View {
        VStack(alignment: .leading, spacing: 26) {
            deviceRow("appletvremote.gen4", "Siri Remote", "Gets you around Starlight; Back opens the stream menu", ok: true)
            if gamepads.isEmpty {
                deviceRow("gamecontroller", "Game Controller", "None connected", ok: false)
                numbered(1, "Put the controller in pairing mode (on a DualSense, hold Create and the PS button).")
                numbered(2, "On the Apple TV, open Settings › Remotes and Devices › Bluetooth and choose it.")
            } else {
                ForEach(Array(gamepads.enumerated()), id: \.offset) { _, pad in
                    deviceRow("gamecontroller.fill", pad.vendorName ?? "Game Controller",
                              "Connected · \(pad.productCategory)", ok: true)
                }
            }
            Text("Xbox, PlayStation, Switch Pro and MFi controllers work, several at once with Multi-Controller Mode.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .focusable()
        .focusEffectDisabled()
    }

    private func deviceRow(_ symbol: String, _ title: String, _ detail: String, ok: Bool) -> some View {
        HStack(spacing: 20) {
            Image(systemName: symbol).font(.title2).frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(ok ? TV.online : .secondary)
        }
    }

    private var playingCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            infoRow("appletvremote.gen4", "Siri Remote", "Back or Play/Pause opens the stream menu.")
            infoRow("gamecontroller", "Controller", "Hold Start (Options, Menu) to open the stream menu.")
            infoRow("slider.horizontal.3", "Stream menu", "Back to the game, keyboard, Stream Settings, Controls, statistics, and quitting the game.")
            infoRow("pause.circle", "Quick Suspend", "With Rubylight, the game can pause on the PC while the menu is open.")
        }
        .focusable()
        .focusEffectDisabled()
    }

    private var doneCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            doneRow("PC", chosenHost.map { $0.paired ? "\($0.name) · Paired" : "\($0.name) · Not paired" } ?? "Not chosen",
                    ok: chosenHost?.paired == true || library.hosts.contains { $0.paired })
            doneRow("Games", hostGames.isEmpty ? "None listed yet" : "\(hostGames.count) games", ok: !hostGames.isEmpty)
            if pro.isPro {
                doneRow("Steam", steam.isConfigured ? "Connected" : "Skipped · add it in Settings", ok: steam.isConfigured)
            } else {
                doneRow("Starlight Pro", "Not now · it's in Settings", ok: false)
            }
            doneRow("Controller", gamepads.first?.vendorName ?? "Not connected", ok: !gamepads.isEmpty)
        }
        .focusable()
        .focusEffectDisabled()
    }

    private func numbered(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)")
                .font(.callout.weight(.bold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.14)))
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoRow(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: symbol).font(.title3).frame(width: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func doneRow(_ title: String, _ status: String, ok: Bool) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text(status).foregroundStyle(.secondary)
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(ok ? TV.online : .secondary)
        }
    }
}

/// The PCs on the network (and the ones already paired), to choose one, and Add PC by Address… The setup guide's
/// "Find your PC" step, and the Home when no PC is chosen
struct TVPCPicker: View {
    @ObservedObject var model: TVModel
    var chosen: String?
    let onChoose: (HostItem) -> Void

    private var library: LibraryStore { model.library }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Text("PCs on this network").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                ProgressView()
                Text("Searching").font(.caption).foregroundStyle(.secondary)
            }
            if library.hosts.isEmpty {
                Text("No PCs found yet. Make sure the PC is on, on the same network, and Rubylight, Vibepollo or Sunshine is running.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(library.hosts) { host in
                Button {
                    onChoose(host)
                } label: {
                    HStack(spacing: 18) {
                        Image(systemName: "desktopcomputer").font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(host.name).font(.headline)
                            Text("\(host.online ? "Online" : "Offline") · \(host.paired ? "Paired" : "Not paired yet")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if host.paired { Image(systemName: "checkmark.circle.fill").foregroundStyle(TV.online) }
                    }
                }
            }
            Button {
                library.command("addHost")
            } label: {
                Label("Add PC by Address…", systemImage: "plus")
            }
        }
    }
}

/// A QR code of a link (scanned with a phone's camera)
struct TVQRCode: View {
    let text: String

    var body: some View {
        if let image = Self.image(text) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white))
                .accessibilityLabel("QR code: \(text)")
        }
    }

    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
