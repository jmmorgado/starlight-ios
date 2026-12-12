//
//  ContentProvider.swift
//  Starlight Top Shelf
//
//  The games on the Apple TV's Top Shelf, when Starlight is in the top row of the Home Screen: Pinned and
//  the Home carousel, as the app last saw them (TVTopShelf in the app writes them to a Keychain item the
//  two share). Play starts the game; selecting it opens its page.
//

import Foundation
import Security
import TVServices

/// A fixed Objective-C name, so Info.plist's NSExtensionPrincipalClass doesn't depend on the module's name
@objc(StarlightTopShelfContentProvider)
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
        let group = Self.sharedGroup()
        // Called (1): if nothing else is reported, the extension stopped before the end
        Self.report(group: group, status: 1, items: 0)
        let (shelf, status) = Self.read(group: group)
        var seen = Set<String>()
        let sections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>] = (shelf?.sections ?? []).compactMap { section in
            // An identifier only once on the whole shelf
            let items = section.items.filter { seen.insert($0.id).inserted }.map { entry -> TVTopShelfSectionedItem in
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
        Self.report(group: group, status: status, items: seen.count)
        // Temporary test (builds 62–66): one item that's always there, whose title says what the extension read.
        // Seeing it on the Home Screen proves the system runs the extension; its title shows whether the
        // shared Keychain item could be read (status 0) or not (the error code)
        let test = TVTopShelfSectionedItem(identifier: "starlight-topshelf-test")
        test.title = "Top Shelf Test · status \(status) · \(seen.count) games · \(group == nil ? "no group" : "group ok")"
        test.imageShape = .hdtv
        // With a picture: the system may leave out items without one (a public Steam header)
        if let image = URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/1903340/header.jpg") {
            test.setImageURL(image, for: .screenScale1x)
            test.setImageURL(image, for: .screenScale2x)
        }
        if let url = URL(string: "starlight://") { test.displayAction = TVTopShelfAction(url: url) }
        let testSection = TVTopShelfItemCollection(items: [test])
        testSection.title = "Starlight"
        completionHandler(TVTopShelfSectionedContent(sections: [testSection] + sections))
    }

    /// The group the app and the extension share: TEAM.<app's bundle ID>.shared. The team comes from this
    /// extension's own Keychain group (an item it adds once), so it doesn't depend on a build setting.
    private static func sharedGroup() -> String? {
        guard let bundleID = Bundle.main.bundleIdentifier, bundleID.hasSuffix(".topshelf") else { return nil }
        let appID = String(bundleID.dropLast(".topshelf".count))
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelfProbe",
            kSecAttrAccount as String: "team"
        ]
        var result: AnyObject?
        var status = SecItemCopyMatching(probe.merging([kSecReturnAttributes as String: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound {
            status = SecItemAdd(probe.merging([kSecReturnAttributes as String: true,
                                               kSecValueData as String: Data()]) { $1 } as CFDictionary, &result)
        }
        if status == errSecSuccess, let attributes = result as? [String: Any],
           let own = attributes[kSecAttrAccessGroup as String] as? String,
           let team = own.split(separator: ".").first {
            return "\(team).\(appID).shared"
        }
        // Else the value written at build time
        if let group = Bundle.main.object(forInfoDictionaryKey: "StarlightSharedKeychainGroup") as? String,
           !group.isEmpty, !group.hasPrefix("."), !group.contains("$") {
            return group
        }
        return nil
    }

    /// The Keychain item the app writes, in the group the two share
    private static func read(group: String?) -> (Shelf?, OSStatus) {
        guard let group = group else { return (nil, errSecMissingEntitlement) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelf",
            kSecAttrAccount as String: "games",
            kSecAttrAccessGroup as String: group,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return (nil, status) }
        guard let shelf = try? JSONDecoder().decode(Shelf.self, from: data) else { return (nil, errSecDecode) }
        return (shelf, status)
    }

    /// What the extension found, for Settings › About in the app (it shows whether the Top Shelf read the games)
    private static func report(group: String?, status: OSStatus, items: Int) {
        guard let group = group,
              let data = try? JSONSerialization.data(withJSONObject: ["at": Date().timeIntervalSince1970,
                                                                      "status": Int(status), "items": items]) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "StarlightTopShelf",
            kSecAttrAccount as String: "seen",
            kSecAttrAccessGroup as String: group
        ]
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
    }
}
