//
//  ArtworkRequests.swift
//  Starlight (shared)
//
//  The Edit Artwork screen's requests (search SteamGridDB, list images, choose a match or an image), answered
//  the same way on every device.
//

import Foundation

@objc(StarlightArtworkRequests)
final class ArtworkRequests: NSObject {
    @objc static func handle(_ action: String, params: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let sgdb = SteamGridDBManager.shared()
        let name = params["name"] as? String ?? ""
        switch action {
        case "info":
            let match = sgdb.match(forAppName: name)
            reply(["configured": sgdb.isConfigured(),
                   "matchId": match?["id"].map { "\($0)" } ?? "",
                   "matchName": match?["name"] ?? ""])
        case "search":
            sgdb.searchGames(params["term"] as? String ?? "") { results in
                reply(results != nil ? ["results": results!] : ["error": true])
            }
        case "options":
            sgdb.artworkOptions(forAppName: name, kind: params["kind"] as? String ?? SteamGridDBKindGrid) { options in
                reply(options != nil ? ["options": options!] : ["error": true])
            }
        case "setMatch":
            sgdb.setMatch(forAppName: name, gameId: params["gameId"] as? String ?? "",
                                    gameName: params["gameName"] as? String ?? "") { ok in
                reply(["ok": ok])
            }
        case "setImage":
            sgdb.setArtwork(forAppName: name, kind: params["kind"] as? String ?? SteamGridDBKindGrid,
                                      url: params["url"] as? String ?? "") { ok in
                reply(["ok": ok])
            }
        default:
            reply([:])
        }
    }
}
