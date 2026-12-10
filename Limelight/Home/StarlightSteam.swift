//
//  StarlightSteam.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security

// MARK: - Steam (account, owned games, recently played, achievements)

struct SteamSettingsRow: View {
    @ObservedObject private var steam = SteamManager.shared

    var body: some View {
        HStack {
            Label("Steam", systemImage: "person.crop.circle")
            Spacer()
            Text(steam.isConfigured ? (steam.cache?.personaName ?? "Connected") : "Not set up")
                .foregroundStyle(.secondary)
        }
    }
}

struct SteamSettingsView: View {
    @ObservedObject private var steam = SteamManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var profile = ""
    @State private var confirmRemove = false
    @State private var removeArmed = false
    @FocusState private var field: Int?
    @ObservedObject private var focus = GameFocus.shared
    private let scope = "settings-steam"

    private var canConnect: Bool {
        !steam.busy && (steam.hasKey || !key.isEmpty) && (steam.steamID != nil || !profile.isEmpty)
    }

    private func connect() {
        let enteredKey = key
        let enteredProfile = profile
        Task {
            await steam.configure(apiKey: enteredKey, profile: enteredProfile)
            if steam.errorMessage == nil || steam.cache != nil {
                key = ""
                profile = ""
            }
        }
    }

    private var updatedText: String {
        guard let date = steam.cache?.updated else { return "Never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            Section {
                SecureField(steam.hasKey ? "New API key (optional)" : "Steam Web API key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($field, equals: 0)
                    .settingsFocus("steam-key", scope: scope) { field = 0 }
                TextField(steam.steamID ?? "SteamID64 or profile name", text: $profile)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($field, equals: 1)
                    .settingsFocus("steam-profile", scope: scope) { field = 1 }
                Button(action: connect) {
                    HStack {
                        Label(steam.isConfigured ? "Save & Test" : "Connect", systemImage: "checkmark.circle")
                        if steam.busy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!canConnect)
                .settingsFocus("steam-connect", scope: scope) { if canConnect { connect() } }
            } header: {
                Text("Steam account")
            } footer: {
                Text("Get a key at steamcommunity.com/dev/apikey (sign in; any domain name works). For your SteamID, paste your profile URL or the name in it. Your profile's \u{201C}Game details\u{201D} must be Public for playtime and achievements. The key is kept in the Keychain and reaches your other devices, Apple TV included, through iCloud.")
            }

            if let error = steam.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(SL.statusWarn)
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
                    ProgressActionButton(title: "Refresh Now", symbol: "arrow.clockwise",
                                         busy: steam.busy, failed: steam.errorMessage != nil,
                                         focusID: "steam-refresh", scope: scope) {
                        Task { await steam.refreshNow() }
                    }
                    Button(role: .destructive) { confirmRemove = true } label: {
                        Label(removeArmed ? "Press again to disconnect" : "Disconnect Steam", systemImage: "trash")
                    }
                    .settingsFocus("steam-remove", scope: scope) {
                        if removeArmed {
                            steam.remove()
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
        .navigationTitle("Steam")
        .onChange(of: field) { _, new in focus.textEditing = new != nil }
        .settingsScreen(scope, dismiss: dismiss)
        .onChange(of: focus.focusedID) { _, id in
            if id != "steam-remove" { removeArmed = false }
        }
        .confirmationDialog("Disconnect Steam? The API key is removed from all your devices and the downloaded data from this one.",
                            isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { steam.remove() }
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
    }
}

// MARK: - Steam achievements and collection helpers

struct AchievementRow: View {
    let achievement: SteamAchievement

    var body: some View {
        HStack(spacing: 12) {
            CachedAsyncImage(url: URL(string: achievement.achieved ? achievement.icon : achievement.iconGray)) { phase in
                if let image = phase.image {
                    image.resizable()
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.hidden && !achievement.achieved ? "Hidden achievement" : achievement.name)
                    .slFont(15, weight: .semibold)
                    .foregroundStyle(achievement.achieved ? .white : .white.opacity(0.7))
                if !(achievement.hidden && !achievement.achieved), !achievement.description.isEmpty {
                    Text(achievement.description)
                        .slFont(12.5)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if achievement.achieved, let date = achievement.unlocked {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .slFont(12, weight: .semibold)
                }
                if let percent = achievement.percent {
                    Text(String(format: "%.1f%% of players", percent))
                        .slFont(11.5)
                        .foregroundStyle(percent < 10 ? SL.accent : .secondary)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: 560)
        .modifier(PanelGlass(corner: 14))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Store page data (description, trailers, screenshots) and official news
