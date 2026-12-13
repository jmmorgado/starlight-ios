//
//  TVComponents.swift
//  Starlight (Apple TV)
//
//  Pieces the Apple TV screens share: colours, artwork, game cards and the game menu.
//

import SwiftUI
import UIKit

enum TV {
    /// Starlight's gold (the same as SL.accent on iPhone and iPad)
    static let accent = Color(red: 219 / 255, green: 184 / 255, blue: 107 / 255)
    static let online = Color.green
    static let offline = Color.gray
    static let warn = Color.orange
    /// Left margin of the screens (the collapsed sidebar sits above it)
    static let margin: CGFloat = 80
    /// Moving between big things (the games beside each other on the game page, the carousel and the rows on
    /// the Home): slow and soft, as on the Apple TV app, and the same everywhere
    static let pageAnimation = Animation.smooth(duration: 0.8)
    /// The screen in points (1920 × 1080 on every Apple TV). Full-screen art gets this size exactly: an image
    /// filling a flexible frame grows past the screen and pushes the text and buttons off its left edge.
    static var screen: CGSize { UIScreen.main.bounds.size }
}

/// Text sizes of the Apple TV app's Home and title pages (the system's text styles read too big over artwork)
extension TV {
    static let titleFont = Font.system(size: 58, weight: .bold)
    static let metaFont = Font.system(size: 25, weight: .semibold)
    static let bodyFont = Font.system(size: 25)
    static let rowTitleFont = Font.system(size: 31, weight: .semibold)
    static let cardTitleFont = Font.system(size: 23, weight: .medium)
}

extension View {
    /// The system's own buttons (Liquid Glass on tvOS 26, white when focused): a capsule for an action with
    /// a title, a circle for an icon. Also for menus shown as buttons.
    func tvButton(circle: Bool = false) -> some View {
        self
            .buttonStyle(.bordered)
            .buttonBorderShape(circle ? .circle : .capsule)
            .font(.system(size: 26, weight: .semibold))
    }
}

/// A circle button that is just its symbol until it's selected, then the white circle of the Apple TV app's
/// buttons (the carousel's Next arrow)
struct TVRevealCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Reveal(configuration: configuration)
    }

    struct Reveal: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(focused ? Color.black : Color.white)
                .frame(width: 66, height: 66)
                .background(Circle().fill(focused ? Color.white : Color.clear))
                .scaleEffect(focused ? (configuration.isPressed ? 1.0 : 1.1) : 1)
                .shadow(color: .black.opacity(focused ? 0.35 : 0), radius: 14, y: 8)
                .animation(.easeOut(duration: 0.18), value: focused)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// A game's artwork file (cover, background or logo), from the cache; a quiet placeholder while there's none
struct TVArtwork: View {
    let path: String?
    var fallback: String = ""
    var contentMode: ContentMode = .fill
    /// Steam's own artwork, for games that aren't on the PC (no artwork downloaded for them), as on iPhone
    var remoteURL: URL? = nil
    @ObservedObject private var revision = ArtworkRevision.shared
    @State private var remote: UIImage?

    var body: some View {
        if let image = ArtworkCache.shared.image(path) ?? remote {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            ZStack {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if !fallback.isEmpty {
                    Text(fallback)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(16)
                }
            }
            .task(id: remoteURL) {
                guard let url = remoteURL else { return }
                if let cached = ImageStore.shared.cachedImage(for: url) {
                    remote = cached
                    return
                }
                remote = await withCheckedContinuation { continuation in
                    ImageStore.shared.load(url) { continuation.resume(returning: $0) }
                }
            }
        }
    }
}

/// An image from the web (Steam screenshots, trailer posters), cached on the device
struct TVRemoteImage: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(white: 0.12)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let cached = ImageStore.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = await withCheckedContinuation { continuation in
                ImageStore.shared.load(url) { continuation.resume(returning: $0) }
            }
        }
    }
}

/// The game menu (GameAction, the same as on iPhone and iPad) as context menu items
struct TVGameMenuItems: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    var includePlay = true

    var body: some View {
        let groups = GameAction.menu(for: game, includePlay: includePlay)
        ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
            if index > 0 { Divider() }
            ForEach(group) { action in
                Button(role: action.isDestructive ? .destructive : nil) {
                    model.perform(action, on: game)
                } label: {
                    Label(action.title, systemImage: action.symbol)
                }
            }
        }
    }
}

