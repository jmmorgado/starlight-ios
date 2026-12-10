//
//  TVGameDetail.swift
//  Starlight (Apple TV)
//
//  The game page, as on the Apple TV app. From a Home row it opens as a card over the screen, nothing
//  selected, the games beside it peeking at the sides:
//    left / right   the game beside it
//    up             its trailer full screen, in the system player
//    down           the full page, Play selected (the card grows to fill the screen)
//    Back           leaves the page
//  On the full page, Back from further down goes to the top (Play selected); Back at the top goes back to
//  the card. From the Library or Search it opens straight as the full page, on its own; Back at the top
//  leaves. Its trailer starts by itself, with sound.
//

import SwiftUI
import AVKit

struct TVGameDetailView: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    @ObservedObject private var app = TVAppState.shared
    @ObservedObject private var store = SteamStore.shared
    @StateObject private var trailer = TVTrailerPlayer()
    /// The card in the middle
    @State private var centred: String?
    /// The full page is showing (always, when opened from the Library)
    @State private var expanded = false
    /// The trailer full screen
    @State private var trailerFull = false
    @FocusState private var focusedCard: String?

    private static let sideInset: CGFloat = 110
    private static let spacing: CGFloat = 36
    /// Seconds on the art before the trailer starts (as on the Apple TV app)
    private static let trailerDelay: UInt64 = 3

    private var paged: Bool { model.detailPaged }

    private var games: [GameItem] {
        let row = model.detailGames.isEmpty ? [game] : model.detailGames
        // The latest state of each game (running, pinned…) from the library
        return row.map { item in model.library.games.first { $0.id == item.id } ?? item }
    }

    private var current: GameItem {
        let id = centred ?? game.id
        return games.first { $0.id == id } ?? game
    }

    private var trailerAllowed: Bool {
        // Not tied to the full-screen trailer: opening it mustn't restart (or stop) the trailer
        model.screenActive && app.active && TrailerAutoplay.allowed
    }

    var body: some View {
        ZStack {
            if paged {
                cards
                    .opacity(expanded ? 0 : 1)
                    .allowsHitTesting(!expanded)
            }
            if expanded || !paged {
                TVGamePage(game: current, model: model, trailer: trailer, full: true,
                           onBackAtTop: {
                               if paged {
                                   expanded = false
                                   focusedCard = current.id
                               } else {
                                   model.detail = nil
                               }
                           })
                    .frame(width: TV.screen.width, height: TV.screen.height)
                    .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity),
                                            removal: .scale(scale: 0.92).combined(with: .opacity)))
            }
        }
        .frame(width: TV.screen.width, height: TV.screen.height)
        .background(Color.black.opacity(paged && !expanded ? 0.92 : 1))
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.5), value: expanded)
        .onAppear {
            centred = game.id
            if paged { focusedCard = game.id }
        }
        // The trailer of the game in front, a few seconds after it settles; stopped by anything else
        .task(id: "\(current.id)|\(trailerAllowed)") {
            trailer.stop()
            guard trailerAllowed else { return }
            if let appid = current.steamAppId { await store.load(appid) }
            try? await Task.sleep(nanoseconds: Self.trailerDelay * 1_000_000_000)
            guard !Task.isCancelled, trailerAllowed,
                  let url = current.steamAppId.flatMap({ store.info[$0] })?.mainTrailerURL else { return }
            trailer.play(url) { trailer.stop() }
        }
        .fullScreenCover(isPresented: $trailerFull) {
            TVPlayerController(player: trailer.player)
                .ignoresSafeArea()
        }
        .onDisappear { trailer.stop() }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Self.spacing) {
                ForEach(games) { item in
                    TVGamePage(game: item, model: model, trailer: trailer, full: false,
                               isCurrent: item.id == current.id)
                        .frame(width: TV.screen.width - Self.sideInset * 2, height: TV.screen.height - 50)
                        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
                        .opacity(item.id == current.id ? 1 : 0.5)
                        // The card itself takes the focus (nothing in it is selected): left and right move
                        // between cards, up and down open the trailer and the full page
                        .focusable(!expanded)
                        .focusEffectDisabled()
                        .focused($focusedCard, equals: item.id)
                        .onMoveCommand { direction in
                            switch direction {
                            case .down: expanded = true
                            case .up: openTrailer()
                            default: break
                            }
                        }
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
        .onChange(of: focusedCard) { _, id in
            guard let id, id != centred else { return }
            withAnimation(.smooth(duration: 0.45)) { centred = id }
        }
    }

    /// Up on a card: its trailer full screen, from where it is (or from the start, if it hadn't started)
    private func openTrailer() {
        if trailer.player.currentItem == nil {
            guard let url = current.steamAppId.flatMap({ store.info[$0] })?.mainTrailerURL else { return }
            trailer.play(url) { trailerFull = false }
        }
        trailerFull = true
    }
}

/// The background trailer in the system player, full screen (Back returns to the card; it keeps playing there)
struct TVPlayerController: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}

