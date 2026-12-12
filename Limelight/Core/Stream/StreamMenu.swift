//
//  StreamMenu.swift
//  Starlight (Core)
//
//  What the menu over a stream offers, for every platform: the items, in order, and when each one shows
//  (what the PC announces, what this device can do). Each platform draws them its own way; choosing one
//  sends its id to the stream (StreamFrameViewController), as before.
//

import Foundation

struct StreamMenuItem: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
    var prominent = false
    var destructive = false
    /// Shown greyed and can't be pressed
    var disabled = false
}

/// The state the menu's items depend on
struct StreamMenuContext {
    /// Quit Game was chosen: only Quit and Cancel show
    var confirmQuit = false
    /// The stream's settings can be changed here (resolutions known)
    var canChangeSettings = false
    /// The stream's settings are known (Controls page)
    var settingsLoaded = false
    /// The PC offers guests and this device may manage them (Rubylight)
    var guestsAvailable = false
    var guestsWaiting = 0
    var guestCount = 0
    /// Quick Suspend, as the PC announces it (Rubylight): nil when it doesn't show
    var quickSuspend: StreamMenuItem?
    var pipAvailable = false
    /// 0: none, 1: external display, 2: mirror display
    var displayOption = 0
    var statsVisible = false
}

enum StreamMenu {
    /// Quick Suspend as announced by the PC: ["visible": Bool, "enabled": Bool, "suspended": Bool, "title": String].
    /// Suspended can be pressed: it resumes the game and the menu stays open
    static func quickSuspend(_ info: [String: Any]) -> StreamMenuItem? {
        guard info["visible"] as? Bool == true else { return nil }
        let enabled = info["enabled"] as? Bool ?? false
        let suspended = info["suspended"] as? Bool ?? false
        return StreamMenuItem(id: "quickSuspend", title: info["title"] as? String ?? "Quick Suspend",
                              symbol: suspended ? "play.circle" : (enabled ? "pause.circle" : "pause.circle.fill"),
                              disabled: !enabled)
    }

    static func items(_ c: StreamMenuContext) -> [StreamMenuItem] {
        if c.confirmQuit {
            return [
                StreamMenuItem(id: "quit", title: "Quit Game", symbol: "xmark.circle.fill", destructive: true),
                StreamMenuItem(id: "cancelQuit", title: "Cancel", symbol: "arrow.uturn.backward")
            ]
        }
        var list = [
            StreamMenuItem(id: "resume", title: "Back to Game", symbol: "play.fill", prominent: true),
            StreamMenuItem(id: "keyboard", title: "Keyboard", symbol: "keyboard")
        ]
        if c.canChangeSettings {
            list.append(StreamMenuItem(id: "settings", title: "Stream Settings", symbol: "slider.horizontal.3"))
        }
        if c.settingsLoaded {
            list.append(StreamMenuItem(id: "controls", title: "Controls", symbol: "gamecontroller"))
        }
        if c.guestsAvailable {
            let title = c.guestsWaiting > 0 ? "Guests · \(c.guestsWaiting) waiting"
                : (c.guestCount == 0 ? "Guests" : "Guests · \(c.guestCount)")
            list.append(StreamMenuItem(id: "guests", title: title, symbol: "person.2.fill", prominent: c.guestsWaiting > 0))
        }
        if let quickSuspend = c.quickSuspend {
            list.append(quickSuspend)
        }
        if c.pipAvailable {
            list.append(StreamMenuItem(id: "pip", title: "Picture in Picture", symbol: "pip.enter"))
        }
        if c.displayOption == 1 {
            list.append(StreamMenuItem(id: "display", title: "External Display", symbol: "tv"))
        } else if c.displayOption == 2 {
            list.append(StreamMenuItem(id: "display", title: "Mirror Display", symbol: "rectangle.on.rectangle"))
        }
        list += [
            StreamMenuItem(id: "stats", title: c.statsVisible ? "Hide Statistics" : "Show Statistics", symbol: "chart.bar.xaxis"),
            StreamMenuItem(id: "disconnect", title: "Stop Streaming", symbol: "stop.fill"),
            StreamMenuItem(id: "askQuit", title: "Quit Game", symbol: "xmark.circle.fill", destructive: true)
        ]
        return list
    }
}
