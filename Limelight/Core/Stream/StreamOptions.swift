//
//  StreamOptions.swift
//  Starlight
//
//  The stream choices this device can use (resolution, frame rate, bitrate, codec, HDR, audio, layout),
//  shared by every screen that shows them: Settings and the stream menu, on every platform. The lists and
//  names come from the settings definition (Core/Settings/StreamSettings.json); the rules for this device are here.
//

import Foundation
import UIKit
import AVFoundation
import VideoToolbox

/// Moonlight's recommended bitrate (from Moonlight Qt): a factor per resolution (interpolated between the
/// table's rows), times the frame rate over 30 (not linear above 60 fps), at most 100 Mbps. In kbps.
enum StreamBitrate {
    private static let table: [(pixels: Int, factor: Double)] = [
        (640 * 360, 1), (854 * 480, 2), (1280 * 720, 5), (1920 * 1080, 10), (2560 * 1440, 20), (3840 * 2160, 40),
    ]

    static func recommended(width: Int, height: Int, fps: Int) -> Int {
        let frameRateFactor = (fps <= 60 ? Double(fps) : (Double(fps) / 60).squareRoot() * 60) / 30
        let pixels = width * height
        var resolutionFactor = table.last!.factor
        for (i, row) in table.enumerated() where pixels <= row.pixels {
            if pixels == row.pixels || i == 0 {
                resolutionFactor = row.factor
            } else {
                let previous = table[i - 1]
                resolutionFactor = Double(pixels - previous.pixels) / Double(row.pixels - previous.pixels)
                    * (row.factor - previous.factor) + previous.factor
            }
            break
        }
        return min(Int((resolutionFactor * frameRateFactor).rounded()) * 1000, 100_000)
    }

    /// The bitrates to choose from: 5 Mbps, then 10 to 300 in steps of 10, plus the recommended one and any
    /// other value in use. In kbps.
    static func options(recommended: Int, keeping others: [Int] = []) -> [Int] {
        let steps = SettingsSchema.shared.bitrateSteps
        return Array(Set(steps + [recommended] + others.filter { $0 > 0 })).sorted()
    }
}

/// The stream options and their rules, in one place for Settings and the stream menu: what can be chosen,
/// what it's called, and what this device supports.
struct StreamOptions: Equatable {
    /// Highest frame rate the screen shows, and what the device decodes in hardware / shows (read from the settings)
    var maxFramerate = 60
    var hevcSupported = true
    var av1Supported = true
    var hdrSupported = true

    init() {}

    /// Reads the device's capabilities from the settings dictionary (maxFramerate, hevcSupported, av1Supported,
    /// hdrSupported)
    init(_ settings: [String: Any]) {
        maxFramerate = (settings["maxFramerate"] as? NSNumber)?.intValue ?? 60
        hevcSupported = (settings["hevcSupported"] as? NSNumber)?.boolValue ?? true
        av1Supported = (settings["av1Supported"] as? NSNumber)?.boolValue ?? true
        hdrSupported = (settings["hdrSupported"] as? NSNumber)?.boolValue ?? true
    }

    /// What this device can show, as Moonlight's settings check it: codecs decoded in hardware, HDR (HEVC in
    /// hardware and an HDR10 screen) and the screen's highest frame rate
    static func device() -> StreamOptions {
        var options = StreamOptions()
        options.hevcSupported = VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
        options.av1Supported = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
        options.hdrSupported = options.hevcSupported && AVPlayer.availableHDRModes.contains(.hdr10)
        options.maxFramerate = UIScreen.main.maximumFramesPerSecond
        return options
    }

    // MARK: Frame rate

    static var allFramerates: [Int] { SettingsSchema.shared.values(.framerate) }
    /// 120 FPS only on a screen that goes above 60 Hz
    var framerates: [Int] { Self.allFramerates.filter { $0 <= max(maxFramerate, 60) } }
    func supports(framerate: Int) -> Bool { framerates.contains(framerate) }
    /// A frame rate this screen can't show becomes the fastest it can
    func valid(framerate: Int) -> Int { supports(framerate: framerate) ? framerate : (framerates.last ?? 60) }

    // MARK: Video codec (0 Automatic, 1 H.264, 2 HEVC, 3 AV1)

    static var allCodecs: [Int] { SettingsSchema.shared.values(.codec) }
    static func codecName(_ codec: Int) -> String { SettingsSchema.shared.label(.codec, codec) ?? "Automatic" }
    /// Automatic and H.264 always; HEVC and AV1 when decoded in hardware
    var codecs: [Int] { [0, 1] + (hevcSupported ? [2] : []) + (av1Supported ? [3] : []) }
    func supports(codec: Int) -> Bool { codecs.contains(codec) }
    /// A codec this device can't decode becomes Automatic
    func valid(codec: Int) -> Int { supports(codec: codec) ? codec : 0 }

    // MARK: HDR

    /// HDR needs a device that shows it and a codec other than H.264 (it streams in 10-bit HEVC or AV1)
    func hdrAvailable(codec: Int) -> Bool { hdrSupported && codec != 1 }
    func valid(hdr: Bool, codec: Int) -> Bool { hdr && hdrAvailable(codec: codec) }

    // MARK: Bitrate (kbps)

    static func recommendedBitrate(width: Int, height: Int, framerate: Int) -> Int {
        StreamBitrate.recommended(width: width, height: height, fps: framerate)
    }
    static func bitrates(recommended: Int, keeping others: [Int] = []) -> [Int] {
        StreamBitrate.options(recommended: recommended, keeping: others)
    }
    static func bitrateLabel(_ kbps: Int) -> String { String(format: "%g Mbps", Double(kbps) / 1000) }

    // MARK: Audio channels

    static var audioChannels: [Int] { SettingsSchema.shared.values(.audioChannels) }
    static func audioName(_ channels: Int) -> String { SettingsSchema.shared.label(.audioChannels, channels) ?? "Stereo" }
    static func valid(audioChannels channels: Int) -> Int { audioChannels.contains(channels) ? channels : 2 }

    // MARK: Controller Layout (1 Xbox, 2 DualSense, 3 Nintendo Switch)

    static var layouts: [Int] { SettingsSchema.shared.values(.controllerLayout) }
    static func layoutName(_ layout: Int) -> String { SettingsSchema.shared.label(.controllerLayout, layout) ?? "Xbox" }
    static func valid(layout: Int) -> Int { layouts.contains(layout) ? layout : 1 }
}

/// For Moonlight's Objective-C settings code: the same rules as Settings and the stream menu
@objc(StarlightStreamRules)
final class StreamRules: NSObject {
    /// `values` (StreamSettings keys) with this device's rules applied
    @objc static func normalized(_ values: [String: Any]) -> [String: Any] {
        StreamSettings(values, options: .device()).dictionary(includingOnScreenGamepad: false)
    }
}
