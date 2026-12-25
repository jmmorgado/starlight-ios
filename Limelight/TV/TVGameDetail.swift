//
//  TVGameDetail.swift
//  Starlight (Apple TV)
//
//  The game page, as on the Apple TV app. From a Home row it opens as a card over the screen, nothing
//  selected, the games beside it peeking at the sides (their art moves a little slower than the cards):
//    left / right   the game beside it
//    up             the card grows to fill the screen with its trailer (revealing the rest of the video);
//                   a hint at the top says so
//    down           the card grows around its text into the full page, Play selected
//    Back           leaves the page
//  On the full page, Back from further down goes to the top (Play selected); Back at the top shrinks it
//  back to the card. From the Library or Search it opens straight as the full page, on its own.
//  The trailer starts by itself, with sound, and keeps playing through all of this.
//

import SwiftUI
import AVKit
import UIKit

struct TVGameDetailView: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    @ObservedObject private var app = AppActivity.shared
    @ObservedObject private var store = SteamStore.shared
    @StateObject private var trailer = TrailerPlayer()
    /// The card in the middle
    @State private var centred: String?
    /// The game in front: the card with the focus (the scroll position can lag behind it or run ahead of it,
    /// so it isn't used for the trailer or the dimming)
    @State private var front: String
    /// The card grown over the screen: the full page or the trailer (nil: the cards)
    @State private var overlay: TVGamePage.Mode?
    /// The grown card has reached the full screen (animated from the card's frame and back)
    @State private var grown = false
    @FocusState private var focusedCard: String?
    /// The page has settled on the game it opened with: until then a stray focus move doesn't page
    @State private var settled = false

    init(game: GameItem, model: TVModel) {
        self.game = game
        self.model = model
        // Opens on its game, without scrolling to it from the first card
        _centred = State(initialValue: game.id)
        _front = State(initialValue: game.id)
    }

    static let sideInset: CGFloat = 110
    static let topInset: CGFloat = 50
    private static let spacing: CGFloat = 36
    /// Seconds on the art before the trailer starts (as on the Apple TV app)
    private static let trailerDelay: UInt64 = 3
    private static let grow = Animation.smooth(duration: 0.5)

    static var cardSize: CGSize {
        CGSize(width: TV.screen.width - sideInset * 2, height: TV.screen.height - topInset)
    }

    private var paged: Bool { model.detailPaged }

    private var games: [GameItem] {
        let row = model.detailGames.isEmpty ? [game] : model.detailGames
        // The latest state of each game (running, pinned…) from the library
        return row.map { item in model.library.games.first { $0.id == item.id } ?? item }
    }

    private var current: GameItem {
        let id = front
        return games.first { $0.id == id } ?? game
    }

    private var trailerAllowed: Bool {
        model.screenActive && app.active && TrailerAutoplay.allowed
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if paged {
                // Stays under the grown page: the games beside it slide out to their sides as it grows, and
                // back in as it shrinks
                cards
            }
            if let mode = overlay ?? (paged ? nil : .full) {
                let full = grown || !paged
                TVGamePage(game: current, model: model, trailer: trailer, mode: mode,
                           size: full ? TV.screen : Self.cardSize, grown: full, animateText: !paged,
                           onBack: back)
                    .frame(width: full ? TV.screen.width : Self.cardSize.width,
                           height: full ? TV.screen.height : Self.cardSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: full ? 0 : 40, style: .continuous))
                    .offset(x: full ? 0 : Self.sideInset, y: full ? 0 : Self.topInset)
            }
        }
        .frame(width: TV.screen.width, height: TV.screen.height, alignment: .topLeading)
        .background(Color.black)
        .ignoresSafeArea()
        .onAppear {
            centred = game.id
            if paged { focusedCard = game.id }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                // Opening from a Home row, the cards fade in: make sure the game's card has the focus
                if paged && focusedCard == nil && overlay == nil { focusedCard = front }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { settled = true }
        }
        // The trailer of the game in front, a few seconds after it settles
        .task(id: "\(current.id)|\(trailerAllowed)") {
            trailer.stop()
            guard trailerAllowed else { return }
            if let appid = current.steamAppId { await store.load(appid) }
            try? await Task.sleep(nanoseconds: Self.trailerDelay * 1_000_000_000)
            guard !Task.isCancelled, trailerAllowed,
                  let url = current.steamAppId.flatMap({ store.info[$0] })?.mainTrailerURL else { return }
            trailer.play(url) { trailer.stop() }
        }
        .onDisappear { trailer.stop() }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Self.spacing) {
                ForEach(games) { item in
                    TVGamePage(game: item, model: model, trailer: trailer, mode: .card, size: Self.cardSize,
                               // Stays current under the grown page, so its trailer is already showing when the
                               // page shrinks back (the art doesn't flash over the video)
                               grown: false, isCurrent: item.id == current.id,
                               animateText: true)
                        .frame(width: Self.cardSize.width, height: Self.cardSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
                        // The games beside it, dimmed (with black, so nothing behind shows through). The one in front
                        // is the one with the focus (the scroll position can lag behind it)
                        .overlay(Color.black.opacity(item.id == current.id ? 0 : 0.5)
                            .animation(TV.pageAnimation, value: front)
                            .allowsHitTesting(false))
                        .offset(x: slide(item))
                        // The card itself takes the focus (nothing in it is selected)
                        .focusable(overlay == nil)
                        .focusEffectDisabled()
                        .focused($focusedCard, equals: item.id)
                        // Up (remote or controller): the trailer full screen; down: the full page
                        .onMoveCommand { direction in
                            switch direction {
                            // Only while the trailer plays (not on a still picture)
                            case .up where trailer.playing: open(.trailer)
                            case .down: open(.full)
                            default: break
                            }
                        }
                        // Select (the remote's centre, a controller's A): the full page too, as down does
                        .onTapGesture { if overlay == nil { open(.full) } }
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
            .padding(.top, Self.topInset)
        }
        // Out of reach while a card is grown: the focus belongs to the grown page (Back and down shrink it)
        .disabled(overlay != nil)
        // Back on the cards: to the Home row, with the game in front selected there
        .onExitCommand(perform: overlay == nil ? { model.closePagedDetail(front: current.id) } : nil)
        .scrollPosition(id: $centred, anchor: .center)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, Self.sideInset, for: .scrollContent)
        .scrollClipDisabled()
        .frame(width: TV.screen.width, height: TV.screen.height, alignment: .top)
        .defaultFocus($focusedCard, current.id)
        .onChange(of: focusedCard) { _, id in
            guard let id, id != front else { return }
            guard settled else {
                // The focus landed on another card while the page was opening: back to its game
                focusedCard = front
                return
            }
            front = id
            withAnimation(TV.pageAnimation) { centred = id }
        }
    }

    /// While the card in front is grown, the games beside it are off the screen on their side
    private func slide(_ item: GameItem) -> CGFloat {
        guard overlay != nil, grown, item.id != current.id,
              let index = games.firstIndex(where: { $0.id == item.id }),
              let front = games.firstIndex(where: { $0.id == current.id }) else { return 0 }
        return index < front ? -TV.screen.width : TV.screen.width
    }

    /// The card in front grows from its frame to the whole screen
    private func open(_ mode: TVGamePage.Mode) {
        guard overlay == nil else { return }
        grown = false
        overlay = mode
        DispatchQueue.main.async {
            withAnimation(Self.grow) { grown = true }
        }
    }

    /// Back at the top of the full page, or on the trailer: shrink back to the card (or leave, from the Library)
    private func back() {
        guard paged else {
            model.detail = nil
            return
        }
        withAnimation(Self.grow) { grown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            overlay = nil
            focusedCard = current.id
        }
    }
}

