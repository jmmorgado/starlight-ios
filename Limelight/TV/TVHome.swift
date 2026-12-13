//
//  TVHome.swift
//  Starlight (Apple TV)
//
//  Home, as on the Apple TV app: a full-screen carousel of the games you played last (Continue Playing on
//  iPhone and iPad), its trailer starting by itself with sound, the first row of cards showing over the
//  bottom of the picture, then the same rows as on iPhone and iPad.
//

import SwiftUI
import AVFoundation
import Combine

struct TVHomeView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var app = AppActivity.shared
    /// Focus is on the rows: the carousel moves up and ends just above the first row, as on the Apple TV app
    @State private var inRows = false
    /// The carousel's trailer full screen (up on the carousel): the rows step aside
    @State private var carouselFull = false
    /// Where the focus is on the Home (nil: between two places, or gone from the Home)
    @State private var focusSpot: TVHomeSpot?
    /// Where it was last: coming back from the sidebar, the focus goes back there
    @State private var lastSpot: TVHomeSpot?
    /// The focus has been away from the Home (the sidebar) for a moment, not just moving between its rows
    @State private var away = false
    @State private var leaveToken = 0

    private var library: LibraryStore { model.library }

    /// The carousel: the games played last (as on iPhone and iPad), else what's ready to play
    private var carouselGames: [GameItem] { library.carouselGames(orReady: true) }

    var body: some View {
        Group {
            if library.currentHost == nil {
                TVEmptyState(model: model)
            } else if carouselGames.isEmpty {
                TVEmptyGames(model: model)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 56) {
                            TVCarousel(games: carouselGames, model: model,
                                       active: model.screenActive && model.detail == nil && model.pagedDetail == nil
                                           && model.tab == .home
                                           && app.active,
                                       onFocusChange: { has in
                                           if has { arrived(.carousel, proxy: proxy) } else { left(.carousel) }
                                       },
                                       onFullScreen: { full in
                                           withAnimation(TV.pageAnimation) { carouselFull = full }
                                       })
                                .id(Self.top)
                                // On the carousel, the first row comes up over the bottom of the picture; on the
                                // rows, the picture ends above them
                                .padding(.bottom, inRows ? -24 : -330)
                            rows { row, game in
                                if let game { arrived(.row(row, game), proxy: proxy) } else { left(.row(row, "")) }
                            }
                                .id(Self.firstRow)
                                // Fades out and back in place (nothing moves, the video stays where it is)
                                .opacity(carouselFull ? 0 : 1)
                                // Out of reach while hidden: down from the full screen goes back to the carousel
                                .disabled(carouselFull)
                        }
                        .frame(width: TV.screen.width, alignment: .leading)
                        .padding(.bottom, 80)
                    }
                    .scrollClipDisabled()
                }
            }
        }
        // A row's game opens into the cards: the Home moves forward from the chosen card and fades, and comes
        // back the same way
        // Back from the cards, the row selects the game that was in front: that is where the focus is now
        .onChange(of: model.returnTo) { _, target in
            if let target { lastSpot = .row(target.row, target.game) }
        }
        .scaleEffect(model.homeZoomed ? model.zoomScale : 1, anchor: model.zoomAnchor)
        .opacity(model.homeFaded ? 0 : 1)
        .ignoresSafeArea()
    }

    private static let top = "carousel"
    private static let firstRow = "rows"

    /// The focus came to a place on the Home
    private func arrived(_ spot: TVHomeSpot, proxy: ScrollViewProxy) {
        leaveToken += 1
        let comingBack = away
        away = false
        focusSpot = spot
        // Back from the sidebar somewhere else than where it was (the nearest place to the sidebar): back where
        // it was, without moving the Home
        if comingBack, let last = lastSpot, last != spot {
            model.homeFocusRequest = last
            return
        }
        lastSpot = spot
        switch spot {
        case .carousel:
            // Back up on the carousel: the top
            guard inRows else { return }
            withAnimation(TV.pageAnimation) {
                inRows = false
                proxy.scrollTo(Self.top, anchor: .top)
            }
        case .row:
            // Into the rows: the carousel moves up so the whole first row shows below it, as on the Apple TV app.
            // Only a row taking the focus does it: the focus going to the sidebar leaves the Home where it is
            guard !inRows else { return }
            withAnimation(TV.pageAnimation) {
                inRows = true
                proxy.scrollTo(Self.firstRow, anchor: UnitPoint(x: 0, y: 0.4))
            }
        }
    }

    /// The focus left a place on the Home: for another one (at once), or for the sidebar (nothing comes)
    private func left(_ spot: TVHomeSpot) {
        guard let current = focusSpot, Self.sameSection(current, spot) else { return }
        focusSpot = nil
        leaveToken += 1
        let token = leaveToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if token == leaveToken && focusSpot == nil { away = true }
        }
    }

    private static func sameSection(_ a: TVHomeSpot, _ b: TVHomeSpot) -> Bool {
        switch (a, b) {
        case (.carousel, .carousel): return true
        case (.row(let x, _), .row(let y, _)): return x == y
        default: return false
        }
    }

    @ViewBuilder private func rows(onFocus: @escaping (String, String?) -> Void) -> some View {
        if !library.playingGames.isEmpty {
            TVGameRow(title: "Playing Now", games: library.playingGames, model: model, onFocus: onFocus)
        }
        if !library.pinnedGames.isEmpty {
            TVGameRow(title: "Pinned", games: library.pinnedGames, model: model, onFocus: onFocus)
        }
        if !library.newOnPCGames.isEmpty {
            TVGameRow(title: "New on Your PC", games: library.newOnPCGames, model: model, onFocus: onFocus)
        }
        TVGameRow(title: "Ready to Play", games: library.libraryGames, model: model, onFocus: onFocus)
    }
}

