//
//  TVRootView.swift
//  Starlight (Apple TV)
//
//  The whole app hangs off the system sidebar, as in the Apple TV app: the profile, Search, Home, Library,
//  your PCs and Settings. Collapsed, it leaves only "‹ Home" (or wherever you are) at the top left and the
//  screen to the content.
//

import SwiftUI
import UIKit

struct TVRootView: View {
    @ObservedObject var model: TVModel
    /// A PC chosen in the sidebar: its options open over the screen
    @State private var hostMenu: HostItem?

    private var library: LibraryStore { model.library }

    var body: some View {
        TabView(selection: $model.tab) {
            Tab(value: TVTab.profile) {
                TVProfileView(model: model)
            } label: {
                Label(profileName, systemImage: "person.crop.circle.fill")
            }

            Tab("Search", systemImage: "magnifyingglass", value: TVTab.search, role: .search) {
                TVSearchView(model: model)
            }

            Tab("Home", systemImage: "house", value: TVTab.home) {
                TVHomeView(model: model)
            }

            Tab("Library", systemImage: "square.grid.2x2", value: TVTab.library) {
                TVLibraryView(model: model)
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

            // As on iPhone and iPad; Stream Settings and Controls open in the Apple TV's Settings app
            Tab("Settings", systemImage: "gearshape", value: TVTab.settings) {
                TVSettingsView(model: model)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(TV.accent)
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
        }
        .modifier(TVHostOptions(host: $hostMenu, model: model))
        .sheet(item: pairingBinding) { pairing in
            TVPairingSheet(pairing: pairing, model: model)
        }
    }

    /// The profile: the Steam account, which follows this Apple ID through iCloud
    private var profileName: String {
        SteamManager.shared.cache?.personaName ?? "Profile"
    }

    private func hostSymbol(_ host: HostItem) -> String {
        if !host.paired { return "plus.circle" }
        return host.online ? "desktopcomputer" : "desktopcomputer.trianglebadge.exclamationmark"
    }

    private var pairingBinding: Binding<TVPairing?> {
        Binding(get: { model.pairing }, set: { model.pairing = $0 })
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

/// The profile: the Steam account this Apple ID uses, and what follows it between devices
struct TVProfileView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var cloud = StarlightCloud.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            HStack(spacing: 32) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 120))
                    .foregroundStyle(TV.accent)
                VStack(alignment: .leading, spacing: 10) {
                    Text(steam.cache?.personaName ?? "No Steam Account")
                        .font(.title2.weight(.bold))
                    Text(steam.isConfigured ? "Steam" : "Add your Steam account on your iPhone or iPad: it comes here through iCloud.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                Label("iCloud Sync: \(cloud.statusText)", systemImage: "icloud")
                    .font(.headline)
                Text("Your Steam account, pinned and hidden games, recently played and artwork choices follow your Apple ID. PCs, pairing and stream settings stay on this Apple TV.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 1200, alignment: .leading)
            }
            Spacer()
        }
        .padding(.horizontal, TV.margin)
        .padding(.top, 120)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusable()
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