/// One game: its art (and trailer) behind the logo, a line about it, Play and the game menu. The same view is the
/// card, the full page (trailers, screenshots and details further down) and the trailer full screen, so growing
/// from one to the other keeps the text and the video where they are.
struct TVGamePage: View {
    enum Mode: Equatable { case card, full, trailer }

    let game: GameItem
    @ObservedObject var model: TVModel
    @ObservedObject var trailer: TrailerPlayer
    let mode: Mode
    /// The size the page is drawn at (animated while growing)
    let size: CGSize
    /// At the full screen (a grown card, or the Library's page)
    let grown: Bool
    var isCurrent = true
    /// Fade the text in after the picture (not when a card grows: it's already there)
    var animateText = true
    /// Back at the top of the full page, or on the trailer
    var onBack: () -> Void = {}

    @ObservedObject private var store = SteamStore.shared
    @ObservedObject private var steam = SteamManager.shared
    @ObservedObject private var pro = ProStore.shared
    @State private var openTrailer: SteamMovie?
    @State private var screenshot: SteamScreenshot?
    @State private var article: SteamNewsItem?
    @State private var textShown = false
    /// A grown page shows its text from the first frame (it's already on the card under it)
    private var textVisible: Bool { textShown || !animateText }
    @FocusState private var focus: Field?

