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

    /// A shelf of games (Top Shelf): Continue Playing, then Pinned, games on a PC only, at most 12 each
    static func shelf(_ library: LibraryStore) -> [(title: String, games: [GameItem])] {
        let sections: [(String, [GameItem])] = [("Continue Playing", library.continueGames),
                                                ("Pinned", library.pinnedGames)]
        return sections.compactMap { title, games in
            let ready = Array(games.filter(\.isInstalled).prefix(12))
            return ready.isEmpty ? nil : (title, ready)
        }
    }

    /// Steam's 16:9 capsule for a game, when it's on Steam
    static func wideImageURL(_ game: GameItem) -> String? {
        game.steamAppId.map {
            "https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/\($0)/capsule_616x353.jpg"
        }
    }
}