/// One game: its art (and trailer) behind the logo, a line about it, Play and the game menu. As a card nothing
/// in it can be selected (the card is); as the full page Play is selected and the trailers, screenshots and
/// details follow further down.
struct TVGamePage: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    @ObservedObject var trailer: TVTrailerPlayer
    /// The full page (true) or a card (false)
    let full: Bool
    var isCurrent = true
    /// Back with Play (or the menu) selected, at the top of the full page
    var onBackAtTop: () -> Void = {}

    @ObservedObject private var store = SteamStore.shared
    @State private var openTrailer: SteamMovie?
    @State private var screenshot: SteamScreenshot?
    /// The text comes in after the picture, as on the Apple TV app
    @State private var textShown = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case play, menu, about, item(String) }

    private var current: GameItem { game }
    private var info: SteamStoreInfo? { current.steamAppId.flatMap { store.info[$0] } }
    private var size: CGSize {
        full ? TV.screen : CGSize(width: TV.screen.width - 220, height: TV.screen.height - 50)
    }
    private var showsTrailer: Bool { isCurrent && trailer.playing }

    var body: some View {
        Group {
            if full {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 60) {
                            header
                                .id("top")
                            sections
                        }
                        .frame(width: size.width, alignment: .leading)
                        .padding(.bottom, 80)
                    }
                    .onExitCommand {
                        if focus == .play || focus == .menu || focus == nil {
                            onBackAtTop()
                        } else {
                            // Further down: back to the top, Play selected
                            withAnimation(.smooth(duration: 0.4)) { proxy.scrollTo("top", anchor: .top) }
                            focus = current.isInstalled ? .play : .menu
                        }
                    }
                }
                .background(Color(white: 0.06))
                .defaultFocus($focus, current.isInstalled ? .play : .menu)
            } else {
                header
            }
        }
        .task(id: game.id) {
            textShown = false
            if let appid = current.steamAppId { await store.load(appid) }
            try? await Task.sleep(nanoseconds: 300_000_000)
            withAnimation(.easeOut(duration: 0.45)) { textShown = true }
        }
        .fullScreenCover(item: $openTrailer) { movie in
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

    @ViewBuilder private var sections: some View {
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

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            TVArtwork(path: current.artPath("hero") ?? current.artPath("grid"))
                .frame(width: size.width, height: size.height)
                .clipped()
            TVPlayerLayer(player: trailer.player)
                .frame(width: size.width, height: size.height)
                .opacity(showsTrailer ? 1 : 0)
                .animation(.easeInOut(duration: 0.8), value: showsTrailer)
            LinearGradient(colors: [Color(white: 0.06).opacity(full ? 1 : 0.85), .black.opacity(0.3), .clear],
                           startPoint: .bottom, endPoint: .center)
            LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .leading, endPoint: .center)
            VStack(alignment: .leading, spacing: 16) {
                if let logo = current.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: 480, maxHeight: 170, alignment: .bottomLeading)
                } else {
                    Text(current.name)
                        .font(TV.titleFont)
                        .lineLimit(2)
                        .frame(maxWidth: 820, alignment: .leading)
                }
                Text(subtitle)
                    .font(TV.metaFont)
                    .foregroundStyle(.white.opacity(0.85))
                if let text = info?.shortDescription, !text.isEmpty {
                    Text(text)
                        .font(TV.bodyFont)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(4)
                        .frame(maxWidth: 720, alignment: .leading)
                }
                buttons
                    .padding(.top, 10)
            }
            .opacity(textShown ? 1 : 0)
            .offset(y: textShown ? 0 : 16)
            .padding(.leading, full ? 90 : 70)
            .padding(.bottom, 70)
        }
        .frame(width: size.width, height: size.height)
        .focusSection()
    }

    @ViewBuilder private var buttons: some View {
        if full {
            HStack(spacing: 20) {
                if current.isInstalled {
                    Button {
                        model.play(current)
                    } label: {
                        Label(current.playTitle, systemImage: "play.fill")
                    }
                    .tvButton()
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
                    .tvButton(circle: true)
                    .focused($focus, equals: .menu)
                    .accessibilityLabel("More")
                }
            }
        } else {
            // On a card the buttons are shown but not selectable (the card is); down selects Play
            HStack(spacing: 20) {
                if current.isInstalled {
                    Label(current.playTitle, systemImage: "play.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .padding(.horizontal, 36)
                        .frame(height: 66)
                        .background(.regularMaterial, in: Capsule())
                }
                Image(systemName: "ellipsis")
                    .font(.system(size: 26, weight: .semibold))
                    .frame(width: 66, height: 66)
                    .background(.regularMaterial, in: Circle())
            }
            .accessibilityHidden(true)
        }
    }

    private var subtitle: String { current.infoLine(info, withDate: true) }

    private func trailers(_ movies: [SteamMovie]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Trailers")
                .font(TV.rowTitleFont)
                .foregroundStyle(.secondary)
                .padding(.leading, 90)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(movies) { movie in
                        Button {
                            openTrailer = movie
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
                .padding(.horizontal, 90)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func screenshots(_ shots: [SteamScreenshot]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Screenshots")
                .font(TV.rowTitleFont)
                .foregroundStyle(.secondary)
                .padding(.leading, 90)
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
                .padding(.horizontal, 90)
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
        .padding(.horizontal, 90)
        // Focusable so the remote can scroll down to it
        .focusable()
        .focused($focus, equals: .about)
    }

    @ViewBuilder private func infoColumn(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(TV.metaFont)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(TV.bodyFont)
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