/// The full-screen carousel: background art (or the trailer), the logo, a line about the game and the buttons,
/// with the page dots just above the first row
struct TVCarousel: View {
    let games: [GameItem]
    @ObservedObject var model: TVModel
    let active: Bool
    /// The focus came to the carousel (true) or left it (false)
    var onFocusChange: (Bool) -> Void = { _ in }
    /// Up on the carousel: its picture and trailer alone on the whole screen (true); Back: the Home again (false)
    var onFullScreen: (Bool) -> Void = { _ in }

    @StateObject private var trailer = TrailerPlayer()
    @ObservedObject private var store = SteamStore.shared
    @State private var index = 0
    @State private var elapsed: TimeInterval = 0
    @State private var trailerStarted = false
    @State private var fullScreen = false
    /// Going in or out of the full screen: the focus is between the buttons and the video for a moment, which
    /// isn't leaving the carousel (that would scroll down to the rows)
    @State private var switching = false
    @FocusState private var focused: Field?

    private enum Field: Hashable { case play, menu, info, next, video, previous }
    /// The arrow has been selected for a moment: only then does right (or Select) go to the next game. Right
    /// from the button before it only selects the arrow
    @State private var arrowReady = false
    /// Changing games: the art slides as between the cards on the game page, one game per press
    @State private var moving = false
    /// The game whose art slides out to its side while the new one comes in
    @State private var leaving: GameItem?
    /// 1: the next game comes in from the right; -1: the previous one from the left
    @State private var direction: CGFloat = 1
    /// The slide has run (the new game's art in place)
    @State private var slid = true
    /// The text shows this game: it fades out with the old game and back in with the new one (the buttons stay,
    /// with the focus on them)
    @State private var textGameID: String?
    @State private var textShown = true

    /// The gap between two games' art while they slide, and how much slower the art moves than its frame: the
    /// same as between the cards on the game page
    private static let gap: CGFloat = 36
    private static let parallax: CGFloat = 0.25
    /// How long a change of game takes (TV.pageAnimation)
    private static let slideTime: TimeInterval = 0.8

