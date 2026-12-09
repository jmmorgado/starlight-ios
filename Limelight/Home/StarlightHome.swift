//
//  StarlightHome.swift
//  Starlight
//
//  The Starlight UI: a SwiftUI layer on top of MainFrameViewController.
//  MainFrameViewController keeps doing the Moonlight work (discovery, pairing,
//  app lists, streaming) and pushes plain dictionaries here; user actions go
//  back through the closures on StarlightHomeController.
//
//  Liquid Glass is used on iOS 26 (glassEffect, glass button styles, the system
//  tab bar); older versions fall back to materials.
//
//  This file: the Objective-C bridge, the iPhone/iPad screen state (HomeModel) and glass helpers.
//  The data and the features behind the screens (library, game menu, Steam, artwork, stream settings,
//  iCloud) are in Limelight/Core, shared with the Apple TV app.
//  The screens live next to it:
//    StarlightRoot           tab view, toolbar, PC button, search screen
//    StarlightFocus          controller glyphs, focus engine, gamepad input, PC/game panels
//    StarlightComponents     status cluster, artwork image, shared pieces
//    StarlightHomeTab        Home (featured game, rows)
//    StarlightGameDetail     game page and cards
//    StarlightLibrary        Library and Search
//    StarlightSettings       Settings, hidden games, PC detail, artwork and stream settings
//    StarlightArtworkEditor  Edit Artwork (manual SteamGridDB match and images)
//    StarlightStreamMenu     the menu shown over a running stream
//    StarlightSteam          Steam settings and achievement rows (Steam itself: Core/Steam)
//    StarlightOnboarding     setup guide on first launch (and from Settings › About)
//

import SwiftUI
import Combine
import CoreSpotlight
import UniformTypeIdentifiers
import UIKit
import Network
import GameController
import Security

// MARK: - Bridge used from Objective-C

@objc(StarlightHomeController)
final class StarlightHomeController: NSObject {
    private let model = HomeModel()
    private lazy var hosting: UIHostingController<HomeRootView> = {
        let controller = UIHostingController(rootView: HomeRootView(model: model))
        controller.view.backgroundColor = .black
        controller.overrideUserInterfaceStyle = .dark
        return controller
    }()

    @objc var viewController: UIViewController { hosting }

    override init() {
        super.init()
        let homeModel = model
        GamepadInput.shared.handler = { [weak homeModel] event in homeModel?.handlePad(event) }
        // A game tapped in Spotlight (AppDelegate stores it and posts this)
        NotificationCenter.default.addObserver(forName: Notification.Name("StarlightOpenGame"), object: nil, queue: .main) { [weak homeModel] _ in
            homeModel?.openPendingSpotlightGame()
        }
        // Steam data: refresh when it's more than a few hours old
        Task { @MainActor in SteamManager.shared.refreshIfStale() }
        // Handoff: open the tab, PC and game page the other device was on
        StarlightHandoff.shared.onBrowse = { [weak homeModel] info in
            homeModel?.continueBrowsing(info)
        }
        homeModel.advertiseHandoff()
        // What the iPhone and iPad screens do with each new state from the PC
        model.library.onApplied = { [weak homeModel] _ in homeModel?.libraryUpdated() }
    }

    /// On while the Starlight screens are visible, off during a stream
    @objc func setControllerInputActive(_ active: Bool) {
        GamepadInput.shared.active = active
        // Same moments: the carousel trailer pauses while a stream (or anything else) covers the Home screen
        HomeTrailerState.shared.screenActive = active
    }

    /// (hostUUID) – choose a PC (pairs it if needed)
    @objc var onSelectHost: ((String) -> Void)? {
        didSet { model.onSelectHost = onSelectHost }
    }
    /// (hostUUID, appId) – start or resume streaming
    @objc var onLaunchApp: ((String, String) -> Void)? {
        didSet { model.onLaunchApp = onLaunchApp }
    }
    /// (action, hostUUID, appId): "pin", "copyLink", "saveIcon", "hide", "quit"
    @objc var onAppAction: ((String, String, String) -> Void)? {
        didSet { model.onAppAction = onAppAction }
    }
    /// (action, hostUUID): "refresh", "wake", "testNetwork", "remove", "pair", "toggleHidden"
    @objc var onHostAction: ((String, String) -> Void)? {
        didSet { model.onHostAction = onHostAction }
    }
    /// (command): "addHost"
    @objc var onCommand: ((String) -> Void)? {
        didSet { model.onCommand = onCommand }
    }
    /// (command, apiKey): "save", "redownload", "remove"
    @objc var onArtworkCommand: ((String, String) -> Void)? {
        didSet { model.onArtworkCommand = onArtworkCommand }
    }
    /// Current stream settings (see StreamSettingsView for the keys)
    @objc var settingsProvider: (() -> [String: Any])? {
        didSet { model.settingsProvider = settingsProvider }
    }
    @objc var onSaveSettings: (([String: Any]) -> Void)? {
        didSet { model.onSaveSettings = onSaveSettings }
    }
    /// Per-PC stream settings: (action "get" | "save" | "own" | "shared", PC uuid, values to save) → the PC's settings
    @objc var hostSettingsRequest: ((String, String, [String: Any]?) -> [String: Any])? {
        didSet { model.hostSettingsRequest = hostSettingsRequest }
    }
    /// (action, params, reply) for the Edit Artwork screen: "info", "search", "options", "setMatch", "setImage"
    @objc var artworkRequest: ((String, [String: Any], @escaping ([String: Any]) -> Void) -> Void)? {
        didSet { model.artworkRequest = artworkRequest }
    }

