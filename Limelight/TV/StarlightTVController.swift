//
//  StarlightTVController.swift
//  Starlight (Apple TV)
//
//  The Apple TV side of the bridge to Moonlight. Same Objective-C name and members as the iPhone/iPad
//  one (Limelight/Home/StarlightHome.swift), so MainFrameViewController drives either without knowing
//  which: each target compiles only its own. Moonlight keeps doing discovery, pairing and streaming
//  underneath; the data goes into the shared LibraryStore (Core), and the Apple TV screens read it.
//

import SwiftUI
import UIKit
import Combine

@objc(StarlightHomeController)
final class StarlightHomeController: NSObject {
    private let model = TVModel()
    private lazy var hosting: UIHostingController<TVRootView> = {
        let controller = UIHostingController(rootView: TVRootView(model: model))
        controller.view.backgroundColor = .black
        return controller
    }()

    @objc var viewController: UIViewController { hosting }

    /// The Starlight screens are in front (no stream): trailers may play
    @objc func setControllerInputActive(_ active: Bool) {
        model.screenActive = active
    }

    @objc var onSelectHost: ((String) -> Void)? {
        get { model.library.onSelectHost }
        set { model.library.onSelectHost = newValue }
    }
    @objc var onLaunchApp: ((String, String) -> Void)? {
        get { model.library.onLaunchApp }
        set { model.library.onLaunchApp = newValue }
    }
    @objc var onAppAction: ((String, String, String) -> Void)? {
        get { model.library.onAppAction }
        set { model.library.onAppAction = newValue }
    }
    @objc var onHostAction: ((String, String) -> Void)? {
        get { model.library.onHostAction }
        set { model.library.onHostAction = newValue }
    }
    @objc var onCommand: ((String) -> Void)? {
        get { model.library.onCommand }
        set { model.library.onCommand = newValue }
    }
    @objc var onArtworkCommand: ((String, String) -> Void)? {
        get { model.library.onArtworkCommand }
        set { model.library.onArtworkCommand = newValue }
    }
    @objc var settingsProvider: (() -> [String: Any])? {
        get { model.library.settingsProvider }
        set { model.library.settingsProvider = newValue }
    }
    @objc var onSaveSettings: (([String: Any]) -> Void)? {
        get { model.library.onSaveSettings }
        set { model.library.onSaveSettings = newValue }
    }
    @objc var hostSettingsRequest: ((String, String, [String: Any]?) -> [String: Any])? {
        get { model.library.hostSettingsRequest }
        set { model.library.hostSettingsRequest = newValue }
    }
    @objc var artworkRequest: ((String, [String: Any], @escaping ([String: Any]) -> Void) -> Void)? {
        get { model.library.artworkRequest }
        set { model.library.artworkRequest = newValue }
    }

    /// Pairing PINs go to Starlight's own sheet on Apple TV (never Moonlight's alert)
    @objc var onboardingVisible: Bool { true }

    @objc func showPairingPIN(_ pin: String) {
        model.pairing = TVPairing(pin: pin, error: nil, done: false)
    }

    @objc func pairingFinished(_ error: String?) {
        if let error {
            model.pairing = TVPairing(pin: model.pairing?.pin ?? "", error: error, done: true)
        } else {
            model.pairing = nil
        }
    }

    @objc(updateWithHosts:selectedHost:apps:artwork:)
    func update(hosts: [[String: Any]], selectedHost: String?, apps: [[String: Any]], artwork: [String: Any]) {
        model.library.apply(hosts: hosts, selectedHost: selectedHost, apps: apps, artwork: artwork)
    }
}

/// A pairing in progress: the PIN to type on the PC, then the result
struct TVPairing: Equatable {
    let pin: String
    let error: String?
    let done: Bool
}

/// Where the Apple TV app is: the sidebar's destination, the game page on top, pairing
enum TVTab: Hashable {
    case profile, search, home, library, settings
    case pc(String)
}

/// The Apple TV screens' state. The data is the shared LibraryStore; this only adds navigation.
final class TVModel: ObservableObject {
    let library = LibraryStore()
    @Published var tab: TVTab = .home
    /// The game page, shown full screen over the sidebar
    @Published var detail: GameItem?
    @Published var pairing: TVPairing?
    @Published var screenActive = true

    private var forward: Any?

    init() {
        // Redraw the screens when the library changes
        forward = library.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    /// Play from a card or the carousel: the streaming layer shows its start screen and the stream
    func play(_ game: GameItem) {
        detail = nil
        library.launch(game)
    }

    /// A game menu action (the same menu as on iPhone and iPad)
    func perform(_ action: GameAction, on game: GameItem) {
        switch action {
        case .play:
            play(game)
        default:
            library.perform(action, on: game)
        }
    }
}
