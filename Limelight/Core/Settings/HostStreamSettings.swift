//
//  HostStreamSettings.swift
//  Starlight (shared)
//
//  A PC's own stream settings (iPhone and iPad's per-PC settings): the video and Host values kept for one PC,
//  on top of the shared ones. Stored in UserDefaults ("StarlightHostStreamSettings", by PC UUID).
//

import Foundation

@objc(StarlightHostStreamSettings)
final class HostStreamSettings: NSObject {
    private static let key = "StarlightHostStreamSettings"

    /// The settings a PC can have of its own: the video ones and the Host ones
    @objc static let keys = ["width", "height", "framerate", "bitrate", "codec", "hdr", "framePacing",
                             "optimizeGames", "audioOnPC", "audioConfig"]

    /// The PC's own values (nil: it uses the shared ones)
    @objc static func overrides(_ hostUUID: String?) -> [String: Any]? {
        guard let hostUUID, !hostUUID.isEmpty else { return nil }
        return UserDefaults.standard.dictionary(forKey: key)?[hostUUID] as? [String: Any]
    }

    /// Turns a PC's own settings on (starting from `values`) or off (nil)
    @objc static func setOverrides(_ values: [String: Any]?, host hostUUID: String?) {
        guard let hostUUID, !hostUUID.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        if let values {
            var mine: [String: Any] = [:]
            for k in keys where values[k] != nil {
                mine[k] = values[k]
            }
            all[hostUUID] = mine
        } else {
            all.removeValue(forKey: hostUUID)
        }
        UserDefaults.standard.set(all, forKey: key)
    }

    /// The shared values with the PC's own on top, and whether it has its own ("hostOwnSettings")
    @objc static func merged(_ shared: [String: Any], host hostUUID: String?) -> [String: Any] {
        var values = shared
        let mine = overrides(hostUUID)
        values.merge(mine ?? [:]) { $1 }
        values["hostOwnSettings"] = mine != nil
        return values
    }

    /// Of the values saved on a PC with its own settings, those that stay shared (controls, overlay…)
    @objc static func sharedPart(of values: [String: Any], into shared: [String: Any]) -> [String: Any] {
        var result = shared
        for (k, v) in values where !keys.contains(k) {
            result[k] = v
        }
        return result
    }
}