/// A landscape game card: the cover with the system's focus lift and parallax, the name underneath.
/// Select opens the game page; press and hold opens the game menu.
struct TVGameCard: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    var width: CGFloat = 400
    /// The games beside it (its row or grid): the game page moves through them left and right
    var row: [GameItem] = []
    /// Home rows open the game page as cards that move to the games beside it; the Library and Search open
    /// it full screen, on its own
    var paged = true
    /// The row's name (the Home goes back to it with this game selected)
    var rowTitle: String? = nil
    /// Where the card is on the screen: the zoom into the cards starts there
    @State private var frame: CGRect = .zero

    var body: some View {
        Button {
            model.showDetail(game, in: row, paged: paged, row: rowTitle, from: frame)
        } label: {
            ZStack(alignment: .bottomLeading) {
                TVArtwork(path: game.artPath("hero") ?? game.artPath("grid"), fallback: game.name,
                          remoteURL: game.isInstalled ? nil : game.steamAppId.flatMap { SteamManager.heroURL($0) })
                    .frame(width: width, height: width * 9 / 16)
                    .clipped()
                // The logo in the middle of the card, as on iPhone and iPad
                if let logo = game.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    Color.black.opacity(0.15)
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: width * 0.6, maxHeight: width * 0.28)
                        .shadow(color: .black.opacity(0.5), radius: 12)
                        .frame(width: width, height: width * 9 / 16)
                }
                if game.running {
                    Text(game.playTitle == "Join" ? "Playing" : "Running")
                        .font(.system(size: 17, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .foregroundStyle(.white)
                        // A native grey glass, not a colour (as the Apple TV app's badges)
                        .background(.thinMaterial, in: Capsule())
                        .environment(\.colorScheme, .dark)
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(width: width, height: width * 9 / 16)
        }
        .buttonStyle(.card)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
            // Only where it sits on the Home (not while the Home is zoomed into the cards)
            if model.pagedDetail == nil { frame = newFrame }
        }
        .contextMenu { TVGameMenuItems(game: game, model: model) }
        .accessibilityLabel(game.name)
    }
}

/// A row of game cards with its title, as on the Apple TV app's Home
struct TVGameRow: View {
    let title: String
    let games: [GameItem]
    @ObservedObject var model: TVModel
    /// The focus came to a card of the row (its title and the game) or left the row (nil)
    var onFocus: (String, String?) -> Void = { _, _ in }
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(TV.rowTitleFont)
                .foregroundStyle(.secondary)
                .padding(.leading, TV.margin)
            ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(games) { game in
                        VStack(alignment: .leading, spacing: 10) {
                            TVGameCard(game: game, model: model, row: games, rowTitle: title)
                                .focused($focused, equals: game.id)
                            Text(game.name)
                                .font(TV.cardTitleFont)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(width: 400, alignment: .leading)
                        }
                        .id(game.id)
                    }
                }
                .padding(.horizontal, TV.margin)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
            // Back from the cards: the game that was in front is selected here (in view, without a scroll
            // animation, since the row is coming back into place)
            .onChange(of: model.returnTo) { _, target in
                guard let target, target.row == title, games.contains(where: { $0.id == target.game }) else { return }
                // Where the chosen card was, so the Home shrinks back into it (the row's ends can't go further)
                let width = TV.screen.width - 400
                let x = target.frame.width > 0 ? min(max(target.frame.minX / width, 0), 1) : 0.5
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { proxy.scrollTo(target.game, anchor: UnitPoint(x: x, y: 0.5)) }
            }
            // The focus once the Home can take it again (the cards are gone)
            .onChange(of: model.pagedDetail == nil) { _, closed in
                guard closed, let target = model.returnTo, target.row == title else { return }
                DispatchQueue.main.async {
                    focused = target.game
                    model.returnTo = nil
                }
            }
            }
        }
        .focusSection()
        .onChange(of: focused) { _, id in
            onFocus(title, id)
        }
        // Back from the sidebar, where the focus was on this row: on the same game
        .onChange(of: model.homeFocusRequest) { _, request in
            guard case .row(let row, let game)? = request, row == title,
                  games.contains(where: { $0.id == game }) else { return }
            model.homeFocusRequest = nil
            focused = game
        }
    }
}
