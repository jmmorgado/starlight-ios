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
                    Tab(value: TVTab.pc(host.id)) {
                        TVPCView(hostId: host.id, model: model)
                    } label: {
                        Label(host.name, systemImage: hostSymbol(host))
                    }
                }
                // Asks for the PC's address (for a PC that doesn't show up on the network)
                Tab("Add PC", systemImage: "plus", value: TVTab.addPC) {
                    Color.clear
                }
            }

            // Opens Starlight in the Apple TV's Settings app, like other Apple TV apps (and Moonlight)
            Tab("Settings", systemImage: "gearshape", value: TVTab.settings) {
                Color.clear
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(TV.accent)
        .onChange(of: model.tab) { previous, tab in
            switch tab {
            case .settings:
                model.tab = previous
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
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
struct TVPCView: View {
    let hostId: String
    @ObservedObject var model: TVModel

    private var host: HostItem? { model.library.hosts.first { $0.id == hostId } }

    var body: some View {
        if let host {
            VStack(alignment: .leading, spacing: 36) {
                HStack(spacing: 28) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 90))
                        .foregroundStyle(TV.accent)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(host.name)
                            .font(.title2.weight(.bold))
                        HStack(spacing: 10) {
                            Circle()
                                .fill(!host.paired ? TV.warn : (host.online ? TV.online : TV.offline))
                                .frame(width: 14, height: 14)
                            Text(state(host))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack(spacing: 30) {
                    if !host.paired {
                        Button {
                            model.library.onSelectHost?(host.id)
                        } label: {
                            Label("Pair", systemImage: "link")
                        }
                    } else {
                        if host.id != model.library.selectedHost {
                            Button {
                                model.library.onSelectHost?(host.id)
                                model.tab = .home
                            } label: {
                                Label("Use This PC", systemImage: "checkmark.circle")
                            }
                        }
                        if !host.online {
                            Button {
                                model.library.hostAction("wake", host)
                            } label: {
                                Label("Wake", systemImage: "power")
                            }
                            .disabled(host.busy)
                        } else {
                            Button {
                                model.library.hostAction("refresh", host)
                            } label: {
                                Label("Refresh Games", systemImage: "arrow.clockwise")
                            }
                            .disabled(host.refreshing)
                        }
                    }
                }
                if !host.address.isEmpty {
                    Text(host.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, TV.margin)
            .padding(.top, 120)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("This PC is no longer on the network.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func state(_ host: HostItem) -> String {
        if !host.paired { return "Not paired" }
        if host.busy { return "Connecting…" }
        var text = host.online ? "Online" : "Offline"
        if host.id == model.library.selectedHost { text += " · In use" }
        return text
    }
}
