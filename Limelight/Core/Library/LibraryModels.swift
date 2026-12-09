//
//  LibraryModels.swift
//  Starlight
//
//  The PCs and games as the app knows them, on every platform (no interface here).
//

import Foundation

struct HostItem: Identifiable, Equatable {
    let id: String
    let name: String
    let online: Bool
    let paired: Bool
    let showHidden: Bool
    let permissionDenied: Bool
    let address: String
    /// Settings → Refresh Games in progress, and whether the last one failed
    let refreshing: Bool
    let refreshFailed: Bool
    /// Connecting: finding out whether the PC is there, waking it, or talking to it (background work)
    let busy: Bool
    /// The streaming host software when Starlight knows it ("Rubylight"), and the extras it offers this device
    let server: String
    let serverVersion: String
    let features: [String]
    /// The PC has stream settings of its own
    let ownSettings: Bool

    init?(_ dict: [String: Any]) {
        guard let uuid = dict["uuid"] as? String else { return nil }
        id = uuid
        name = dict["name"] as? String ?? "PC"
        online = dict["online"] as? Bool ?? false
        paired = dict["paired"] as? Bool ?? false
        showHidden = dict["showHidden"] as? Bool ?? false
        permissionDenied = dict["permissionDenied"] as? Bool ?? false
        address = dict["address"] as? String ?? ""
        server = dict["server"] as? String ?? ""
        serverVersion = dict["serverVersion"] as? String ?? ""
        features = dict["features"] as? [String] ?? []
        ownSettings = dict["ownSettings"] as? Bool ?? false
        refreshing = dict["refreshing"] as? Bool ?? false
        refreshFailed = dict["refreshFailed"] as? Bool ?? false
        busy = dict["busy"] as? Bool ?? false
    }
}

struct GameItem: Identifiable, Equatable {
    let id: String
    let host: String
    let app: String
    let name: String
    let hostName: String
    let running: Bool
    let pinIndex: Int?
    let hidden: Bool
    let gridPath: String?
    let heroPath: String?
    let logoPath: String?
    let lastPlayed: Date?
    let artStamp: Double
    /// Steam appid, from the Vibepollo UUID (nil for non-Steam apps)
    let steamAppId: Int?
    /// The app's UUID on the PC (Vibepollo), when it sends one
    let uuid: String?
    /// Rubylight: the device the running game is on ("this device", "iPhone do João"…), nil elsewhere
    let runningOn: String?
    /// Rubylight: the main button for the running game, "resume", "continue" (Continue here) or "join"
    let playAction: String?

    /// The main button's title
    var playTitle: String {
        switch playAction {
        case "join": return "Join"
        case "continue": return "Continue Here"
        default: return running ? "Resume" : "Play"
        }
    }

    /// The green badge: on Rubylight the device it runs on, elsewhere the PC
    var runningBadge: String { "Running on " + (runningOn ?? "PC") }

    /// Rubylight, another device streams it: Join is the main button, Continue here goes in •••
    var canContinueHere: Bool { playAction == "join" }

    /// Identifies the game on its PC across app-list refreshes: the UUID, else the app id
    var stableKey: String { uuid ?? app }

    var pinned: Bool { pinIndex != nil }

    /// On a PC (streamable), as opposed to a Steam game you own that isn't installed
    var isInstalled: Bool { !host.isEmpty }

    static func steamOnly(appid: Int, name: String) -> GameItem {
        GameItem(["host": "", "app": "steam-\(appid)", "name": name.isEmpty ? "Steam game \(appid)" : name,
                  "steamAppId": appid])!
    }

    init?(_ dict: [String: Any]) {
        guard let host = dict["host"] as? String,
              let app = dict["app"] as? String,
              let name = dict["name"] as? String else { return nil }
        self.host = host
        self.app = app
        self.name = name
        id = "\(host)|\(app)"
        hostName = dict["hostName"] as? String ?? ""
        running = dict["running"] as? Bool ?? false
        hidden = dict["hidden"] as? Bool ?? false
        if let index = dict["pinIndex"] as? Int, index >= 0 {
            pinIndex = index
        } else {
            pinIndex = nil
        }
        gridPath = GameItem.nonEmpty(dict["gridPath"])
        heroPath = GameItem.nonEmpty(dict["heroPath"])
        logoPath = GameItem.nonEmpty(dict["logoPath"])
        artStamp = (dict["artStamp"] as? NSNumber)?.doubleValue ?? 0
        uuid = GameItem.nonEmpty(dict["uuid"])
        runningOn = GameItem.nonEmpty(dict["runningOn"])
        playAction = GameItem.nonEmpty(dict["playAction"])
        let steamId = (dict["steamAppId"] as? NSNumber)?.intValue ?? 0
        steamAppId = steamId > 0 ? steamId : nil
        if let seconds = dict["lastPlayed"] as? Double, seconds > 0 {
            lastPlayed = Date(timeIntervalSince1970: seconds)
        } else {
            lastPlayed = nil
        }
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }
}

/// When Starlight first saw each game on each PC (by PC and app UUID): Vibepollo doesn't say when an app was added.
/// The first time a PC's list is seen (including the first run of this version) its games count as already known,
/// so New on Your PC doesn't start out full.
enum GameFirstSeen {
    private static let key = "StarlightFirstSeen"
    private static var cache: [String: [String: Double]]?

    private static func load() -> [String: [String: Double]] {
        if let cache = cache { return cache }
        let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]] ?? [:]
        cache = stored
        return stored
    }

    static func record(_ games: [GameItem]) {
        let installed = games.filter(\.isInstalled)
        guard !installed.isEmpty else { return }
        var all = load()
        var changed = false
        let now = Date().timeIntervalSince1970
        for (host, list) in Dictionary(grouping: installed, by: \.host) {
            if var seen = all[host] {
                for game in list where seen[game.stableKey] == nil {
                    seen[game.stableKey] = now
                    changed = true
                }
                all[host] = seen
            } else {
                // 0: known from before, never "new"
                all[host] = Dictionary(list.map { ($0.stableKey, 0.0) }, uniquingKeysWith: { first, _ in first })
                changed = true
            }
        }
        if changed {
            cache = all
            UserDefaults.standard.set(all, forKey: key)
        }
    }

    static func date(_ game: GameItem) -> Date? {
        guard let seconds = load()[game.host]?[game.stableKey], seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
