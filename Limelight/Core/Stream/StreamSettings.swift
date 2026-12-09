//
//  StreamSettings.swift
//  Starlight
//
//  The stream and controller settings as one value, read from and written to the streaming layer's
//  settings dictionary (MainFrameViewController's keys). Settings and the stream menu use it on every
//  platform, so a setting means the same thing, with the same default and the same rules, everywhere.
//

import Foundation

/// A resolution the streaming layer offers ("1080p", 1920, 1080)
struct StreamResolution: Equatable {
    let label: String
    let width: Int
    let height: Int

    static func list(from settings: [String: Any]) -> [StreamResolution] {
        (settings["resolutions"] as? [[String: Any]] ?? []).compactMap { dict in
            guard let label = dict["label"] as? String,
                  let width = (dict["width"] as? NSNumber)?.intValue,
                  let height = (dict["height"] as? NSNumber)?.intValue else { return nil }
            return StreamResolution(label: label, width: width, height: height)
        }
    }
}

struct StreamSettings: Equatable {
    // Video
    var width = 1920
    var height = 1080
    var framerate = 60
    /// kbps
    var bitrate = 20000
    /// 0 Automatic, 1 H.264, 2 HEVC, 3 AV1
    var codec = 0
    var hdr = false
    var framePacing = false
    // Audio: 2 Stereo, 6 5.1 Surround, 8 7.1 Surround
    var audioConfig = 2
    var audioOnPC = false
    // Controls
    /// Controller Layout: 1 Xbox, 2 DualSense, 3 Nintendo Switch
    var onscreenControls = 1
    var onScreenGamepad = true
    var absoluteTouch = false
    var multiController = true
    var swapABXY = false
    var btMouse = false
    // Other
    var optimizeGames = true
    var statsOverlay = false

    init() {}

    /// Reads the saved settings, with this device's rules applied: a codec it can't decode reads as
    /// Automatic, a frame rate the screen can't show as the fastest it can, HDR only where it's available,
    /// and unknown audio or layout values as the defaults.
    init(_ settings: [String: Any], options: StreamOptions) {
        func int(_ key: String, _ fallback: Int) -> Int { (settings[key] as? NSNumber)?.intValue ?? fallback }
        func bool(_ key: String, _ fallback: Bool) -> Bool { (settings[key] as? NSNumber)?.boolValue ?? fallback }
        width = int("width", 1920)
        height = int("height", 1080)
        framerate = options.valid(framerate: int("framerate", 60))
        bitrate = int("bitrate", 20000)
        codec = options.valid(codec: int("codec", 0))
        hdr = options.valid(hdr: bool("hdr", false), codec: codec)
        framePacing = bool("framePacing", false)
        audioConfig = StreamOptions.valid(audioChannels: int("audioConfig", 2))
        audioOnPC = bool("audioOnPC", false)
        onscreenControls = StreamOptions.valid(layout: int("onscreenControls", 1))
        onScreenGamepad = bool("onScreenGamepad", true)
        absoluteTouch = bool("absoluteTouch", false)
        multiController = bool("multiController", true)
        swapABXY = bool("swapABXY", false)
        btMouse = bool("btMouse", false)
        optimizeGames = bool("optimizeGames", true)
        statsOverlay = bool("statsOverlay", false)
    }

    /// The dictionary to save. The on-screen gamepad is only included when it was switched by hand:
    /// the stream also turns it on and off by itself (touch mode, controllers coming and going).
    func dictionary(includingOnScreenGamepad: Bool) -> [String: Any] {
        var dict: [String: Any] = [
            "width": width,
            "height": height,
            "framerate": framerate,
            "bitrate": bitrate,
            "codec": codec,
            "hdr": hdr,
            "framePacing": framePacing,
            "audioConfig": audioConfig,
            "audioOnPC": audioOnPC,
            "onscreenControls": onscreenControls,
            "absoluteTouch": absoluteTouch,
            "multiController": multiController,
            "swapABXY": swapABXY,
            "btMouse": btMouse,
            "optimizeGames": optimizeGames,
            "statsOverlay": statsOverlay,
        ]
        if includingOnScreenGamepad {
            dict["onScreenGamepad"] = onScreenGamepad
        }
        return dict
    }
}
