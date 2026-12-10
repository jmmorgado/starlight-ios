//
//  TVGameDetail.swift
//  Starlight (Apple TV)
//
//  The game page, over the screen as on the Apple TV app: a card per game, the ones beside it peeking at
//  the sides (left and right move to them), with the art, logo, Play and the other buttons, then the
//  trailers, screenshots and details from Steam further down.
//

import SwiftUI
import AVKit

struct TVGameDetailView: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    /// The page in the middle; left and right move to the games beside it, as on the Apple TV app
    @State private var centred: String?

    private static let sideInset: CGFloat = 110
    private static let spacing: CGFloat = 36

    private var games: [GameItem] {
        let row = model.detailGames.isEmpty ? [game] : model.detailGames
        // The latest state of each game (running, pinned…) from the library
        return row.map { item in model.library.games.first { $0.id == item.id } ?? item }
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Self.spacing) {
                ForEach(games) { item in
                    TVGamePage(game: item, model: model, onFocus: {
                        guard centred != item.id else { return }
                        withAnimation(.smooth(duration: 0.4)) { centred = item.id }
                    })
                    .frame(width: TV.screen.width - Self.sideInset * 2, height: TV.screen.height - 50)
                    .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
                    .opacity(centred == nil || centred == item.id ? 1 : 0.55)
                    .id(item.id)
                }
            }
            .scrollTargetLayout()
            .padding(.top, 50)
        }
        .scrollPosition(id: $centred, anchor: .center)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, Self.sideInset, for: .scrollContent)
        .scrollClipDisabled()
        .frame(width: TV.screen.width, height: TV.screen.height, alignment: .top)
        .background(Color.black.opacity(0.92))
        .ignoresSafeArea()
        .onAppear { centred = game.id }
    }
}

/// One game's page: its art behind the logo, a line about it, Play and the other buttons, then (further down)
/// the trailers, screenshots and details from Steam
struct TVGamePage: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    var onFocus: () -> Void
    @ObservedObject private var store = SteamStore.shared
    @State private var trailer: SteamMovie?
    @State private var screenshot: SteamScreenshot?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case play, menu, trailer, about, item(String) }

    private var current: GameItem { game }
    private var info: SteamStoreInfo? { current.steamAppId.flatMap { store.info[$0] } }
    private var pageSize: CGSize { CGSize(width: TV.screen.width - 220, height: TV.screen.height - 50) }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 60) {
                header
                if let info, !info.featuredMovies.isEmpty {
                    trailers(info.featuredMovies)
                }
                if let info, !info.screenshots.isEmpty {
                    screenshots(info.screenshots)
                }
                if let info {
                    about(info)
                }
            }
            .frame(width: pageSize.width, alignment: .leading)
            .padding(.bottom, 80)
        }
        .background(Color(white: 0.06))
        .defaultFocus($focus, .play)
        .onChange(of: focus) { _, field in
            if field != nil { onFocus() }
        }
        .task(id: game.id) {
            if let appid = current.steamAppId { await store.load(appid) }
        }
        .fullScreenCover(item: $trailer) { movie in
            TVVideoPlayer(url: URL(string: movie.hls))
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $screenshot) { shot in
            TVRemoteImage(url: URL(string: shot.full))
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .ignoresSafeArea()
        }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            TVArtwork(path: current.artPath("hero") ?? current.artPath("grid"))
                .frame(width: pageSize.width, height: pageSize.height)
                .clipped()
            LinearGradient(colors: [Color(white: 0.06), .black.opacity(0.35), .clear],
                           startPoint: .bottom, endPoint: .center)
            LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .leading, endPoint: .center)
            VStack(alignment: .leading, spacing: 22) {
                if let logo = current.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: 600, maxHeight: 220, alignment: .bottomLeading)
                } else {
                    Text(current.name)
                        .font(.system(size: 72, weight: .bold))
                        .lineLimit(2)
                        .frame(maxWidth: 900, alignment: .leading)
                }
                Text(subtitle)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                if let text = info?.shortDescription, !text.isEmpty {
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(4)
                        .frame(maxWidth: 820, alignment: .leading)
                }
                buttons
                    .padding(.top, 8)
            }
            .padding(.leading, 70)
            .padding(.bottom, 80)
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .focusSection()
    }

    private var buttons: some View {
        HStack(spacing: 22) {
            if current.isInstalled {
                Button {
                    model.play(current)
                } label: {
                    Label(current.playTitle, systemImage: "play.fill")
                }
                .buttonStyle(TVGlassButtonStyle())
                .focused($focus, equals: .play)
            }
            if !GameAction.menu(for: current, includePlay: false).isEmpty {
                Menu {
                    TVGameMenuItems(game: current, model: model, includePlay: false)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(TVGlassButtonStyle(circle: true))
                .focused($focus, equals: .menu)
                .accessibilityLabel("More")
            }
            if let movie = info?.featuredMovies.first ?? info?.movies.first {
                Button {
                    trailer = movie
                } label: {
                    Image(systemName: "film")
                }
                .buttonStyle(TVGlassButtonStyle(circle: true))
                .focused($focus, equals: .trailer)
                .accessibilityLabel("Watch Trailer")
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if current.running { parts.append(current.runningBadge) }
        if let info {
            if let genre = info.genres.first { parts.append(genre) }
            if !info.releaseDate.isEmpty { parts.append(info.releaseDate) }
        }
        if current.isInstalled { parts.append(current.hostName) } else { parts.append("Not on your PC") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func trailers(_ movies: [SteamMovie]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Trailers")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 70)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(movies) { movie in
                        Button {
                            trailer = movie
                        } label: {
                            ZStack {
                                TVRemoteImage(url: URL(string: movie.thumb))
                                    .frame(width: 560, height: 315)
                                    .clipped()
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 64))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                        .buttonStyle(.card)
                        .focused($focus, equals: .item("movie-\(movie.id)"))
                        .accessibilityLabel(movie.name)
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func screenshots(_ shots: [SteamScreenshot]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Screenshots")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 70)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(shots) { shot in
                        Button {
                            screenshot = shot
                        } label: {
                            TVRemoteImage(url: URL(string: shot.thumb))
                                .frame(width: 480, height: 270)
                                .clipped()
                        }
                        .buttonStyle(.card)
                        .focused($focus, equals: .item("shot-\(shot.id)"))
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func about(_ info: SteamStoreInfo) -> some View {
        HStack(alignment: .top, spacing: 80) {
            infoColumn("Developer", info.developers.joined(separator: ", "))
            infoColumn("Publisher", info.publishers.joined(separator: ", "))
            infoColumn("Genre", info.genres.prefix(3).joined(separator: ", "))
            infoColumn("Released", info.releaseDate)
        }
        .padding(.horizontal, 70)
        // Focusable so the remote can scroll down to it
        .focusable()
        .focused($focus, equals: .about)
    }

    @ViewBuilder private func infoColumn(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout)
            }
        }
    }
}

/// A trailer full screen, in the system player (sound, scrubbing, Menu closes it)
struct TVVideoPlayer: UIViewControllerRepresentable {
    let url: URL?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        if let url {
            let player = AVPlayer(url: url)
            controller.player = player
            player.play()
        }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
    }
}
