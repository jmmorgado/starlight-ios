//
//  GameActions.swift
//  Starlight
//
//  The game menu (a card's •••, a long press, the game page's •••) as data: which actions a game offers,
//  in what order and groups, with their titles and symbols. Every platform draws it with its own controls
//  and runs the chosen action through `perform`, so the menu stays the same everywhere.
//

import Foundation

enum GameAction: String, CaseIterable, Identifiable {
    case play
    /// Rubylight: take over the game another device is playing
    case continueHere
    case pin
    case unpin
    case copyLink
    case saveIcon
    case editArtwork
    case hide
    case show
    case quit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .play: return "Play"
        case .continueHere: return "Continue Here"
        case .pin: return "Pin"
        case .unpin: return "Unpin"
        case .copyLink: return "Copy Shortcut Link"
        case .saveIcon: return "Save Icon to Photos"
        case .editArtwork: return "Edit Artwork…"
        case .hide: return "Hide Game"
        case .show: return "Show Game"
        case .quit: return "Quit Game"
        }
    }

    /// Part of Starlight Pro: shown with a lock without it, and opens the Pro screen
    var proFeature: ProFeature? {
        switch self {
        case .continueHere: return .rubylight
        case .editArtwork: return .artwork
        default: return nil
        }
    }

    /// SF Symbol
    var symbol: String {
        if proFeature != nil, !ProStore.isPro { return "lock" }
        switch self {
        case .play: return "play.fill"
        case .continueHere: return "arrow.down.forward.and.arrow.up.backward"
        case .pin: return "pin"
        case .unpin: return "pin.slash"
        case .copyLink: return "link"
        case .saveIcon: return "photo"
        case .editArtwork: return "photo.on.rectangle.angled"
        case .hide: return "eye.slash"
        case .show: return "eye"
        case .quit: return "xmark.circle"
        }
    }

    var isDestructive: Bool { self == .quit }

    /// What a platform can do. Shortcut links and saving to Photos only exist on iPhone and iPad;
    /// the artwork editor isn't on Apple TV yet.
    struct Capabilities: OptionSet {
        let rawValue: Int
        static let shortcutLinks = Capabilities(rawValue: 1 << 0)
        static let photos = Capabilities(rawValue: 1 << 1)
        static let artworkEditor = Capabilities(rawValue: 1 << 2)

        static var current: Capabilities {
            #if os(iOS)
            return [.shortcutLinks, .photos, .artworkEditor]
            #else
            return []
            #endif
        }
    }

    /// The menu for a game, in groups (a divider goes between groups). `includePlay` puts Play first,
    /// for menus on cards (the game page has its own Play button).
    static func menu(for game: GameItem, includePlay: Bool, capabilities: Capabilities = .current) -> [[GameAction]] {
        guard game.isInstalled else {
            // Steam games that aren't on the PC: only the artwork can be changed
            return capabilities.contains(.artworkEditor) ? [[.editArtwork]] : []
        }
        var groups: [[GameAction]] = []
        if includePlay { groups.append([.play]) }
        if game.canContinueHere { groups.append([.continueHere]) }
        var main: [GameAction] = [game.pinned ? .unpin : .pin]
        if capabilities.contains(.shortcutLinks) { main.append(.copyLink) }
        if capabilities.contains(.photos) { main.append(.saveIcon) }
        if capabilities.contains(.artworkEditor) { main.append(.editArtwork) }
        main.append(game.hidden ? .show : .hide)
        if game.running { main.append(.quit) }
        groups.append(main)
        return groups
    }

    /// The name the streaming layer knows the action by (onAppAction); nil for actions the screens handle
    /// themselves (Play launches, Edit Artwork opens the editor)
    var streamingLayerName: String? {
        switch self {
        case .play, .editArtwork: return nil
        case .continueHere: return "continueHere"
        case .pin, .unpin: return "pin"
        case .copyLink: return "copyLink"
        case .saveIcon: return "saveIcon"
        case .hide, .show: return "hide"
        case .quit: return "quit"
        }
    }
}

extension LibraryStore {
    /// Runs a menu action that goes to the streaming layer. Play and Edit Artwork belong to the screens
    /// (Play may need a launch screen, Edit Artwork opens an editor), so they return false here.
    @discardableResult
    func perform(_ action: GameAction, on game: GameItem) -> Bool {
        if let feature = action.proFeature, !ProStore.isPro {
            ProStore.shared.ask(feature)
            return true
        }
        if action == .play {
            launch(game)
            return true
        }
        guard let name = action.streamingLayerName else { return false }
        self.action(name, game)
        return true
    }
}
