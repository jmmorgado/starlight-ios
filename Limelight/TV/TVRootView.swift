//
//  TVRootView.swift
//  Starlight (Apple TV)
//
//  The whole app hangs off the system sidebar, as in the Apple TV app: the profile's name at the top (not
//  selectable), Search, Home, Library, your PCs and Settings. Collapsed, it leaves only "‹ Home" (or wherever you are) at the top left and the
//  screen to the content.
//

import SwiftUI
import UIKit

struct TVRootView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    /// A PC chosen in the sidebar: its options open over the screen
    @State private var hostMenu: HostItem?

    private var library: LibraryStore { model.library }

    var body: some View {
        ZStack {
            tabs
                // Out of reach while the cards are up (the focus stays on them), or the setup guide
                .disabled(model.pagedDetail != nil || model.onboardingVisible)
            if let game = model.pagedDetail {
                // A Home row opens into the cards: the Home zooms in until the chosen card is the game's card,
                // then fades into the cards (and back the same way, TVModel.showDetail)
                TVGameDetailView(game: game, model: model)
                    .ignoresSafeArea()
                    // Never fully transparent: a view at 0 can't take the focus, and the cards need it from the start
                    .opacity(model.cardsShown ? 1 : 0.02)
                    .zIndex(1)
            }
            if model.onboardingVisible {
                // The setup guide, over everything (its PIN step shows the pairing itself, no sheet)
                TVOnboardingView(model: model)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .task {
            // The PCs found so far (paired ones come back at once): then whether the guide is needed
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            model.decideOnboarding()
        }
    }

    private var tabs: some View {
        TabView(selection: $model.tab) {
            // Who's using it, at the top as a heading (not selectable): Starlight runs as the current Apple TV
            // user (switch users in Control Center, by holding the TV button), and each user's Steam account
            // comes from their own iCloud
            TabSection {
                Tab("Search", systemImage: "magnifyingglass", value: TVTab.search, role: .search) {
                    TVSearchView(model: model)
                }

                Tab("Home", systemImage: "house", value: TVTab.home) {
                    TVHomeView(model: model)
                }

                Tab("Library", systemImage: "square.grid.2x2", value: TVTab.library) {
                    TVLibraryView(model: model)
                }

                // After Library, as asked (a tab outside a section would go to the top of the sidebar)
                Tab("Settings", systemImage: "gearshape", value: TVTab.settings) {
                    TVSettingsView(model: model)
                }
            } header: {
                Label(profileName, systemImage: "person.crop.circle.fill")
            }

            TabSection("PCs") {
                ForEach(library.hosts) { host in
                    // Choosing a PC shows its options over the screen (no page of its own)
                    Tab(value: TVTab.pc(host.id)) {
                        Color.clear
                    } label: {
                        Label(host.name, systemImage: hostSymbol(host))
                    }
                }
                // Asks for the PC's address (for a PC that doesn't show up on the network)
                Tab("Add PC", systemImage: "plus", value: TVTab.addPC) {
                    Color.clear
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: model.tab) { previous, tab in
            switch tab {
            case .pc(let id):
                model.tab = previous
                hostMenu = library.hosts.first { $0.id == id }
            case .addPC:
                model.tab = previous
                model.library.command("addHost")
            default:
                break
            }
        }
        .fullScreenCover(item: $model.detail) { game in
            TVGameDetailView(game: game, model: model)
                .presentationBackground(.clear)
                .modifier(TVProOffer(active: true))
        }
        .modifier(TVHostOptions(host: $hostMenu, model: model))
        .sheet(item: pairingBinding) { pairing in
            TVPairingSheet(pairing: pairing, model: model)
        }
        // The full-screen game page shows it itself
        .modifier(TVProOffer(active: model.detail == nil))
    }

    /// The profile: the Steam account of the current Apple TV user, from their iCloud
    private var profileName: String {
        steam.cache?.personaName ?? "Starlight"
    }

    private func hostSymbol(_ host: HostItem) -> String {
        if !host.paired { return "plus.circle" }
        return host.online ? "desktopcomputer" : "desktopcomputer.trianglebadge.exclamationmark"
    }

    private var pairingBinding: Binding<TVPairing?> {
        // Not while the setup guide is up: it shows the PIN on its own page
        Binding(get: { model.onboardingVisible ? nil : model.pairing }, set: { model.pairing = $0 })
    }
}

extension TVPairing: Identifiable {
    var id: String { pin }
}

/// The PIN to type on the PC while pairing, then the result
struct TVPairingSheet: View {
    let pairing: TVPairing
    @ObservedObject var model: TVModel

    var body: some View {
        VStack(spacing: 36) {
            if let error = pairing.error {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(TV.warn)
                Text("Pairing Didn't Finish")
                    .font(.title2.weight(.bold))
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1000)
                Button("OK") { model.pairing = nil }
            } else {
                Text("Pair This Apple TV")
                    .font(.title2.weight(.bold))
                Text("On your PC, enter this PIN in Vibepollo, Sunshine or Apollo (Pairing in the web interface).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1000)
                Text(pairing.pin)
                    .font(.system(size: 140, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .tracking(24)
                    .foregroundStyle(TV.accent)
                ProgressView()
                Button("Cancel") {
                    model.pairing = nil
                    model.library.command("cancelPairing")
                }
            }
        }
        .padding(80)
    }
}

/// A PC from the sidebar: its state, and what can be done with it (use, wake, refresh, pair)
/// A PC's options, over the screen: the same as on iPhone and iPad (Pair or Use This PC, Refresh Games,
/// Wake PC, Test Network, Remove PC)
struct TVHostOptions: ViewModifier {
    @Binding var host: HostItem?
    @ObservedObject var model: TVModel
    @State private var removing: HostItem?

    private var library: LibraryStore { model.library }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(host?.name ?? "", isPresented: present($host), titleVisibility: .visible,
                                presenting: host) { host in
                if !host.paired {
                    Button("Pair") { library.onSelectHost?(host.id) }
                } else {
                    if host.id != library.selectedHost {
                        Button("Use This PC") {
                            library.onSelectHost?(host.id)
                            model.tab = .home
                        }
                    }
                    Button("Refresh Games") { library.hostAction("refresh", host) }
                }
                if !host.online {
                    Button("Wake PC") { library.hostAction("wake", host) }
                }
                Button("Test Network") { library.hostAction("testNetwork", host) }
                Button("Remove PC", role: .destructive) { removing = host }
                Button("Cancel", role: .cancel) {}
            } message: { host in
                Text(state(host) + (host.address.isEmpty ? "" : "\n" + host.address))
            }
            .confirmationDialog("Remove \(removing?.name ?? "this PC")?", isPresented: present($removing),
                                titleVisibility: .visible, presenting: removing) { host in
                Button("Remove PC", role: .destructive) { library.hostAction("remove", host) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("You'll need to pair again to stream from it.")
            }
    }

    private func present(_ item: Binding<HostItem?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func state(_ host: HostItem) -> String {
        if !host.paired { return "Not paired" }
        if host.busy { return "Connecting…" }
        var text = host.online ? "Online" : "Offline"
        if host.id == library.selectedHost { text += " · In use" }
        return text
    }
}
