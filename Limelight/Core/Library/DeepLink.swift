//
//  DeepLink.swift
//  Starlight (shared)
//
//  starlight:// links, read and written in one place for every device:
//  - starlight://launch?host=<PC UUID or name>&app=<app ID or name>  starts a game (Shortcuts, pinned games,
//    the Apple TV's Top Shelf Play button)
//  - starlight://game?id=<game ID>  opens a game's page (the Apple TV's Top Shelf)
//

import Foundation

@objc(StarlightDeepLink)
final class DeepLink: NSObject {
    @objc(StarlightDeepLinkKind) enum Kind: Int { case launch, game }

    @objc let kind: Kind
    /// launch: the PC (UUID or name) and the app (ID or name); either may be missing in a bad link
    @objc let host: String?
    @objc let app: String?
    /// game: the game's ID
    @objc let gameId: String?

    private init(kind: Kind, host: String? = nil, app: String? = nil, gameId: String? = nil) {
        self.kind = kind
        self.host = host
        self.app = app
        self.gameId = gameId
    }

    /// nil for anything that isn't a starlight://launch or starlight://game link
    @objc static func parse(_ url: URL) -> DeepLink? {
        guard url.scheme?.lowercased() == "starlight" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host?.lowercased() {
        case "game":
            return DeepLink(kind: .game, gameId: items.first?.value)
        case "launch":
            var host: String?
            var app: String?
            for item in items {
                switch item.name.lowercased() {
                case "host", "pc": host = item.value
                case "app", "game": app = item.value
                default: break
                }
            }
            return DeepLink(kind: .launch, host: host, app: app)
        default:
            return nil
        }
    }

    /// starlight://launch?host=…&app=…
    @objc static func launchURL(host: String?, app: String?) -> String? {
        launch([URLQueryItem(name: "host", value: host), URLQueryItem(name: "app", value: app)])
    }

    /// starlight://launch?host=…&app=…&name=… (the name is informational, to make links readable in Shortcuts)
    @objc static func launchURL(host: String?, app: String?, name: String?) -> String? {
        launch([URLQueryItem(name: "host", value: host), URLQueryItem(name: "app", value: app),
                URLQueryItem(name: "name", value: name)])
    }

    private static func launch(_ items: [URLQueryItem]) -> String? {
        var components = URLComponents()
        components.scheme = "starlight"
        components.host = "launch"
        components.queryItems = items
        return components.url?.absoluteString
    }

    /// starlight://game?id=…
    @objc static func gameURL(id: String) -> String? {
        var components = URLComponents()
        components.scheme = "starlight"
        components.host = "game"
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url?.absoluteString
    }
}
