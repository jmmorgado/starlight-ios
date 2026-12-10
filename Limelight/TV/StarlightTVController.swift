//
//  StarlightTVController.swift
//  Starlight (Apple TV)
//
//  The Apple TV screens for the shared bridge (Core/Library/StarlightBridge.swift), and their state.
//

import SwiftUI
import UIKit
import Combine

extension StarlightPlatform {
    static func makeScreens(library: LibraryStore) -> StarlightScreens { TVScreens(library: library) }
}

/// The Apple TV screens, as the bridge sees them (Core/Library/StarlightBridge.swift)
final class TVScreens: StarlightScreens {
    private let model: TVModel
    private lazy var hosting: UIHostingController<TVRootView> = {
        let controller = UIHostingController(rootView: TVRootView(model: model))
        controller.view.backgroundColor = .black
        return controller
    }()
    private var activeObserver: Any?
    private var isConnected = false

    var viewController: UIViewController { hosting }

    init(library: LibraryStore) {
        model = TVModel(library: library)
        // Back from Settings › Starlight: carry out what was switched on there
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            self?.applySettingsRequests()
        }
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
        UserDefaults.standard.set(version, forKey: "StarlightVersion")
    }

    deinit {
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
    }

    /// The Starlight screens are in front (no stream): trailers may play
    func setScreenActive(_ active: Bool) { model.screenActive = active }

    /// Pairing PINs go to Starlight's own sheet on Apple TV (never Moonlight's alert)
    var onboardingVisible: Bool { true }

    func showPairingPIN(_ pin: String) {
        model.pairing = TVPairing(pin: pin, error: nil, done: false)
    }

    func pairingFinished(_ error: String?) {
        if let error {
            model.pairing = TVPairing(pin: model.pairing?.pin ?? "", error: error, done: true)
        } else {
            model.pairing = nil
        }
    }

    func connected() {
        isConnected = true
        applySettingsRequests()
    }

    /// The switches in Settings › Starlight that ask for something to be done (they turn themselves off).
    /// Waits for Moonlight to be connected (the first library update).
    private func applySettingsRequests() {
        guard isConnected else { return }
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "StarlightResetApp") {
            let cloud = defaults.bool(forKey: "StarlightResetCloud")
            defaults.set(false, forKey: "StarlightResetApp")
            defaults.set(false, forKey: "StarlightResetCloud")
            model.library.command(cloud ? "resetAppAndCloud" : "resetApp")
            return
        }
        defaults.set(false, forKey: "StarlightResetCloud")
        if defaults.bool(forKey: "StarlightRedownloadArtwork") {
            defaults.set(false, forKey: "StarlightRedownloadArtwork")
            model.library.onArtworkCommand?("redownload", "")
        }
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
    case profile, search, home, library, settings, addPC
    case pc(String)
}

/// The Apple TV screens' state. The data is the shared LibraryStore; this only adds navigation.
final class TVModel: ObservableObject {
    let library: LibraryStore
    @Published var tab: TVTab = .home
    /// The game page, shown full screen over the sidebar
    @Published var detail: GameItem?
    /// The games the page moves through left and right (the row or grid it was opened from)
    var detailGames: [GameItem] = []
    @Published var pairing: TVPairing?
    @Published var screenActive = true

    private var forward: Any?

    init(library: LibraryStore) {
        self.library = library
        // Redraw the screens when the library changes
        forward = library.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    /// Opens the game page, able to move to the games beside it
    func showDetail(_ game: GameItem, in games: [GameItem]) {
        detailGames = games.contains(where: { $0.id == game.id }) ? games : [game]
        detail = game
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
