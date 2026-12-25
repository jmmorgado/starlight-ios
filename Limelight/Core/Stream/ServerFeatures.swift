//
//  ServerFeatures.swift
//  Starlight
//
//  What the PC's server offers this device (Rubylight extras) and what the connected controller can do.
//

import Foundation
import GameController

/// An extra a PC's server offers this device, with what it does (Settings › Stream Settings › This PC)
struct ServerFeature: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let detail: String
    /// The PC has it on for this device (otherwise shown greyed, with where to turn it on)
    let enabled: Bool

    /// Beside the title when this device doesn't have it: where it's off
    var note: String? {
        if !ProStore.isPro { return "Pro" }
        return enabled ? nil : "Off on the PC"
    }

    /// Rubylight's extras that Starlight uses, on or off on this PC
    static func offered(by host: HostItem) -> [ServerFeature] {
        let has = { (feature: String) in host.features.contains(feature) }
        return [
            ServerFeature(id: "continue", title: "Continue Here", symbol: "arrow.down.forward.and.arrow.up.backward",
                detail: "Moves a game another of your devices is playing to this one. The game gets a screen of its own on the PC, at this device's resolution, and the other device's stream ends. Handoff uses it too: continue a stream on your iPad and the game moves there.\n\nShown as the main button when the other device isn't streaming, and in ••• while it is.",
                enabled: has("session.continue_here")),
            ServerFeature(id: "join", title: "Join", symbol: "person.2.fill",
                detail: "Plays a game another device is streaming, beside it: you see the same picture and play with your own controller, as another player.\n\nThe PC may ask the player first, depending on Play together in Rubylight's settings.",
                enabled: has("session")),
            ServerFeature(id: "guests", title: "Guests", symbol: "person.crop.circle.badge.checkmark",
                detail: "While you play, a device that asks to join brings up Guests in the stream menu: let it in or not. There you also choose what each guest may do (watch only, controller, or controller with keyboard and mouse), and kick or block them."
                    + (has("session.guests") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Play together → Ask the player."),
                enabled: has("session.guests")),
            ServerFeature(id: "curtain", title: "Launch Curtain", symbol: "theatermasks.fill",
                detail: "While a game starts, its art covers the stream instead of the PC's desktop, store windows and splash screens. It says what the PC is doing and lifts as soon as the game is in front. If Steam or Windows needs you, it says so and shows the PC's screen. It never lasts more than 45 seconds."
                    + (has("session.launch_curtain") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Launch curtain."),
                enabled: has("session.launch_curtain")),
            ServerFeature(id: "suspend", title: "Quick Suspend", symbol: "pause.circle.fill",
                detail: "Freezes the game on the PC, so it stays cool and quiet, and picks it up later from this device or another. Use Quick Suspend in the stream menu, or turn on Quick Suspend in Settings › While Streaming to suspend whenever the menu opens. Stop Streaming leaves a suspended game suspended until a device resumes it (or the PC's grace period ends, 2 hours by default). The PC refuses games with anti-cheat, guests or co-op.\n\nNever used for Handoff or Continue Here."
                    + (has("session.quick_suspend") ? "" : "\n\nOff on this PC. Turn it on in Rubylight: Settings → Games → Quick Suspend → When a device asks."),
                enabled: has("session.quick_suspend")),
        ]
    }
}

// MARK: - Buttons that start a refresh / download

/// The controller connected to this device and the extras it has; whether a PC supports each one comes from
/// Rubylight (which supports them all) or from what the PC did in earlier streams
struct ConnectedController {
    struct Feature: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let detail: String
    }

    enum Support { case supported, unsupported, unknown }

    let name: String
    let kindName: String
    let features: [Feature]

    static func current() -> ConnectedController? {
        guard let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil }) else { return nil }
        let names = "\(pad.productCategory) \(pad.vendorName ?? "")".lowercased()
        let kindName: String
        if pad.extendedGamepad is GCDualSenseGamepad || names.contains("dualsense") {
            kindName = "DualSense"
        } else if pad.extendedGamepad is GCDualShockGamepad || names.contains("dualshock") {
            kindName = "DualShock 4"
        } else if pad.extendedGamepad is GCXboxGamepad || names.contains("xbox") {
            kindName = "Xbox"
        } else if names.contains("switch") || names.contains("joy-con") || names.contains("nintendo") || names.contains("pro controller") {
            kindName = "Nintendo Switch"
        } else {
            kindName = "Controller"
        }

        var features: [Feature] = []
        if pad.extendedGamepad is GCDualSenseGamepad {
            features.append(Feature(id: "adaptiveTriggers", title: "Adaptive Triggers", symbol: "l2.button.roundedtop.horizontal",
                detail: "The trigger resistance a game asks for (a bow, an accelerator, a weapon) reaches the controller. The triggers go back to normal when you leave the stream, open the menu or disconnect the controller."))
        }
        if pad.physicalInputProfile.dpads[GCInputDualShockTouchpadOne] != nil {
            features.append(Feature(id: "touchpad", title: "Touchpad", symbol: "hand.point.up.left",
                detail: "Up to two fingers on the touchpad, and its click, reach the PC as the controller's touchpad, for games that use it and for Steam Input."))
        }
        if let motion = pad.motion, motion.hasRotationRate {
            features.append(Feature(id: "motion", title: "Motion (Gyro)", symbol: "gyroscope",
                detail: "The controller's gyroscope and accelerometer reach the PC when a game asks for them, for aiming and steering by moving the controller."))
        }
        if pad.light != nil {
            features.append(Feature(id: "lightbar", title: "Light Bar", symbol: "lightbulb.fill",
                detail: "The light bar takes the colour the game sets (health, team, police lights)."))
        }
        if pad.haptics != nil {
            features.append(Feature(id: "rumble", title: "Vibration", symbol: "waveform",
                detail: "The game's vibration reaches the controller. HD vibration, the speaker and the microphone stay on the device: iOS doesn't let apps use them."))
        }
        return ConnectedController(name: pad.vendorName ?? kindName, kindName: kindName, features: features)
    }

    static func support(_ feature: String, host: HostItem?) -> Support {
        guard let host else { return .unknown }
        if feature == "rumble" || host.server == "Rubylight" { return .supported }
        let seen = (UserDefaults.standard.dictionary(forKey: "StarlightHostControllerFeatures")?[host.id] as? [String: Any])?[feature] as? Bool
        switch seen {
        case true?: return .supported
        case false?: return .unsupported
        default: return .unknown
        }
    }
}
