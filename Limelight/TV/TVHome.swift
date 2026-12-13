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
                                       onFocusInside: { inside in
                                           withAnimation(TV.pageAnimation) {
                                               inRows = !inside
                                               // Into the rows: the carousel moves up so the whole first row
                                               // shows below it, as on the Apple TV app; back up: the top
                                               if inside {
                                                   proxy.scrollTo(Self.top, anchor: .top)
                                               } else {
                                                   proxy.scrollTo(Self.firstRow, anchor: UnitPoint(x: 0, y: 0.4))
                                               }
                                           }
                                       },
                                       onFullScreen: { full in
                                           withAnimation(TV.pageAnimation) { carouselFull = full }
                                       })
                                .id(Self.top)
                                // On the carousel, the first row comes up over the bottom of the picture; on the
                                // rows, the picture ends above them
                                .padding(.bottom, inRows ? -24 : -330)
                            rows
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
        .scaleEffect(model.homeZoomed ? model.zoomScale : 1, anchor: model.zoomAnchor)
        .opacity(model.homeFaded ? 0 : 1)
        .ignoresSafeArea()
    }

    private static let top = "carousel"
    private static let firstRow = "rows"

    @ViewBuilder private var rows: some View {
        if !library.playingGames.isEmpty {
            TVGameRow(title: "Playing Now", games: library.playingGames, model: model)
        }
        if !library.pinnedGames.isEmpty {
            TVGameRow(title: "Pinned", games: library.pinnedGames, model: model)
        }
        if !library.newOnPCGames.isEmpty {
            TVGameRow(title: "New on Your PC", games: library.newOnPCGames, model: model)
        }
        TVGameRow(title: "Ready to Play", games: library.libraryGames, model: model)
    }
}

/// The full-screen carousel: background art (or the trailer), the logo, a line about the game and the buttons,
/// with the page dots just above the first row
struct TVCarousel: View {
    let games: [GameItem]
    @ObservedObject var model: TVModel
    let active: Bool
    /// Focus came into the carousel (true) or left it for the rows (false)
    var onFocusInside: (Bool) -> Void = { _ in }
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
    /// The last direction pressed on the carousel: where the focus went when it leaves (left: the sidebar,
    /// down: the rows)
    @State private var lastMove: MoveCommandDirection?

    /// Art, then trailer, then the next game (the same rules on every platform: Core/Steam/Trailers.swift)
    private static let clock = CarouselClock.standard
    /// One clock for the carousel. It has to live outside the view: a timer made in the view starts again every
    /// time the view is rebuilt (the library refreshes every 2 seconds), so it never got to the trailer.
    private static let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var game: GameItem { games[min(index, games.count - 1)] }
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
            if switching && field == nil { return }
            // To the sidebar: the Home stays as it is (it only moves down when the rows take the focus)
            if field == nil && lastMove == .left && !fullScreen {
                return
            }
            // The focus left the full-screen trailer (left, to the sidebar): the Home comes back as it was,
            // without taking the focus back
            if field == nil && fullScreen {
                withAnimation(TV.pageAnimation) { fullScreen = false }
                onFullScreen(false)
            }
            onFocusInside(field != nil)
        }
        // Up from the buttons: the picture and trailer on the whole screen, as on the Apple TV app
        .onMoveCommand { direction in
            lastMove = direction
            switch direction {
            // Right from the arrow (the last button): the next game
            case .right where focused == .next && !fullScreen: advance()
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

    private var background: some View {
        ZStack {
            TVArtwork(path: game.artPath("hero") ?? game.artPath("grid"),
                      remoteURL: game.isInstalled ? nil : game.steamAppId.flatMap { SteamManager.heroURL($0) })
                .frame(width: size.width, height: size.height)
                .clipped()
                .id(game.id)
                .transition(.opacity)
            TrailerPlayerLayer(player: trailer.player)
                .frame(width: size.width, height: size.height)
                .opacity(trailer.playing ? 1 : 0)
                .animation(.easeInOut(duration: 0.6), value: trailer.playing)
        }
        .animation(.easeInOut(duration: 0.5), value: game.id)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let logo = game.artPath("logo"), ArtworkCache.shared.image(logo) != nil {
                TVArtwork(path: logo, contentMode: .fit)
                    .frame(maxWidth: 520, maxHeight: 180, alignment: .bottomLeading)
            } else {
                Text(game.name)
                    .font(TV.titleFont)
                    .lineLimit(2)
                    .frame(maxWidth: 900, alignment: .leading)
            }
            Text(subtitle)
                .font(TV.metaFont)
                .foregroundStyle(.white.opacity(0.85))
            if let blurb = blurb {
                Text(blurb)
                    .font(TV.bodyFont)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .frame(maxWidth: 700, alignment: .leading)
            }
            HStack(spacing: 22) {
                // Left of Play, from the second game on: an invisible stop that goes back one game (left from Play
                // is the previous game; on the first game it isn't there, so left goes to the sidebar)
                if index > 0 && !fullScreen {
                    Color.white.opacity(0.02)
                        .frame(width: 2, height: 60)
                        .focusable()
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

    private var subtitle: String { game.infoLine(game.steamAppId.flatMap { store.info[$0] }) }

    private var blurb: String? {
        guard let appid = game.steamAppId, let text = store.info[appid]?.shortDescription, !text.isEmpty else { return nil }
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
        index = (index + 1) % games.count
    }

    private func previous() {
        if fullScreen { setFullScreen(false) }
        guard games.count > 1 else { return }
        index = (index - 1 + games.count) % games.count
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
