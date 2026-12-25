//
//  StarlightBridge.swift
//  Starlight (Core)
//
//  The one bridge between Moonlight (MainFrameViewController) and Starlight, for every platform. Moonlight
//  keeps doing discovery, pairing and streaming; everything it hands over lands in the shared LibraryStore.
//  Each platform only supplies its screens (StarlightPlatform.makeScreens, one per target), so a new
//  member here reaches iPhone, iPad and Apple TV at once.
//

import UIKit

/// What a platform's screens do for the bridge
protocol StarlightScreens: AnyObject {
    /// The root of the Starlight screens, shown by Moonlight in place of its own
    var viewController: UIViewController { get }
    /// Pairing PINs go to Starlight's own screens instead of Moonlight's alert
    var onboardingVisible: Bool { get }
    /// On while the Starlight screens are in front, off during a stream
    func setScreenActive(_ active: Bool)
    func showPairingPIN(_ pin: String)
    /// nil on success, else the reason it failed
    func pairingFinished(_ error: String?)
    /// The first state from the PC has arrived (Moonlight is connected and its callbacks are set)
    func connected()
}

extension StarlightScreens {
    func connected() {}
}

/// Each target adds `static func makeScreens(library:) -> StarlightScreens` in an extension
enum StarlightPlatform {}

@objc(StarlightHomeController)
final class StarlightHomeController: NSObject {
    let library = LibraryStore()
    private lazy var screens: StarlightScreens = StarlightPlatform.makeScreens(library: library)
    private var hasState = false

    @objc var viewController: UIViewController { screens.viewController }

    override init() {
        super.init()
        ProStore.shared.start()
        _ = screens
    }

    @objc func setControllerInputActive(_ active: Bool) { screens.setScreenActive(active) }

    /// (hostUUID) – choose a PC (pairs it if needed)
    @objc var onSelectHost: ((String) -> Void)? {
        get { library.onSelectHost } set { library.onSelectHost = newValue }
    }
    /// (hostUUID, appId) – start or resume streaming
    @objc var onLaunchApp: ((String, String) -> Void)? {
        get { library.onLaunchApp } set { library.onLaunchApp = newValue }
    }
    /// (action, hostUUID, appId): "pin", "copyLink", "saveIcon", "hide", "quit"
    @objc var onAppAction: ((String, String, String) -> Void)? {
        get { library.onAppAction } set { library.onAppAction = newValue }
    }
    /// (action, hostUUID): "refresh", "wake", "testNetwork", "remove", "pair", "toggleHidden"
    @objc var onHostAction: ((String, String) -> Void)? {
        get { library.onHostAction } set { library.onHostAction = newValue }
    }
    /// (command): "addHost", "resetApp", "resetAppAndCloud", "cancelPairing"…
    @objc var onCommand: ((String) -> Void)? {
        get { library.onCommand } set { library.onCommand = newValue }
    }
    /// (command, apiKey): "save", "redownload", "remove"
    @objc var onArtworkCommand: ((String, String) -> Void)? {
        get { library.onArtworkCommand } set { library.onArtworkCommand = newValue }
    }
    /// Current stream settings (keys: StreamSettings)
    @objc var settingsProvider: (() -> [String: Any])? {
        get { library.settingsProvider } set { library.settingsProvider = newValue }
    }
    @objc var onSaveSettings: (([String: Any]) -> Void)? {
        get { library.onSaveSettings } set { library.onSaveSettings = newValue }
    }
    /// Per-PC stream settings: (action "get" | "save" | "own" | "shared", PC uuid, values to save) → the PC's settings
    @objc var hostSettingsRequest: ((String, String, [String: Any]?) -> [String: Any])? {
        get { library.hostSettingsRequest } set { library.hostSettingsRequest = newValue }
    }
    /// (action, params, reply) for the artwork editor: "info", "search", "options", "setMatch", "setImage"
    @objc var artworkRequest: ((String, [String: Any], @escaping ([String: Any]) -> Void) -> Void)? {
        get { library.artworkRequest } set { library.artworkRequest = newValue }
    }

    @objc var onboardingVisible: Bool { screens.onboardingVisible }
    @objc func showPairingPIN(_ pin: String) { screens.showPairingPIN(pin) }
    @objc func pairingFinished(_ error: String?) { screens.pairingFinished(error) }

    @objc(updateWithHosts:selectedHost:apps:artwork:)
    func update(hosts: [[String: Any]], selectedHost: String?, apps: [[String: Any]], artwork: [String: Any]) {
        library.apply(hosts: hosts, selectedHost: selectedHost, apps: apps, artwork: artwork)
        if !hasState {
            hasState = true
            DispatchQueue.main.async { self.screens.connected() }
        }
    }
}
