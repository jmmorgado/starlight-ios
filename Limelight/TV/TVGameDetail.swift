//
//  TVGameDetail.swift
//  Starlight (Apple TV)
//
//  The game page, full screen over the sidebar: background art, logo, Play and the game menu, what Steam
//  says about the game, then its trailers and screenshots.
//

import SwiftUI
import AVKit

struct TVGameDetailView: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    @ObservedObject private var store = SteamStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var trailer: SteamMovie?
    @State private var screenshot: SteamScreenshot?

    /// The latest state of this game (running, pinned…) from the library
    private var current: GameItem {
        model.library.games.first { $0.id == game.id } ?? game
    }

    private var info: SteamStoreInfo? { current.steamAppId.flatMap { store.info[$0] } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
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
                .padding(.bottom, 80)
            }
            .scrollClipDisabled()
        }
        .ignoresSafeArea()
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
                .frame(height: 1080)
                .frame(maxWidth: .infinity)
                .clipped()
            LinearGradient(colors: [.black, .black.opacity(0.3), .clear], startPoint: .bottom, endPoint: .center)
            LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .leading, endPoint: .center)
            VStack(alignment: .leading, spacing: 24) {
                if let logo = current.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: 640, maxHeight: 240, alignment: .bottomLeading)
                } else {
                    Text(current.name)
                        .font(.system(size: 76, weight: .bold))
                        .lineLimit(2)
                        .frame(maxWidth: 1000, alignment: .leading)
                }
                Text(subtitle)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                if let text = info?.shortDescription, !text.isEmpty {
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(3)
                        .frame(maxWidth: 900, alignment: .leading)
                }
                HStack(spacing: 24) {
                    if current.isInstalled {
                        Button {
                            model.play(current)
                        } label: {
                            Label(current.playTitle, systemImage: "play.fill")
                                .font(.headline)
                                .padding(.horizontal, 26)
                        }
                    }
                    let menu = GameAction.menu(for: current, includePlay: false)
                    if !menu.isEmpty {
                        Menu {
                            TVGameMenuItems(game: current, model: model, includePlay: false)
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                    }
                }
            }
            .padding(.leading, TV.margin)
            .padding(.bottom, 90)
        }
        .focusSection()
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
                .padding(.leading, TV.margin)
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
                        .accessibilityLabel(movie.name)
                    }
                }
                .padding(.horizontal, TV.margin)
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
                .padding(.leading, TV.margin)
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
                    }
                }
                .padding(.horizontal, TV.margin)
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
        .padding(.horizontal, TV.margin)
        // Focusable so the remote can scroll down to it
        .focusable()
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