    /// Art, then trailer, then the next game (the same rules on every platform: Core/Steam/Trailers.swift)
    private static let clock = CarouselClock.standard
    /// One clock for the carousel. It has to live outside the view: a timer made in the view starts again every
    /// time the view is rebuilt (the library refreshes every 2 seconds), so it never got to the trailer.
    private static let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var game: GameItem { games[min(index, games.count - 1)] }
    private var textGame: GameItem { textGameID.flatMap { id in games.first { $0.id == id } } ?? game }
    private var size: CGSize { TV.screen }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background
            // Legibility: dark at the bottom and the left, as on the Apple TV app
            Group {
                LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.25), .clear],
                               startPoint: .bottom, endPoint: .center)
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .leading, endPoint: .center)
                details
                    .padding(.leading, TV.margin)
                    .padding(.bottom, 380)
                if games.count > 1 {
                    dots
                        .frame(width: size.width)
                        .padding(.bottom, 350)
                }
            }
            .opacity(fullScreen ? 0 : 1)
            // Hidden buttons can't take the focus (down must leave the full screen)
            .disabled(fullScreen)
            if trailer.playing && !fullScreen {
                // As on the game page: while the trailer plays, it is a press up away from full screen
                VStack(spacing: 4) {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Press up to watch in full screen")
                        .font(.system(size: 22, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .shadow(color: .black.opacity(0.5), radius: 8)
                // As low as on the game page (the card's top inset plus the same margin). Inside the frame, so
                // the carousel keeps its size and nothing else moves
                .padding(.top, TVGameDetailView.topInset + 24)
                .frame(width: size.width, height: size.height, alignment: .top)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            if fullScreen {
                // Holds the focus while the trailer is full screen (Back brings the Home back). At the top, so
                // taking the focus doesn't scroll the Home
                Color.clear
                    .frame(width: 10, height: 10)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($focused, equals: .video)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeInOut(duration: 0.6), value: trailer.playing && !fullScreen)
        .focusSection()
        .defaultFocus($focused, .play)
        .onChange(of: focused) { _, field in
            // Left from Play: the previous game, and the focus stays on Play
            if field == .previous {
                previous()
                focused = .play
                return
            }
            arrowReady = false
            if field == .next {
                // Arriving on the arrow only selects it; a moment later, right moves on
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    if focused == .next { arrowReady = true }
                }
            }
            if switching && field == nil { return }
            if field == nil {
                // The focus left the full-screen trailer (left, to the sidebar): the Home comes back as it was,
                // without taking the focus back. Otherwise the Home stays as it is: it only moves down when a
                // row takes the focus
                if fullScreen {
                    withAnimation(TV.pageAnimation) { fullScreen = false }
                    onFullScreen(false)
                }
                onFocusChange(false)
                return
            }
            onFocusChange(true)
        }
        // Back from the sidebar, where the focus was on the carousel: on Play, on the same game
        .onChange(of: model.homeFocusRequest) { _, request in
            guard request == .carousel else { return }
            model.homeFocusRequest = nil
            focused = .play
        }
        // Up from the buttons: the picture and trailer on the whole screen, as on the Apple TV app
        .onMoveCommand { direction in
            switch direction {
            // Right with the arrow already selected: the next game (the focus stays on the arrow)
            case .right where focused == .next && arrowReady && !fullScreen: advance()
            // Only while a trailer plays (not on a still picture)
            case .up where !fullScreen && trailer.playing: setFullScreen(true)
            case .down where fullScreen: setFullScreen(false)
            default: break
            }
        }
        .onExitCommand(perform: fullScreen ? { setFullScreen(false) } : nil)
        .onReceive(Self.ticker) { _ in step() }
        .onChange(of: active) { _, isActive in
            if !isActive { stopTrailer() }
        }
        .onChange(of: index) {
            elapsed = 0
            stopTrailer()
        }
        .task(id: game.id) {
            if let appid = game.steamAppId { await store.loadInfoOnly(appid) }
        }
        .onDisappear { stopTrailer() }
    }

    /// The art, and the old game's beside it while they change: the new one comes in from its side as the old one
    /// goes out of the other, dimmed, with the picture moving a little slower than its frame, as between the
    /// cards on the game page
    private var background: some View {
        let step = size.width + Self.gap
        let panels = (leaving.map { [$0] } ?? []) + [game]
        return ZStack {
            Color.black
            ForEach(panels) { item in
                let isLeaving = item.id != game.id
                let offset = isLeaving ? (slid ? -direction * step : 0) : (slid ? 0 : direction * step)
                artPanel(item, offset: offset, dimmed: isLeaving ? slid : !slid)
            }
            TrailerPlayerLayer(player: trailer.player)
                .frame(width: size.width, height: size.height)
                .opacity(trailer.playing && leaving == nil ? 1 : 0)
                .animation(.easeInOut(duration: leaving == nil ? 0.6 : 0.2), value: trailer.playing && leaving == nil)
        }
    }

    private func artPanel(_ item: GameItem, offset: CGFloat, dimmed: Bool) -> some View {
        TVArtwork(path: item.artPath("hero") ?? item.artPath("grid"),
                  remoteURL: item.isInstalled ? nil : item.steamAppId.flatMap { SteamManager.heroURL($0) })
            .frame(width: size.width, height: size.height)
            .offset(x: -offset * Self.parallax)
            .frame(width: size.width, height: size.height)
            .clipped()
            .overlay(Color.black.opacity(dimmed ? 0.5 : 0))
            .offset(x: offset)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Fades out as the game changes and back in once its art is in place (as on iPhone and iPad). The
            // buttons stay: the focus is on them
            VStack(alignment: .leading, spacing: 22) {
                if let logo = textGame.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                    TVArtwork(path: logo, contentMode: .fit)
                        .frame(maxWidth: 520, maxHeight: 180, alignment: .bottomLeading)
                } else {
                    Text(textGame.name)
                        .font(TV.titleFont)
                        .lineLimit(2)
                        .frame(maxWidth: 900, alignment: .leading)
                }
                Text(subtitle(textGame))
                    .font(TV.metaFont)
                    .foregroundStyle(.white.opacity(0.85))
                if let text = blurb(textGame) {
                    Text(text)
                        .font(TV.bodyFont)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                        .frame(maxWidth: 700, alignment: .leading)
                }
            }
            .opacity(textShown ? 1 : 0)
            .offset(y: textShown ? 0 : 16)
            HStack(spacing: 22) {
                // Left of Play, from the second game on: an invisible stop that goes back one game (left from Play
                // is the previous game; on the first game it isn't there, so left goes to the sidebar)
                if index > 0 && !fullScreen {
                    Color.white.opacity(0.02)
                        .frame(width: 2, height: 60)
                        // Only from Play: coming in from the sidebar, the focus lands on Play (not here, which
                        // would change the game)
                        .focusable(focused == .play || focused == .previous)
                        .focusEffectDisabled()
                        .focused($focused, equals: .previous)
                        .padding(.trailing, -24)
                        .accessibilityHidden(true)
                }
                Button {
                    model.play(game)
                } label: {
                    Label(game.playTitle, systemImage: "play.fill")
                }
                .tvButton()
                .focused($focused, equals: .play)

                Menu {
                    TVGameMenuItems(game: game, model: model, includePlay: false)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .tvButton(circle: true)
                .focused($focused, equals: .menu)
                .accessibilityLabel("More")

                Button {
                    // The game page on its own, full page (no games beside it)
                    model.showDetail(game, in: [game], paged: false)
                } label: {
                    Image(systemName: "info")
                }
                .tvButton(circle: true)
                .focused($focused, equals: .info)
                .accessibilityLabel("Game Details")

                if games.count > 1 {
                    Button {
                        advance()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    // Just the arrow; the white circle shows when it's selected
                    .buttonStyle(TVRevealCircleButtonStyle())
                    .focused($focused, equals: .next)
                    .accessibilityLabel("Next Game")
                }
            }
            .tint(.white)
        }
    }

    private var dots: some View {
        HStack(spacing: 10) {
            ForEach(games.indices, id: \.self) { i in
                if i == index {
                    // Fills with the art, then with the trailer as it plays (Core: CarouselClock.progress)
                    Capsule()
                        .fill(.white.opacity(0.35))
                        .frame(width: 34, height: 10)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(.white)
                                .frame(width: max(10, 34 * progress), height: 10)
                                .animation(.linear(duration: 0.5), value: progress)
                        }
                } else {
                    Circle()
                        .fill(.white.opacity(0.4))
                        .frame(width: 10, height: 10)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.black.opacity(0.25), in: Capsule())
        .animation(.easeInOut(duration: 0.3), value: index)
        .accessibilityHidden(true)
    }

    private var progress: Double {
        let item = trailerStarted ? trailer.player.currentItem : nil
        return Self.clock.progress(elapsed: elapsed,
                                   trailerTime: item == nil ? nil : trailer.player.currentTime().seconds,
                                   trailerDuration: item?.duration.seconds,
                                   expectsTrailer: Self.clock.expectsTrailer(game, store: store))
    }

    private func subtitle(_ item: GameItem) -> String { item.infoLine(item.steamAppId.flatMap { store.info[$0] }) }

    private func blurb(_ item: GameItem) -> String? {
        guard let appid = item.steamAppId, let text = store.info[appid]?.shortDescription, !text.isEmpty else { return nil }
        return text
    }

    // MARK: Trailer and auto-advance

    private func step() {
        guard active else { return }
        elapsed += 0.5
        if trailerStarted { return }
        switch Self.clock.step(elapsed: elapsed, game: game, store: store) {
        case .startTrailer(let url):
            trailerStarted = true
            trailer.play(url) { advance() }
        case .advance:
            advance()
        case .wait:
            break
        }
    }

    private func setFullScreen(_ full: Bool) {
        switching = true
        if full {
            withAnimation(TV.pageAnimation) { fullScreen = true }
            onFullScreen(true)
            DispatchQueue.main.async { focused = .video }
        } else {
            // Back on Play first; the rows come back (and become reachable) once it has the focus
            withAnimation(TV.pageAnimation) { fullScreen = false }
            focused = .play
            DispatchQueue.main.async { focused = .play }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if !full { onFullScreen(false) }
            switching = false
        }
    }

    private func advance() {
        if fullScreen { setFullScreen(false) }
        guard games.count > 1 else {
            stopTrailer()
            elapsed = 0
            return
        }
        move(to: (index + 1) % games.count, direction: 1)
    }

    private func previous() {
        if fullScreen { setFullScreen(false) }
        guard games.count > 1 else { return }
        move(to: (index - 1 + games.count) % games.count, direction: -1)
    }

    /// One game per press: presses (and a held button) during the slide are ignored
    private func move(to newIndex: Int, direction: CGFloat) {
        guard !moving, newIndex != index else { return }
        moving = true
        leaving = game
        self.direction = direction
        slid = false
        textGameID = game.id
        withAnimation(.easeOut(duration: 0.2)) { textShown = false }
        index = newIndex
        // The new art is laid out beside the old one first, then both slide
        DispatchQueue.main.async {
            withAnimation(TV.pageAnimation) { slid = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { textGameID = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.slideTime) {
            leaving = nil
            moving = false
            withAnimation(.easeOut(duration: 0.4)) { textShown = true }
        }
    }

    private func stopTrailer() {
        trailer.stop()
        trailerStarted = false
    }
}

/// No PC chosen yet: the PCs on the network (and the paired ones) to choose from, and Add PC by Address…, as in
/// the setup guide. A focus section, so the sidebar is still reachable from here
struct TVEmptyState: View {
    @ObservedObject var model: TVModel

    var body: some View {
        HStack(alignment: .top, spacing: 90) {
            VStack(alignment: .leading, spacing: 26) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 90))
                    .foregroundStyle(TV.accent)
                Text(model.library.pairedHosts.isEmpty ? "Pair a PC" : "Choose a PC")
                    .font(.system(size: 60, weight: .bold))
                Text(model.library.pairedHosts.isEmpty
                     ? "Choose your PC: Starlight shows a PIN to type on the PC."
                     : "Choose the PC to play from.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Setup Guide") { model.showOnboarding() }
                    .tvButton()
                    .padding(.top, 10)
            }
            .frame(width: 620, alignment: .leading)
            TVPCPicker(model: model) { host in
                if host.paired {
                    model.library.onSelectHost?(host.id)
                    model.tab = .home
                } else {
                    // Pairs: the PIN shows over the screen
                    model.library.onSelectHost?(host.id)
                }
            }
            .padding(44)
            .frame(width: 1000, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 40, style: .continuous).fill(Color.white.opacity(0.08)))
        }
        .padding(.top, 140)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .focusSection()
    }
}

/// A PC with no games to show (yet)
struct TVEmptyGames: View {
    @ObservedObject var model: TVModel

    var body: some View {
        VStack(spacing: 28) {
            Image(systemName: "square.stack")
                .font(.system(size: 80))
                .foregroundStyle(TV.accent)
            Text("No Games Yet")
                .font(.title2.weight(.bold))
            Text("Starlight lists the games your PC shares. Check that this Apple TV may list applications on the PC.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            if let host = model.library.currentHost, host.online {
                Button("Refresh Games") { model.library.hostAction("refresh", host) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
