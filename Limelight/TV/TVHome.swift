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
    @Environment(\.scenePhase) private var scenePhase
    /// Focus is on the rows: the carousel moves up and ends just above the first row, as on the Apple TV app
    @State private var inRows = false

    private var library: LibraryStore { model.library }

    /// The carousel: the games played last (as on iPhone and iPad), else what's ready to play
    private var carouselGames: [GameItem] {
        let recent = Array(library.continueGames.prefix(5))
        return recent.isEmpty ? Array(library.libraryGames.prefix(5)) : recent
    }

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
                                       active: model.screenActive && model.detail == nil && model.tab == .home
                                           && scenePhase == .active,
                                       onFocusInside: { inside in
                                           withAnimation(.smooth(duration: 0.45)) {
                                               inRows = !inside
                                               if inside { proxy.scrollTo(Self.top, anchor: .top) }
                                           }
                                       })
                                .id(Self.top)
                                // On the carousel, the first row comes up over the bottom of the picture; on the
                                // rows, the picture ends above them
                                .padding(.bottom, inRows ? -24 : -330)
                            rows
                        }
                        .frame(width: TV.screen.width, alignment: .leading)
                        .padding(.bottom, 80)
                    }
                    .scrollClipDisabled()
                }
            }
        }
        .ignoresSafeArea()
    }

    private static let top = "carousel"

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

/// The trailer behind the carousel: Steam's first featured trailer, with sound, after a few seconds on a game
final class TVTrailerPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var playing = false
    private var endObserver: Any?
    private var statusObserver: NSKeyValueObservation?

    init() {
        player.isMuted = false
        player.actionAtItemEnd = .pause
        statusObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async { self?.playing = player.timeControlStatus == .playing }
        }
    }

    func play(_ url: URL, onEnd: @escaping () -> Void) {
        let item = AVPlayerItem(url: url)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item,
                                                             queue: .main) { _ in onEnd() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        player.replaceCurrentItem(with: item)
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        playing = false
    }
}

/// The trailer's video layer
private struct TVPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.playerLayer.player = player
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

    @StateObject private var trailer = TVTrailerPlayer()
    @ObservedObject private var store = SteamStore.shared
    @State private var index = 0
    @State private var elapsed: TimeInterval = 0
    @State private var trailerStarted = false
    @FocusState private var focused: Field?

    private enum Field: Hashable { case play, menu, info, next }

    /// Seconds on the art before the trailer starts, and on a game without one before the next
    private static let artDelay: TimeInterval = 4
    private static let artOnly: TimeInterval = 9
    /// One clock for the carousel. It has to live outside the view: a timer made in the view starts again every
    /// time the view is rebuilt (the library refreshes every 2 seconds), so it never got to the trailer.
    private static let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var game: GameItem { games[min(index, games.count - 1)] }
    private var size: CGSize { TV.screen }

    private var trailerURL: URL? {
        guard let appid = game.steamAppId, let info = store.info[appid],
              let movie = info.featuredMovies.first ?? info.movies.first else { return nil }
        return URL(string: movie.hls)
    }

    /// Settings › Starlight on the Apple TV (an Apple TV is usually on a cable, so only On or Off)
    private var autoplayAllowed: Bool {
        (UserDefaults.standard.string(forKey: "StarlightTrailerAutoplay") ?? "always") != "off"
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background
            // Legibility: dark at the bottom and the left, as on the Apple TV app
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
        .frame(width: size.width, height: size.height)
        .clipped()
        .focusSection()
        .defaultFocus($focused, .play)
        .onChange(of: focused) { _, field in onFocusInside(field != nil) }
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
            TVArtwork(path: game.artPath("hero") ?? game.artPath("grid"))
                .frame(width: size.width, height: size.height)
                .clipped()
                .id(game.id)
                .transition(.opacity)
            TVPlayerLayer(player: trailer.player)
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
                    .frame(maxWidth: 620, maxHeight: 220, alignment: .bottomLeading)
            } else {
                Text(game.name)
                    .font(.system(size: 76, weight: .bold))
                    .lineLimit(2)
                    .frame(maxWidth: 900, alignment: .leading)
            }
            Text(subtitle)
                .font(.callout.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
            if let blurb = blurb {
                Text(blurb)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .frame(maxWidth: 760, alignment: .leading)
            }
            HStack(spacing: 22) {
                Button {
                    model.play(game)
                } label: {
                    Label(game.playTitle, systemImage: "play.fill")
                }
                .buttonStyle(TVGlassButtonStyle())
                .focused($focused, equals: .play)

                Menu {
                    TVGameMenuItems(game: game, model: model, includePlay: false)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(TVGlassButtonStyle(circle: true))
                .focused($focused, equals: .menu)
                .accessibilityLabel("More")

                Button {
                    model.showDetail(game, in: games)
                } label: {
                    Image(systemName: "info")
                }
                .buttonStyle(TVGlassButtonStyle(circle: true))
                .focused($focused, equals: .info)
                .accessibilityLabel("Game Details")

                if games.count > 1 {
                    Button {
                        advance()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(TVGlassButtonStyle(circle: true))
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
                Capsule()
                    .fill(.white.opacity(i == index ? 0.95 : 0.4))
                    .frame(width: i == index ? 34 : 10, height: 10)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.black.opacity(0.25), in: Capsule())
        .animation(.easeInOut(duration: 0.3), value: index)
        .accessibilityHidden(true)
    }

    private var subtitle: String {
        var parts: [String] = []
        if game.running { parts.append(game.runningBadge) }
        if let appid = game.steamAppId, let info = store.info[appid], let genre = info.genres.first { parts.append(genre) }
        parts.append(game.hostName)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var blurb: String? {
        guard let appid = game.steamAppId, let text = store.info[appid]?.shortDescription, !text.isEmpty else { return nil }
        return text
    }

    // MARK: Trailer and auto-advance

    private func step() {
        guard active else { return }
        elapsed += 0.5
        if trailerStarted { return }
        if elapsed >= Self.artDelay, autoplayAllowed, let url = trailerURL {
            trailerStarted = true
            trailer.play(url) { advance() }
        } else if trailerURL == nil || !autoplayAllowed {
            // No trailer (or none yet: the store details may still be on their way)
            let waiting = autoplayAllowed && game.steamAppId != nil && game.steamAppId.flatMap({ store.info[$0] }) == nil
            if elapsed >= Self.artOnly + (waiting ? 4 : 0) { advance() }
        }
    }

    private func advance() {
        guard games.count > 1 else {
            stopTrailer()
            elapsed = 0
            return
        }
        index = (index + 1) % games.count
    }

    private func stopTrailer() {
        trailer.stop()
        trailerStarted = false
    }
}

/// No PC chosen yet
struct TVEmptyState: View {
    @ObservedObject var model: TVModel

    var body: some View {
        VStack(spacing: 28) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 90))
                .foregroundStyle(TV.accent)
            Text(model.library.pairedHosts.isEmpty ? "Pair a PC" : "Choose a PC")
                .font(.title2.weight(.bold))
            Text(model.library.pairedHosts.isEmpty
                 ? "Open the sidebar and pick your PC under PCs. Starlight shows a PIN to type on the PC."
                 : "Open the sidebar and pick a PC under PCs.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
