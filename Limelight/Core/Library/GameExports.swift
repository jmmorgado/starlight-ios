//
//  GameExports.swift
//  Starlight (shared)
//
//  Which games each system surface shows, chosen in one place: iPhone and iPad's Spotlight, the Apple TV's
//  Top Shelf (and later widgets or other platforms).
//

import Foundation

enum GameExports {
    /// Spotlight: every game on a PC that isn't hidden
    static func searchable(_ games: [GameItem]) -> [GameItem] {
        games.filter { $0.isInstalled && !$0.hidden }
    }

    /// A shelf of games (Top Shelf): Pinned, then the Home carousel's games that aren't pinned (no game twice),
    /// games on a PC only, at most 12 each
    static func shelf(_ library: LibraryStore) -> [(title: String, games: [GameItem])] {
        let pinned = Array(library.pinnedGames.filter(\.isInstalled).prefix(12))
        let pinnedIDs = Set(pinned.map(\.id))
        let carousel = Array(library.carouselGames(orReady: true)
            .filter { $0.isInstalled && !pinnedIDs.contains($0.id) }
            .prefix(12))
        let sections: [(String, [GameItem])] = [("Pinned", pinned), ("Continue Playing", carousel)]
        return sections.filter { !$0.1.isEmpty }
    }

    /// Steam's 16:9 capsule for a game, when it's on Steam
    /// A 16:9-friendly picture by its web address: Steam's capsule for Steam games, otherwise the SteamGridDB
    /// hero shown in the app (its address is kept next to the cached file)
    static func wideImageURL(_ game: GameItem) -> String? {
        // Steam's and SteamGridDB's artwork come with Pro
        guard ProStore.isPro else { return nil }
        if let id = game.steamAppId {
            return "https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/\(id)/capsule_616x353.jpg"
        }
        return SteamGridDBManager.shared().sourceURL(appName: game.name, kind: SteamGridDBKindHero)
    }
}
