//
//  LibraryStore.swift
//  Starlight
//
//  The library as data, the same on every platform: the PCs, the games on them, the rows built from them
//  (Playing Now, Pinned, Continue Playing, New on Your PC…), the artwork state, and the actions the app asks
//  of the streaming layer. No interface and no navigation here: each platform's screens read this store and
//  keep their own navigation state (HomeModel on iPhone and iPad).
//
//  The streaming layer (Moonlight's MainFrameViewController, through StarlightHomeController) fills it with
//  `apply(hosts:selectedHost:apps:artwork:)` and listens to the closures for what the user does.
//

import Foundation
import Combine

final class LibraryStore: ObservableObject {
    @Published var hosts: [HostItem] = []
    @Published var selectedHost: String?
    @Published var games: [GameItem] = []
    @Published var artworkConfigured = false
    @Published var artworkKeySuffix = ""
    /// SteamGridDB / Steam artwork download running (Settings → Game Artwork), and its last result
    @Published var artworkBusy = false
    @Published var artworkFailed = false

    // MARK: Streaming layer

    /// (hostUUID) – choose a PC (pairs it if needed)
    var onSelectHost: ((String) -> Void)?
    /// (hostUUID, appId) – start or resume streaming
    var onLaunchApp: ((String, String) -> Void)?
    /// (action, hostUUID, appId): see GameAction for the names
    var onAppAction: ((String, String, String) -> Void)?
    /// (action, hostUUID): "refresh", "wake", "testNetwork", "remove", "pair", "toggleHidden"
    var onHostAction: ((String, String) -> Void)?
    /// (command): "addHost", "resetApp", "resetAppAndCloud"…
    var onCommand: ((String) -> Void)?
    /// (command, apiKey): "save", "redownload", "remove"
    var onArtworkCommand: ((String, String) -> Void)?
    /// Current stream settings (see StreamSettingsView for the keys) and saving them
    var settingsProvider: (() -> [String: Any])?
    var onSaveSettings: (([String: Any]) -> Void)?
    /// Per-PC stream settings: (action "get" | "save" | "own" | "shared", PC uuid, values to save) → the PC's settings
    var hostSettingsRequest: ((String, String, [String: Any]?) -> [String: Any])?
    /// (action, params, reply) for Edit Artwork: "info", "search", "options", "setMatch", "setImage"
    var artworkRequest: ((String, [String: Any], @escaping ([String: Any]) -> Void) -> Void)?

    /// Called after each `apply`, for what a platform does with fresh data (Spotlight, pending game pages…)
    var onApplied: ((_ gamesChanged: Bool) -> Void)?

    /// A new state from the streaming layer
    func apply(hosts hostDicts: [[String: Any]], selectedHost newSelected: String?,
               apps: [[String: Any]], artwork: [String: Any]) {
        StarlightCloud.shared.start()
        let hostItems = hostDicts.compactMap(HostItem.init)
        let gameItems = apps.compactMap(GameItem.init)
        if hosts != hostItems { hosts = hostItems }
        if selectedHost != newSelected { selectedHost = newSelected }
        var gamesChanged = false
        if games != gameItems {
            // Only drop the images of games whose artwork changed (artStamp follows the files' dates)
            let oldStamps = Dictionary(games.map { ($0.id, $0.artStamp) }, uniquingKeysWith: { first, _ in first })
            for game in gameItems where oldStamps[game.id].map({ $0 != game.artStamp }) ?? false {
                ArtworkCache.shared.remove([game.gridPath, game.heroPath, game.logoPath])
            }
            games = gameItems
            GameFirstSeen.record(gameItems)
            StarlightCloud.shared.gamesUpdated(self)
            gamesChanged = true
        }
        let configured = artwork["configured"] as? Bool ?? false
        let suffix = artwork["keySuffix"] as? String ?? ""
        if artworkConfigured != configured { artworkConfigured = configured }
        if artworkKeySuffix != suffix { artworkKeySuffix = suffix }
        let busy = artwork["busy"] as? Bool ?? false
        let failed = artwork["failed"] as? Bool ?? false
        if artworkBusy != busy { artworkBusy = busy }
        if artworkFailed != failed { artworkFailed = failed }
        onApplied?(gamesChanged)
    }

