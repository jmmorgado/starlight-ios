//
//  TVTopShelf.swift
//  Starlight (Apple TV)
//
//  What the Top Shelf extension shows: Pinned, then the Home carousel (no game twice), games on the PC. Written to a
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
    /// How the last update went (games shared with the Top Shelf, or what went wrong)
    private static var written = "Not Updated Yet"

    /// For Settings › About: what the app shared, and whether the Top Shelf extension read it (it reports
    /// back in the same shared Keychain group)
    static var status: String {
        guard let seen = readSeen() else { return written + " · Not Read Yet" + extensionProblem }
        if seen.status == 1 { return written + " · Stopped While Reading" }
        if seen.status != 0 { return written + " · Read Failed (\(seen.status))" }
        let time = DateFormatter.localizedString(from: seen.at, dateStyle: .none, timeStyle: .short)
        return written + " · Read \(seen.items) at \(time)"
    }

    /// What's wrong with the extension in the app, if anything (it isn't there, or it shares another group)
    private static var extensionProblem: String {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil),
              let appex = items.first(where: { $0.pathExtension == "appex" }),
              let bundle = Bundle(url: appex) else { return " · No Extension" }
        if bundle.executableURL.map({ FileManager.default.fileExists(atPath: $0.path) }) != true {
            return " · Extension Incomplete"
        }
        let group = bundle.object(forInfoDictionaryKey: "StarlightSharedKeychainGroup") as? String
        if group != sharedGroup { return " · Other Group (\(group ?? "none"))" }
        return ""
    }

    private static func readSeen() -> (at: Date, status: Int, items: Int)? {
        guard let group = sharedGroup else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelf",
            kSecAttrAccount as String: "seen",
            kSecAttrAccessGroup as String: group,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (Date(timeIntervalSince1970: json["at"] as? Double ?? 0), json["status"] as? Int ?? 0,
                json["items"] as? Int ?? 0)
    }

    private static var sharedGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StarlightSharedKeychainGroup") as? String,
              !group.isEmpty, !group.hasPrefix(".") else { return nil }
        return group
    }

    /// Games whose SteamGridDB picture address is being looked up (pictures cached before addresses were kept)
    private static var resolving = Set<String>()

    static func update(_ library: LibraryStore) {
        // Which games: Core (GameExports); the links: Core (DeepLink)
        let shelfGames = GameExports.shelf(library)
        for game in shelfGames.flatMap(\.games) where GameExports.wideImageURL(game) == nil && !resolving.contains(game.name) {
            resolving.insert(game.name)
            SteamGridDBManager.shared().resolveSourceURL(appName: game.name, kind: SteamGridDBKindHero) { [weak library] url in
                // Found: the shelf again, now with the picture (once per game per launch)
                if url != nil, let library { update(library) }
            }
        }
        let sections = shelfGames.map { section in
            Shelf.Section(title: section.title, items: section.games.compactMap { game in
                guard let play = DeepLink.launchURL(host: game.host, app: game.app) else { return nil }
                return Shelf.Item(id: game.id, title: game.name, image: GameExports.wideImageURL(game), play: play,
                                  open: DeepLink.gameURL(id: game.id) ?? "starlight://")
            })
        }
        let shelf = Shelf(sections: sections)
        guard shelf != last else { return }
        last = shelf
        guard let data = try? JSONEncoder().encode(shelf) else { return }
        let count = shelf.sections.reduce(0) { $0 + $1.items.count }
        let result = write(data)
        if result == errSecSuccess {
            written = count == 0 ? "No Games" : "\(count) Games"
            TVTopShelfContentProvider.topShelfContentDidChange()
        } else {
            written = "Not Shared (\(result))"
            last = nil
        }
    }

    private static func write(_ data: Data) -> OSStatus {
        guard let group = sharedGroup else { return errSecMissingEntitlement }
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
        return status
    }
}