    /// The setup guide is showing: pairing PINs go to it instead of an alert
    @objc var onboardingVisible: Bool { model.onboardingVisible }

    /// Pairing started from the setup guide: the PIN to enter on the PC
    @objc func showPairingPIN(_ pin: String) {
        model.pairingError = nil
        model.pairingPIN = pin
    }

    /// Pairing from the setup guide ended: nil on success, else the reason it failed
    @objc func pairingFinished(_ error: String?) {
        model.pairingPIN = nil
        model.pairingError = error
    }

    @objc(updateWithHosts:selectedHost:apps:artwork:)
    func update(hosts: [[String: Any]], selectedHost: String?, apps: [[String: Any]], artwork: [String: Any]) {
        model.library.apply(hosts: hosts, selectedHost: selectedHost, apps: apps, artwork: artwork)
    }
}

// MARK: - Model

struct GameDetailRoute: Equatable {
    let game: GameItem
    let source: String
    let tab: StarlightTab
    var gameId: String { game.id }
}

/// The iPhone and iPad screens' state: navigation (tab, game page, panels, search), the featured game, the
/// setup guide and Handoff. The data itself is the shared LibraryStore; the properties below forward to it,
/// so the screens read `model.games` as before.
final class HomeModel: ObservableObject {
    let library: LibraryStore
    private var subscriptions: Set<AnyCancellable> = []

