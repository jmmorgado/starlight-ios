//
//  TVTopShelf.swift
//  Starlight (Apple TV)
//
//  What the Top Shelf extension shows: Continue Playing and Pinned, with the games on the PC. Written to a
//  Keychain item that the app and the extension share (each Apple TV user has their own), and the system is
//  told to ask the extension again.
//

import Foundation
import Security
import TVServices

enum TVTopShelf {
    private struct Shelf: Encodable, Equatable {
        struct Item: Encodable, Equatable {
            let id: String
            let title: String
            let image: String?
            /// Play on the remote: starts the game (starlight://launch)
            let play: String
            /// Select: opens the game's page (starlight://game)
            let open: String
        }
        struct Section: Encodable, Equatable {
            let title: String
            let items: [Item]
        }
        let sections: [Section]
    }

    private static var last: Shelf?

    static func update(_ library: LibraryStore) {
        func items(_ games: [GameItem]) -> [Shelf.Item] {
            games.filter(\.isInstalled).prefix(12).compactMap { game in
                var components = URLComponents()
                components.scheme = "starlight"
                components.host = "launch"
                components.queryItems = [URLQueryItem(name: "host", value: game.host),
                                         URLQueryItem(name: "app", value: game.app)]
                guard let play = components.url?.absoluteString else { return nil }
                // Steam's 16:9 capsule, when the game is on Steam
                let image = game.steamAppId.map {
                    "https://shared.cloudflare.steamstatic.com/store_item_assets/steam/apps/\($0)/capsule_616x353.jpg"
                }
                var page = URLComponents()
                page.scheme = "starlight"
                page.host = "game"
                page.queryItems = [URLQueryItem(name: "id", value: game.id)]
                return Shelf.Item(id: game.id, title: game.name, image: image, play: play,
                                  open: page.url?.absoluteString ?? "starlight://")
            }
        }
        var sections: [Shelf.Section] = []
        let recent = items(library.continueGames)
        if !recent.isEmpty { sections.append(Shelf.Section(title: "Continue Playing", items: recent)) }
        let pinned = items(library.pinnedGames)
        if !pinned.isEmpty { sections.append(Shelf.Section(title: "Pinned", items: pinned)) }
        let shelf = Shelf(sections: sections)
        guard shelf != last else { return }
        last = shelf
        guard let data = try? JSONEncoder().encode(shelf) else { return }
        if write(data) {
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    private static func write(_ data: Data) -> Bool {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StarlightSharedKeychainGroup") as? String,
              !group.isEmpty, !group.hasPrefix(".") else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelf",
            kSecAttrAccount as String: "games",
            kSecAttrAccessGroup as String: group
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        return status == errSecSuccess
    }
}