    // MARK: PCs

    var currentHost: HostItem? { hosts.first { $0.id == selectedHost } }
    var pairedHosts: [HostItem] { hosts.filter { $0.paired } }
    var networkHosts: [HostItem] { hosts.filter { !$0.paired } }

    // MARK: Rows

    /// How far back Continue Playing looks
    static let continueWindow: TimeInterval = 30 * 24 * 3600

    /// New on Your PC: games that turned up in the PC's list in the last 14 days, newest first
    static let newOnPCWindow: TimeInterval = 14 * 24 * 60 * 60

    var newOnPCGames: [GameItem] {
        let cutoff = Date().addingTimeInterval(-Self.newOnPCWindow)
        return games
            .compactMap { game -> (GameItem, Date)? in
                guard !game.hidden, game.isInstalled, let seen = GameFirstSeen.date(game), seen >= cutoff else { return nil }
                return (game, seen)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// Playing Now: games running on the PC, started from this device or another one
    var playingGames: [GameItem] {
        games.filter { !$0.hidden && $0.running }
    }

    /// Pinned: the pinned games, in their pinned order
    var pinnedGames: [GameItem] {
        games
            .filter { !$0.hidden && $0.pinned }
            .sorted { ($0.pinIndex ?? 0) < ($1.pinIndex ?? 0) }
    }

    var continueGames: [GameItem] {
        let cutoff = Date().addingTimeInterval(-Self.continueWindow)
        return games
            .filter { !$0.hidden && ($0.running || (effectiveLastPlayed($0).map { $0 >= cutoff } ?? false)) }
            .sorted { a, b in
                if a.running != b.running { return a.running }
                return (effectiveLastPlayed(a) ?? .distantPast) > (effectiveLastPlayed(b) ?? .distantPast)
            }
    }

    /// The Home carousel: the last games played (at most 5). With `orReady`, the first games ready to play
    /// when nothing was played lately (Apple TV, whose Home starts with the carousel)
    func carouselGames(orReady: Bool = false) -> [GameItem] {
        let recent = Array(continueGames.prefix(Self.carouselSize))
        return recent.isEmpty && orReady ? Array(libraryGames.prefix(Self.carouselSize)) : recent
    }

    static let carouselSize = 5

    /// Games hidden on the current PC (managed in Settings → Hidden Games)
    var hiddenGames: [GameItem] {
        games.filter(\.hidden).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Most recent of: played through Starlight, or played on the PC according to Steam
    func effectiveLastPlayed(_ game: GameItem) -> Date? {
        let steamDate = game.steamAppId.flatMap { SteamManager.shared.owned($0)?.lastPlayed }
        switch (game.lastPlayed, steamDate) {
        case let (x?, y?): return max(x, y)
        case let (x?, nil): return x
        case let (nil, y?): return y
        default: return nil
        }
    }

    /// Ready to Play: by name (pinned games have their own row on Home, so they're not put first);
    /// hidden games live in Settings → Hidden Games
    var libraryGames: [GameItem] {
        games.filter { !$0.hidden }.sorted { a, b in
            a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: Actions

    func launch(_ game: GameItem) {
        guard canLaunch(game) else { return }
        onLaunchApp?(game.host, game.app)
    }

    /// Continue Here and Join (Rubylight, a game another device is playing) are part of Pro: without it,
    /// false, and the Pro screen opens
    func canLaunch(_ game: GameItem) -> Bool {
        guard game.playAction == "continue" || game.playAction == "join", !ProStore.isPro else { return true }
        ProStore.shared.ask(.rubylight)
        return false
    }

    func action(_ name: String, _ game: GameItem) {
        // Hidden games follow iCloud: remember the choice made here
        if name == "hide" { StarlightCloud.shared.setHidden(game.id, !game.hidden) }
        onAppAction?(name, game.host, game.app)
    }

    /// An action that came from iCloud: done here, not sent back
    func actionWithoutSync(_ name: String, _ game: GameItem) { onAppAction?(name, game.host, game.app) }
    func hostAction(_ name: String, _ host: HostItem) { onHostAction?(name, host.id) }
    func command(_ name: String) { onCommand?(name) }
}