    private enum Field: Hashable { case play, menu, about, video, item(String) }

    private var current: GameItem { game }
    private var info: SteamStoreInfo? { current.steamAppId.flatMap { store.info[$0] } }
    private var showsTrailer: Bool { isCurrent && trailer.playing }
    /// The text keeps its place on screen as the card grows: the card's inset is added to the padding
    private var leading: CGFloat { 70 + (grown ? TVGameDetailView.sideInset : 0) }
    /// How much slower the art moves than the card, between neighbours
    private static let parallax: CGFloat = 0.25
    private var bottom: CGFloat { 70 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 60) {
                    header
                        .id("top")
                    if mode == .full {
                        sections
                    }
                }
                .frame(width: size.width, alignment: .leading)
                .padding(.bottom, mode == .full ? 80 : 0)
            }
            .scrollDisabled(mode != .full)
            .scrollClipDisabled(mode != .full)
            .onExitCommand(perform: mode == .card ? nil : {
                if mode == .trailer || focus == .play || focus == .menu || focus == nil {
                    onBack()
                } else {
                    // Further down: back to the top, Play selected
                    withAnimation(.smooth(duration: 0.4)) { proxy.scrollTo("top", anchor: .top) }
                    focus = current.isInstalled ? .play : .menu
                }
            })
        }
        .background(Color(white: 0.06))
        .defaultFocus($focus, mode == .trailer ? .video : (current.isInstalled ? .play : .menu))
        // Once grown, the focus goes where it belongs: Play on the full page (the menu for a game that isn't on
        // the PC), the video on the trailer
        .task(id: grown) {
            guard grown, mode != .card else { return }
            for _ in 0..<3 {
                try? await Task.sleep(nanoseconds: 60_000_000)
                let target: Field = mode == .trailer ? .video : (current.isInstalled ? .play : .menu)
                if focus == target { break }
                focus = target
            }
        }
        .onAppear { if !animateText { textShown = true } }
        .task(id: game.id) {
            guard animateText else { return }
            textShown = false
            if let appid = current.steamAppId { await store.load(appid) }
            try? await Task.sleep(nanoseconds: 300_000_000)
            withAnimation(.easeOut(duration: 0.45)) { textShown = true }
        }
        .fullScreenCover(item: $openTrailer) { movie in
            TVVideoPlayer(url: URL(string: movie.hls))
                .ignoresSafeArea()
        }
        // Patches, news and achievements, as on iPhone and iPad (achievements need Steam set up)
        .task(id: mode == .full ? game.id : nil) {
            guard mode == .full, let appid = current.steamAppId else { return }
            await store.load(appid)
            if steam.isConfigured { await steam.loadAchievements(appid) }
        }
        .fullScreenCover(item: $article) { item in
            TVNewsArticleView(item: item)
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
        if current.steamAppId != nil, !pro.isPro {
            TVProGameCard()
                .focused($focus, equals: .item("pro"))
                .padding(.leading, 180)
        }
        if let info, !info.featuredMovies.isEmpty {
            trailers(info.featuredMovies)
        }
        if let info, !info.screenshots.isEmpty {
            screenshots(info.screenshots)
        }
        // Steam store order, as on iPhone: patches, news, then achievements
        if let appid = current.steamAppId, let news = store.news[appid] {
            if !news.patches.isEmpty {
                newsRow("Patches", news.patches)
            }
            if !news.news.isEmpty {
                newsRow("News", news.news)
            }
        }
        if let appid = current.steamAppId, let stats = steam.achievements[appid], !stats.achievements.isEmpty {
            achievementsRow(stats)
        }
        if let info {
            about(info)
        }
    }

    private func newsRow(_ title: String, _ items: [SteamNewsItem]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(TV.rowTitleFont)
                .foregroundStyle(.secondary)
                .padding(.leading, 180)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(items) { item in
                        Button {
                            article = item
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                if let url = SteamText.imageURLs(inBBCode: item.contents).first {
                                    TVRemoteImage(url: url)
                                        .frame(width: 560, height: 315)
                                        .clipped()
                                } else {
                                    LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                                }
                                LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .bottom, endPoint: .center)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.75))
                                    Text(item.title)
                                        .font(.system(size: 26, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(22)
                            }
                            .frame(width: 560, height: 315)
                        }
                        .buttonStyle(.card)
                        .focused($focus, equals: .item("news-\(item.id)"))
                    }
                }
                .padding(.horizontal, 180)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func achievementsRow(_ stats: SteamAppStats) -> some View {
        // Unlocked first (most recent first), then the rest from the most common (Core: inDisplayOrder)
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text("Achievements")
                    .font(TV.rowTitleFont)
                    .foregroundStyle(.secondary)
                Text("\(stats.unlockedCount) of \(stats.achievements.count)")
                    .font(TV.metaFont)
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, 180)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(stats.achievements.inDisplayOrder) { achievement in
                        TVAchievementTile(achievement: achievement)
                            .focused($focus, equals: .item("ach-\(achievement.id)"))
                    }
                }
                .padding(.horizontal, 180)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            // The picture is laid out at the full screen and cut by the card: growing reveals the rest of it
            // (no zoom). On a card it also moves a little slower than the card (parallax)
            ZStack {
                TVArtwork(path: current.artPath("hero") ?? current.artPath("grid"),
                          remoteURL: current.isInstalled ? nil : current.steamAppId.flatMap { SteamManager.heroURL($0) })
                    .frame(width: TV.screen.width + 120, height: TV.screen.height)
                    .clipped()
                TrailerPlayerLayer(player: trailer.player)
                    .frame(width: TV.screen.width, height: TV.screen.height)
                    .opacity(showsTrailer ? 1 : 0)
                    .animation(.easeInOut(duration: 0.8), value: showsTrailer)
            }
            // The picture stays where it is on the screen while the card grows: only the part the card hid
            // shows up around it (the card isn't centred vertically on the screen)
            .offset(y: TV.screen.height / 2 - (grown ? 0 : TVGameDetailView.topInset) - size.height / 2)
            .frame(width: size.width, height: size.height)
            .visualEffect { content, proxy in
                content.offset(x: mode == .card ? -(proxy.frame(in: .scrollView(axis: .horizontal)).minX
                                                     - TVGameDetailView.sideInset) * Self.parallax : 0)
            }
            .clipped()
            Group {
                LinearGradient(colors: [Color(white: 0.06).opacity(0.9), .black.opacity(0.3), .clear],
                               startPoint: .bottom, endPoint: .center)
                LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .leading, endPoint: .center)
            }
            // Fade as the card grows into the trailer, and back as it shrinks
            .opacity(mode == .trailer && grown ? 0 : 1)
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
            .opacity(textVisible && !(mode == .trailer && grown) ? 1 : 0)
            // Nothing to choose while the trailer is full screen (its focus is on the video)
            .disabled(mode == .trailer)
            .offset(y: textVisible ? 0 : 16)
            .padding(.leading, leading)
            .padding(.bottom, bottom)
            if mode == .card && showsTrailer {
                // As on the Apple TV app: while the trailer plays, it is a press up away from full screen
                VStack(spacing: 4) {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Press up to watch in full screen")
                        .font(.system(size: 22, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .shadow(color: .black.opacity(0.5), radius: 8)
                .padding(.top, 24)
                .frame(width: size.width, height: size.height, alignment: .top)
                .opacity(textVisible ? 1 : 0)
                .allowsHitTesting(false)
            }
            if mode == .trailer {
                // Takes the focus on the trailer full screen (Back shrinks it)
                Color.clear
                    .frame(width: 10, height: 10)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($focus, equals: .video)
                    // Down leaves the full screen too, like Back
                    .onMoveCommand { direction in
                        if direction == .down { onBack() }
                    }
                    .onAppear { DispatchQueue.main.async { focus = .video } }
            }
        }
        .frame(width: size.width, height: size.height)
        .focusSection()
    }

    @ViewBuilder private var buttons: some View {
        if mode == .full {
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
                .padding(.leading, 180)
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
                .padding(.horizontal, 180)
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
                .padding(.leading, 180)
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
                .padding(.horizontal, 180)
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
        .padding(.horizontal, 180)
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

/// One achievement: its icon (grey while locked), name, and what it asks or how rare it is
private struct TVAchievementTile: View {
    let achievement: SteamAchievement

    var body: some View {
        Button {} label: {
            TVRemoteImage(url: URL(string: achievement.achieved ? achievement.icon : achievement.iconGray))
                .frame(width: 180, height: 180)
                .clipped()
        }
        .buttonStyle(.card)
        .overlay(alignment: .bottom) {
            VStack(spacing: 4) {
                Text(achievement.hidden && !achievement.achieved ? "Hidden Achievement" : achievement.name)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(2)
                if let percent = achievement.percent {
                    Text(String(format: "%.1f%% of players", percent))
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: 220)
            .offset(y: 90)
        }
        .padding(.bottom, 90)
        .opacity(achievement.achieved ? 1 : 0.7)
        .accessibilityLabel("\(achievement.name), \(achievement.achieved ? "unlocked" : "locked")")
    }
}

/// A Steam announcement full screen: its picture, title, date and text (the text scrolls with the remote)
struct TVNewsArticleView: View {
    let item: SteamNewsItem

    /// The text in paragraphs, each focusable so the remote can scroll through a long article
    private var paragraphs: [String] {
        item.contents
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 28) {
                if let url = SteamText.imageURLs(inBBCode: item.contents).first {
                    TVRemoteImage(url: url)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 1100, maxHeight: 520)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                Text(item.isPatch ? "Patch Notes" : "News")
                    .font(TV.metaFont)
                    .foregroundStyle(.secondary)
                Text(item.title)
                    .font(.system(size: 52, weight: .bold))
                Text(item.date.formatted(date: .long, time: .omitted) + (item.author.isEmpty ? "" : " · \(item.author)"))
                    .font(TV.metaFont)
                    .foregroundStyle(.secondary)
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(SteamText.attributed(fromBBCode: paragraph))
                        .font(TV.bodyFont)
                        .frame(maxWidth: 1300, alignment: .leading)
                        .focusable()
                        .focusEffectDisabled()
                }
            }
            .padding(.horizontal, 180)
            .padding(.vertical, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(white: 0.06).ignoresSafeArea())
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
