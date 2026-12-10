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
    /// The screen in points (1920 × 1080 on every Apple TV). Full-screen art gets this size exactly: an image
    /// filling a flexible frame grows past the screen and pushes the text and buttons off its left edge.
    static var screen: CGSize { UIScreen.main.bounds.size }
}

/// The buttons over artwork, as in the Apple TV app: dark Liquid Glass at rest, white with dark content when
/// focused (lifted a little). Capsule for an action with a title, circle for an icon. Also for menus.
struct TVGlassButtonStyle: ButtonStyle {
    var circle = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButton(configuration: configuration, circle: circle)
    }

    private struct GlassButton: View {
        let configuration: ButtonStyleConfiguration
        let circle: Bool
        @Environment(\.isFocused) private var focused

        private var shape: AnyShape { circle ? AnyShape(Circle()) : AnyShape(Capsule()) }

        var body: some View {
            configuration.label
                .font(.system(size: 29, weight: .semibold))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(focused ? Color.black : Color.white)
                .padding(.horizontal, circle ? 0 : 40)
                .frame(minWidth: 76, minHeight: 76)
                .frame(width: circle ? 76 : nil)
                .background { background }
                .contentShape(shape)
                .scaleEffect(focused ? 1.1 : (configuration.isPressed ? 0.95 : 1))
                .shadow(color: .black.opacity(focused ? 0.4 : 0), radius: 18, y: 10)
                .animation(.easeOut(duration: 0.2), value: focused)
        }

        @ViewBuilder private var background: some View {
            if focused {
                shape.fill(.white)
            } else if #available(tvOS 26.0, *) {
                shape.fill(.black.opacity(0.2)).glassEffect(.regular, in: shape)
            } else {
                shape.fill(.black.opacity(0.3)).background(.ultraThinMaterial, in: shape)
            }
        }
    }
}

/// A game's artwork file (cover, background or logo), from the cache; a quiet placeholder while there's none
struct TVArtwork: View {
    let path: String?
    var fallback: String = ""
    var contentMode: ContentMode = .fill
    @ObservedObject private var revision = ArtworkRevision.shared

    var body: some View {
        if let image = ArtworkCache.shared.image(path) {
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

    var body: some View {
        Button {
            model.showDetail(game, in: row)
        } label: {
            ZStack(alignment: .bottomLeading) {
                TVArtwork(path: game.artPath("hero") ?? game.artPath("grid"), fallback: game.name)
                    .frame(width: width, height: width * 9 / 16)
                    .clipped()
                if let logo = game.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: width * 0.55, maxHeight: width * 0.16, alignment: .bottomLeading)
                        .padding(18)
                }
                if game.running {
                    Text(game.playTitle == "Join" ? "Playing" : "Running")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(TV.online, in: Capsule())
                        .foregroundStyle(.black)
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(width: width, height: width * 9 / 16)
        }
        .buttonStyle(.card)
        .contextMenu { TVGameMenuItems(game: game, model: model) }
        .accessibilityLabel(game.name)
    }
}

/// A row of game cards with its title, as on the Apple TV app's Home
struct TVGameRow: View {
    let title: String
    let games: [GameItem]
    @ObservedObject var model: TVModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, TV.margin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(games) { game in
                        VStack(alignment: .leading, spacing: 10) {
                            TVGameCard(game: game, model: model, row: games)
                            Text(game.name)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(width: 400, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, TV.margin)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}