    init(library: LibraryStore = LibraryStore()) {
        self.library = library
        library.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &subscriptions)
        library.$selectedHost
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.advertiseHandoff() }
            .store(in: &subscriptions)
    }

    // MARK: Library (forwarded)

    var hosts: [HostItem] { get { library.hosts } set { library.hosts = newValue } }
    var selectedHost: String? { get { library.selectedHost } set { library.selectedHost = newValue } }
    var games: [GameItem] { get { library.games } set { library.games = newValue } }
    var artworkConfigured: Bool { get { library.artworkConfigured } set { library.artworkConfigured = newValue } }
    var artworkKeySuffix: String { get { library.artworkKeySuffix } set { library.artworkKeySuffix = newValue } }
    var artworkBusy: Bool { get { library.artworkBusy } set { library.artworkBusy = newValue } }
    var artworkFailed: Bool { get { library.artworkFailed } set { library.artworkFailed = newValue } }

    var onSelectHost: ((String) -> Void)? { get { library.onSelectHost } set { library.onSelectHost = newValue } }
    var onLaunchApp: ((String, String) -> Void)? { get { library.onLaunchApp } set { library.onLaunchApp = newValue } }
    var onAppAction: ((String, String, String) -> Void)? { get { library.onAppAction } set { library.onAppAction = newValue } }
    var onHostAction: ((String, String) -> Void)? { get { library.onHostAction } set { library.onHostAction = newValue } }
    var onCommand: ((String) -> Void)? { get { library.onCommand } set { library.onCommand = newValue } }
    var onArtworkCommand: ((String, String) -> Void)? { get { library.onArtworkCommand } set { library.onArtworkCommand = newValue } }
    var settingsProvider: (() -> [String: Any])? { get { library.settingsProvider } set { library.settingsProvider = newValue } }
    var onSaveSettings: (([String: Any]) -> Void)? { get { library.onSaveSettings } set { library.onSaveSettings = newValue } }
    var hostSettingsRequest: ((String, String, [String: Any]?) -> [String: Any])? {
        get { library.hostSettingsRequest } set { library.hostSettingsRequest = newValue }
    }
    var artworkRequest: ((String, [String: Any], @escaping ([String: Any]) -> Void) -> Void)? {
        get { library.artworkRequest } set { library.artworkRequest = newValue }
    }

    var currentHost: HostItem? { library.currentHost }
    var pairedHosts: [HostItem] { library.pairedHosts }
    var networkHosts: [HostItem] { library.networkHosts }
    var newOnPCGames: [GameItem] { library.newOnPCGames }
    var playingGames: [GameItem] { library.playingGames }
    var pinnedGames: [GameItem] { library.pinnedGames }
    var continueGames: [GameItem] { library.continueGames }
    var hiddenGames: [GameItem] { library.hiddenGames }
    var libraryGames: [GameItem] { library.libraryGames }
    func effectiveLastPlayed(_ game: GameItem) -> Date? { library.effectiveLastPlayed(game) }

    func launch(_ game: GameItem) { library.launch(game) }
    func action(_ name: String, _ game: GameItem) { library.action(name, game) }
    func actionWithoutSync(_ name: String, _ game: GameItem) { library.actionWithoutSync(name, game) }
    func hostAction(_ name: String, _ host: HostItem) { library.hostAction(name, host) }
    func command(_ name: String) { library.command(name) }

    /// A game menu action (GameAction): Edit Artwork opens the editor here, the rest go to the library
    func perform(_ action: GameAction, on game: GameItem) {
        if action == .editArtwork {
            editingGame = game
        } else {
            library.perform(action, on: game)
        }
    }

    // MARK: Screens

    @Published var featuredId: String?
    /// Which row the featured game was picked from, so only that card is outlined
    @Published var featuredRow = "continue"
    @Published var editingGame: GameItem?

    // MARK: Setup guide (first launch)

    @Published var onboardingVisible = false
    /// PIN shown while pairing from the guide, and the last pairing error
    @Published var pairingPIN: String?
    @Published var pairingError: String?
    private var onboardingDecided = false
    static let onboardingDoneKey = "StarlightOnboardingDone"

    /// On the first state from the app: show the guide on a first launch. People who already
    /// paired a PC (earlier builds) never see it unless they open it from Settings.
    func decideOnboarding() {
        guard !onboardingDecided else { return }
        onboardingDecided = true
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Self.onboardingDoneKey) { return }
        if hosts.contains(where: \.paired) {
            defaults.set(true, forKey: Self.onboardingDoneKey)
            return
        }
        onboardingVisible = true
    }

    /// After each new state from the streaming layer
    func libraryUpdated() {
        decideOnboarding()
        // Spotlight: Ready to Play games, and a result tapped there before the games had loaded
        StarlightSpotlight.index(libraryGames)
        openPendingSpotlightGame()
        openPendingHandoffGame()
        if let featured = featuredId, !games.contains(where: { $0.id == featured }) {
            featuredId = nil
        }
    }

    func showOnboarding() {
        pairingPIN = nil
        pairingError = nil
        withAnimation(.easeInOut(duration: 0.3)) { onboardingVisible = true }
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingDoneKey)
        withAnimation(.easeInOut(duration: 0.35)) { onboardingVisible = false }
    }

    // Navigation state
    @Published var tab: StarlightTab = .home {
        didSet {
            guard tab != oldValue else { return }
            previousTab = oldValue
            TabBarAutoHide.shared.reset()
            detail = nil
            closePC()
            advertiseHandoff()
            closeGameMenu()
            GameFocus.shared.focusedID = nil
            // Settings has its own focus scope: the Home/Library cards stay loaded in the
            // other tabs and would otherwise steal the controller selection
            if oldValue == .settings {
                for scope in GameFocus.shared.scopes.reversed() where scope.hasPrefix("settings") {
                    GameFocus.shared.pop(scope)
                }
                GameFocus.shared.focusedID = nil
            }
            GameFocus.shared.baseScope = tab.focusScope
            if tab == .search {
                searchFieldFocused = true
            } else if oldValue == .search {
                searchFieldFocused = false
            }
        }
    }
    var previousTab: StarlightTab = .home
    @Published var pcExpanded = false
    @Published var gameMenu: GameItem?
    /// The game page that's open (zoom transition from the card it was opened from)
    @Published var detail: GameDetailRoute? {
        didSet { if detail?.gameId != oldValue?.gameId { advertiseHandoff() } }
    }
    var lastControllerInput = Date.distantPast

    /// Continue Playing: a card is selected (featured) rather than opened; Play at the top starts it
    func feature(_ game: GameItem, row: String) {
        guard featuredId != game.id || featuredRow != row else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            featuredId = game.id
            featuredRow = row
        }
    }
    @Published var searchQuery = ""
    @Published var searchFieldFocused = false

    func select(_ newTab: StarlightTab) {
        closePC()
        closeGameMenu()
        if newTab != tab {
            tab = newTab
        }
    }

    func openDetail(_ game: GameItem, source: String) {
        // A result picked from a search: remember the search
        if tab == .search { RecentSearches.add(searchQuery) }
        closePC()
        closeGameMenu()
        detail = GameDetailRoute(game: game, source: source, tab: tab)
    }

    func closeDetail() {
        detail = nil
    }

    /// Opens the game page of a Spotlight result once its game is in the list
    func openPendingSpotlightGame() {
        let defaults = UserDefaults.standard
        guard let id = defaults.string(forKey: StarlightSpotlight.pendingKey) else { return }
        if let game = games.first(where: { $0.id == id && !$0.hidden }) {
            defaults.removeObject(forKey: StarlightSpotlight.pendingKey)
            if tab == .settings || tab == .search { tab = .home }
            openDetail(game, source: "spotlight-\(game.id)")
        } else if let host = id.split(separator: "|").first, games.contains(where: { $0.host == host }) {
            // That PC's list is loaded and the game isn't in it any more
            defaults.removeObject(forKey: StarlightSpotlight.pendingKey)
        }
    }

    var detailGame: GameItem? {
        guard let route = detail else { return nil }
        return games.first { $0.id == route.gameId } ?? route.game
    }

    func togglePC() { pcExpanded ? closePC() : openPC() }

    func openPC() {
        closeGameMenu()
        pcExpanded = true
        GameFocus.shared.push("pc")
    }

    func closePC() {
        guard pcExpanded else { return }
        pcExpanded = false
        GameFocus.shared.pop("pc")
    }

    func openGameMenu(_ game: GameItem) {
        closePC()
        gameMenu = game
        GameFocus.shared.push("menu")
    }

    func closeGameMenu() {
        guard gameMenu != nil else { return }
        gameMenu = nil
        GameFocus.shared.pop("menu")
    }

    func openSearch(fromController: Bool) {
        closePC()
        closeGameMenu()
        if tab != .search {
            tab = .search
        }
        searchFieldFocused = true
    }

    func closeSearch() {
        searchFieldFocused = false
        searchQuery = ""
        select(previousTab == .search ? .home : previousTab)
    }

    func switchTab(by delta: Int) {
        let tabs = StarlightTab.barTabs
        let index = tabs.firstIndex(of: tab) ?? 0
        // From Search, L1/R1 continue from the tab you came from
        let base = tab == .search ? (tabs.firstIndex(of: previousTab) ?? 0) : index
        select(tabs[(base + delta + tabs.count) % tabs.count])
    }

    /// The game the controller is on: the focused cover in Library/Search, the featured game on Home
    var focusedOrFeaturedGame: GameItem? {
        if let game = detailGame { return game }
        if tab != .home, let id = GameFocus.shared.focusedID {
            for prefix in ["lib-", "search-"] where id.hasPrefix(prefix) {
                let gameId = String(id.dropFirst(prefix.count))
                if let game = games.first(where: { $0.id == gameId }) { return game }
            }
        }
        return tab == .home ? featured : nil
    }

    /// Controller input on the Starlight screens
    func handlePad(_ event: GamepadInput.Event) {
        lastControllerInput = Date()
        let focus = GameFocus.shared
        if editingGame != nil {
            if event == .back { editingGame = nil }
            return
        }
        switch event {
        case .up: focus.move(.up)
        case .down: focus.move(.down)
        case .left: focus.move(.left)
        case .right: focus.move(.right)
        case .confirm: focus.activate()
        case .back:
            // A Settings text field being edited: ○ closes the keyboard first
            if focus.textEditing {
                focus.textEditing = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                return
            }
            if searchFieldFocused {
                searchFieldFocused = false
            } else if gameMenu != nil {
                closeGameMenu()
            } else if pcExpanded {
                closePC()
            } else if focus.handleBack() {
                // A page or viewer opened from the game page (or a Settings screen) goes back first
                break
            } else if detail != nil {
                closeDetail()
            } else if tab == .search {
                closeSearch()
            }
        case .search: openSearch(fromController: true)
        case .pc: togglePC()
        case .options:
            if gameMenu != nil {
                closeGameMenu()
            } else if let game = focusedOrFeaturedGame {
                openGameMenu(game)
            }
        case .play:
            if gameMenu == nil, !pcExpanded, let game = focusedOrFeaturedGame, game.isInstalled { launch(game) }
        case .previousTab: switchTab(by: -1)
        case .nextTab: switchTab(by: 1)
        }
    }


    // MARK: Handoff

    /// Where you are, for your other devices: the tab, the PC and the game page that's open (no keys or private data)
    func advertiseHandoff() {
        var info: [String: Any] = ["tab": tab.rawValue]
        if let host = selectedHost { info["host"] = host }
        var title = "Starlight \(tab.title)"
        if let game = detailGame, game.isInstalled {
            var gameInfo: [String: Any] = ["app": game.app]
            if let uuid = game.uuid { gameInfo["uuid"] = uuid }
            if let appid = game.steamAppId { gameInfo["steamAppId"] = appid }
            info["host"] = game.host
            info["game"] = gameInfo
            title = game.name
        }
        StarlightHandoff.shared.advertiseBrowse(info, title: title)
    }

    /// A game page to open once its PC's games are listed (from Handoff)
    private var pendingHandoffGame: (host: String, app: String, uuid: String?, steamAppId: Int?)?

    /// Browsing continued from another device: same tab, same PC (if it's paired here), same game page
    func continueBrowsing(_ info: [String: Any]) {
        if let raw = info["tab"] as? String, let tab = StarlightTab(rawValue: raw) {
            self.tab = tab
        }
        guard let host = info["host"] as? String, hosts.contains(where: { $0.id == host && $0.paired }) else { return }
        if selectedHost != host {
            onSelectHost?(host)
        }
        if let game = info["game"] as? [String: Any], let app = game["app"] as? String {
            pendingHandoffGame = (host, app, game["uuid"] as? String, (game["steamAppId"] as? NSNumber)?.intValue)
            openPendingHandoffGame()
        }
    }

    func openPendingHandoffGame() {
        guard let pending = pendingHandoffGame else { return }
        let onHost = games.filter { $0.host == pending.host && !$0.hidden }
        guard !onHost.isEmpty else { return }   // that PC's games aren't listed yet
        pendingHandoffGame = nil
        let match = onHost.first { pending.uuid != nil && $0.uuid == pending.uuid }
            ?? onHost.first { $0.app == pending.app }
            ?? onHost.first { pending.steamAppId != nil && $0.steamAppId == pending.steamAppId }
        guard let game = match else { return }
        if tab == .settings || tab == .search { tab = .home }
        openDetail(game, source: "handoff-\(game.id)")
    }

    /// The game the user tapped, else the running game, else the first of Continue Playing
    var featured: GameItem? {
        if let id = featuredId, let game = games.first(where: { $0.id == id }) { return game }
        return games.first(where: { $0.running }) ?? continueGames.first ?? libraryGames.first
    }

}

