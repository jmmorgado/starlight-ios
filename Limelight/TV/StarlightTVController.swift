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
    private var topShelf: AnyCancellable?
    private lazy var hosting: UIHostingController<TVRootView> = {
        let controller = UIHostingController(rootView: TVRootView(model: model))
        controller.view.backgroundColor = .black
        return controller
    }()

    var viewController: UIViewController { hosting }

    init(library: LibraryStore) {
        model = TVModel(library: library)
        // Steam data, as on iPhone: on launch and back in front, when it's missing or a few hours old
        Task { @MainActor in SteamManager.shared.refreshIfStale() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { _ in
            Task { @MainActor in SteamManager.shared.refreshIfStale() }
        }
        // The Top Shelf follows Continue Playing and Pinned
        topShelf = library.$games
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak library] _ in
                if let library { TVTopShelf.update(library) }
            }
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
}

/// The app is in front (scenePhase stays inactive under UIKit's life cycle, which kept trailers from starting)
final class TVAppState: ObservableObject {
    static let shared = TVAppState()
    @Published private(set) var active = true

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.active = true
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.active = false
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
    case search, home, library, settings, addPC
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

    /// The game page opens as cards that move to the games beside it (Home), or full screen on its own (Library)
    var detailPaged = true

    func showDetail(_ game: GameItem, in games: [GameItem], paged: Bool = true) {
        detailGames = games.contains(where: { $0.id == game.id }) ? games : [game]
        detailPaged = paged && detailGames.count > 1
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
