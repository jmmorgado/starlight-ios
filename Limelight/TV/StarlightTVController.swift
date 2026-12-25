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
        // The Top Shelf follows Pinned and the Home carousel
        topShelf = library.$games
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self, weak library] _ in
                if let library { TVTopShelf.update(library) }
                self?.openPendingGame()
            }
        // A game chosen on the Top Shelf (AppDelegate stores it and posts this): its page
        NotificationCenter.default.addObserver(forName: Notification.Name("StarlightOpenGame"), object: nil,
                                               queue: .main) { [weak self] _ in
            self?.openPendingGame()
        }
    }

    /// Opens the game the Top Shelf asked for, once the library has it (at launch it may not have it yet)
    private func openPendingGame() {
        let key = "StarlightPendingOpenGame"
        guard let id = UserDefaults.standard.string(forKey: key),
              let game = model.library.games.first(where: { $0.id == id }) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        model.tab = .home
        model.showDetail(game, in: [game], paged: false)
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

/// Where the Home goes back to after the cards: this row, with this game selected
struct TVReturn: Equatable {
    let row: String
    let game: String
    /// Where the chosen card was when the cards opened
    var frame: CGRect = .zero
}

/// Where the focus is on the Home: the carousel, or a row and the game selected in it
enum TVHomeSpot: Equatable {
    case carousel
    case row(String, String)
}

/// The Apple TV screens' state. The data is the shared LibraryStore; this only adds navigation.
final class TVModel: ObservableObject {
    let library: LibraryStore
    @Published var tab: TVTab = .home
    /// The game page on its own (full page: Library, Search, the carousel's ⓘ, the Top Shelf), shown full screen
    @Published var detail: GameItem?
    /// The game page as cards with the games beside it (a Home row): drawn over the Home, which zooms into it
    @Published var pagedDetail: GameItem?
    /// The Home row it opened from, and where on the screen the chosen card was
    private(set) var pagedRow: String?
    private(set) var zoomFrame: CGRect = .zero
    /// The transition, as on the Apple TV app: the Home zooms in until the chosen card is where the game's card
    /// will be, then fades as the cards fade in (and the other way back)
    @Published private(set) var homeZoomed = false
    @Published private(set) var homeFaded = false
    @Published private(set) var cardsShown = false

    /// How much the Home grows so the chosen card becomes the game's card
    var zoomScale: CGFloat {
        zoomFrame.width > 0 ? TVGameDetailView.cardSize.width / zoomFrame.width : 1.4
    }

    /// The point the Home grows from, so the chosen card lands exactly on the game's card
    var zoomAnchor: UnitPoint {
        let s = zoomScale
        guard zoomFrame.width > 0, s != 1 else { return .center }
        let target = CGPoint(x: TV.screen.width / 2,
                             y: TVGameDetailView.topInset + TVGameDetailView.cardSize.height / 2)
        let x = (target.x - s * zoomFrame.midX) / (1 - s)
        let y = (target.y - s * zoomFrame.midY) / (1 - s)
        return UnitPoint(x: x / TV.screen.width, y: y / TV.screen.height)
    }
    /// Back on the Home: the row and the game to select (the game that was in front on the cards)
    @Published var returnTo: TVReturn?
    /// Back on the Home from the sidebar: where the focus goes (where it was), taken by the carousel or the row
    @Published var homeFocusRequest: TVHomeSpot?
    /// The games the page moves through left and right (the row or grid it was opened from)
    var detailGames: [GameItem] = []
    @Published var pairing: TVPairing?
    @Published var screenActive = true

    // MARK: Setup guide (first launch, and Settings › About › Setup Guide)

    @Published var onboardingVisible = false
    private var onboardingDecided = false
    static let onboardingDoneKey = "StarlightOnboardingDone"

    /// Once the PCs are known: the guide on a first launch with no paired PC (as on iPhone)
    func decideOnboarding() {
        guard !onboardingDecided else { return }
        onboardingDecided = true
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Self.onboardingDoneKey) { return }
        if library.hosts.contains(where: \.paired) {
            defaults.set(true, forKey: Self.onboardingDoneKey)
            return
        }
        showOnboarding()
    }

    func showOnboarding() {
        pairing = nil
        withAnimation(.easeInOut(duration: 0.3)) { onboardingVisible = true }
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingDoneKey)
        pairing = nil
        withAnimation(.easeInOut(duration: 0.35)) { onboardingVisible = false }
    }

    private var forward: Any?
    private var proChanges: Any?

    init(library: LibraryStore) {
        self.library = library
        // Redraw the screens when the library changes
        forward = library.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        // And when Pro is unlocked (the menus' locks)
        proChanges = NotificationCenter.default.publisher(for: ProStore.changedNotification)
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// The game page opens as cards that move to the games beside it (Home), or full screen on its own (Library)
    var detailPaged = true

    func showDetail(_ game: GameItem, in games: [GameItem], paged: Bool = true, row: String? = nil,
                    from frame: CGRect? = nil) {
        detailGames = games.contains(where: { $0.id == game.id }) ? games : [game]
        detailPaged = paged && detailGames.count > 1
        guard detailPaged else {
            detail = game
            return
        }
        // The row moves forward into the cards, as on the Apple TV app
        pagedRow = row
        zoomFrame = frame ?? .zero
        cardsShown = false
        pagedDetail = game
        withAnimation(.smooth(duration: 0.8)) { homeZoomed = true }
        withAnimation(.easeIn(duration: 0.35).delay(0.3)) { homeFaded = true }
        withAnimation(.easeOut(duration: 0.45).delay(0.35)) { cardsShown = true }
    }

    /// Back from the cards: the row comes back with the game that was in front selected, put where the chosen
    /// card was, so the Home shrinks back from the game's card into it
    func closePagedDetail(front: String) {
        if let row = pagedRow {
            returnTo = TVReturn(row: row, game: front, frame: zoomFrame)
        }
        withAnimation(.easeIn(duration: 0.3)) { cardsShown = false }
        withAnimation(.easeOut(duration: 0.4).delay(0.1)) { homeFaded = false }
        withAnimation(.smooth(duration: 0.8)) { homeZoomed = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.cardsShown else { return }
            self.pagedDetail = nil
        }
    }

    /// Play from a card or the carousel: the streaming layer shows its start screen and the stream
    func play(_ game: GameItem) {
        // Needs Pro: the Pro screen opens over the page you're on
        guard library.canLaunch(game) else { return }
        detail = nil
        pagedDetail = nil
        homeZoomed = false
        homeFaded = false
        cardsShown = false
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