// MARK: - Artwork loading

extension View {
    func glassCapsule() -> some View {
        slGlass(Capsule())
    }

    @ViewBuilder
    func primaryGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func secondaryGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}


// MARK: - Spotlight

/// Ready to Play games in the iPhone's search, with their cover. Tapping one opens its game page.
enum StarlightSpotlight {
    static let domain = "games"
    static let pendingKey = "StarlightPendingOpenGame"
    private static var signature = ""
    private static let queue = DispatchQueue(label: "starlight.spotlight", qos: .utility)

    static func index(_ games: [GameItem]) {
        let ready = games.filter { $0.isInstalled && !$0.hidden }
        let newSignature = ready.map { "\($0.id)|\($0.name)|\($0.artStamp)" }.joined(separator: "\n")
        guard newSignature != signature else { return }
        signature = newSignature
        queue.async {
            let items = ready.map { game -> CSSearchableItem in
                let attributes = CSSearchableItemAttributeSet(contentType: UTType.content)
                attributes.title = game.name
                attributes.contentDescription = game.hostName.isEmpty ? "Ready to Play" : "Ready to Play on \(game.hostName)"
                attributes.keywords = ["game", "play", "Starlight"] + (game.steamAppId != nil ? ["Steam"] : [])
                if let path = game.gridPath, let image = UIImage(contentsOfFile: path) {
                    attributes.thumbnailData = thumbnail(image)
                }
                return CSSearchableItem(uniqueIdentifier: "game|" + game.id, domainIdentifier: domain, attributeSet: attributes)
            }
            let index = CSSearchableIndex.default()
            index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
                if !items.isEmpty { index.indexSearchableItems(items, completionHandler: nil) }
            }
        }
    }

    /// Small JPEG of the cover (Spotlight shows it at icon size)
    private static func thumbnail(_ image: UIImage) -> Data? {
        let width: CGFloat = 180
        let scale = width / max(image.size.width, 1)
        let size = CGSize(width: width, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.8)
    }
}
