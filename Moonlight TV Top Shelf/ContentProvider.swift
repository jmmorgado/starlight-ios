//
//  ContentProvider.swift
//  Starlight Top Shelf
//
//  The games on the Apple TV's Top Shelf, when Starlight is in the top row of the Home Screen: Continue
//  Playing and Pinned, as the app last saw them (TVTopShelf in the app writes them to a Keychain item the
//  two share). Play starts the game; selecting it opens Starlight.
//

import Foundation
import Security
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    private struct Shelf: Decodable {
        struct Item: Decodable {
            let id: String
            let title: String
            let image: String?
            let play: String
            let open: String
        }
        struct Section: Decodable {
            let title: String
            let items: [Item]
        }
        let sections: [Section]
    }

    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        guard let shelf = Self.read(), !shelf.sections.isEmpty else {
            completionHandler(nil)
            return
        }
        let sections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>] = shelf.sections.compactMap { section in
            let items = section.items.map { entry -> TVTopShelfSectionedItem in
                let item = TVTopShelfSectionedItem(identifier: entry.id)
                item.title = entry.title
                item.imageShape = .hdtv
                if let image = entry.image, let url = URL(string: image) {
                    item.setImageURL(url, for: .screenScale1x)
                    item.setImageURL(url, for: .screenScale2x)
                }
                if let url = URL(string: entry.play) { item.playAction = TVTopShelfAction(url: url) }
                if let url = URL(string: entry.open) { item.displayAction = TVTopShelfAction(url: url) }
                return item
            }
            guard !items.isEmpty else { return nil }
            let collection = TVTopShelfItemCollection(items: items)
            collection.title = section.title
            return collection
        }
        completionHandler(sections.isEmpty ? nil : TVTopShelfSectionedContent(sections: sections))
    }

    /// The Keychain item the app writes, in the group the two share (Info.plist: StarlightSharedKeychainGroup)
    private static func read() -> Shelf? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StarlightSharedKeychainGroup") as? String,
              !group.isEmpty else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelf",
            kSecAttrAccount as String: "games",
            kSecAttrAccessGroup as String: group,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Shelf.self, from: data)
    }
}
