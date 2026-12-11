//
//  StreamGuests.swift
//  Starlight (iPhone, iPad and Apple TV)
//
//  Rubylight's guests as the PC sends them (GET /session/guests), read the same way by every stream menu:
//  who asks to join, who plays with you and what they may do.
//

import Foundation

struct StreamGuest: Identifiable, Equatable {
    let id: String
    let name: String
    var permission: String
    var waiting: Bool
    var streaming: Bool
}

struct StreamGuests: Equatable {
    /// The PC offers guests and this device may manage them (it plays the game)
    var manage = false
    /// Asking to join
    var waiting: [StreamGuest] = []
    /// Playing with you
    var joined: [StreamGuest] = []

    init() {}

    init(_ info: [String: Any]) {
        func id(_ value: Any?) -> String? {
            if let n = value as? NSNumber { return n.stringValue }
            if let s = value as? String, !s.isEmpty { return s }
            return nil
        }
        manage = (info["manage"] as? NSNumber)?.boolValue ?? false
        waiting = (info["waiting"] as? [[String: Any]] ?? []).compactMap {
            guard let gid = id($0["id"]) else { return nil }
            return StreamGuest(id: gid, name: $0["name"] as? String ?? "A device", permission: "",
                               waiting: true, streaming: false)
        }
        joined = (info["guests"] as? [[String: Any]] ?? []).compactMap {
            guard let gid = id($0["id"]) else { return nil }
            return StreamGuest(id: gid, name: $0["name"] as? String ?? "A device",
                               permission: $0["permission"] as? String ?? "controller",
                               waiting: false, streaming: ($0["streaming"] as? NSNumber)?.boolValue ?? false)
        }
    }

    /// What a guest may do, in the order the menu steps through them
    static let permissions = ["view", "controller", "controller-keyboard-mouse"]

    static func permissionName(_ permission: String) -> String {
        switch permission {
        case "view": return "View Only"
        case "controller-keyboard-mouse": return "Controller, Keyboard & Mouse"
        default: return "Controller"
        }
    }

    /// The permission `delta` steps from `permission` (wrapping round)
    static func permission(_ permission: String, moved delta: Int) -> String {
        let current = permissions.firstIndex(of: permission) ?? 1
        return permissions[(current + delta + permissions.count) % permissions.count]
    }
}

/// Someone new asking to join (the menu then opens on Guests)
struct StreamGuestRequests {
    private var seen = Set<String>()

    mutating func arrived(_ guests: StreamGuests) -> Bool {
        let ids = guests.waiting.map(\.id)
        let new = Set(ids).subtracting(seen)
        seen.formUnion(ids)
        return guests.manage && !new.isEmpty
    }
}
