//
//  StarlightGameDetail.swift
//  Starlight
//

import SwiftUI
import AVKit
import UIKit
import Network
import GameController
import Security

// MARK: - Game page (opens with the native zoom transition from its card)

/// iOS 18: the card is the source of the zoom transition
struct ZoomSource: ViewModifier {
    let id: String
    let zoom: Namespace.ID?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let zoom = zoom {
            content.matchedTransitionSource(id: id, in: zoom)
        } else {
            content
        }
    }
}

struct ZoomDestination: ViewModifier {
    let id: String
    let zoom: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.navigationTransition(.zoom(sourceID: id, in: zoom))
        } else {
            content
        }
    }
}

/// Pushes the game page in this tab's navigation stack
/// iPad: switching between the tab bar and the sidebar rebuilds each tab's navigation stack, which reports the
/// open game page as dismissed. Dismissals within a moment of a switch (either order) are undone.
final class SidebarLayoutSwitch {
    static let shared = SidebarLayoutSwitch()
    private static let window: TimeInterval = 0.8
    private var sidebar: Bool?
    private var lastChange = Date.distantPast
    private var dismissed: (route: GameDetailRoute, model: HomeModel, at: Date)?

    /// Called by every view that reads the tab bar placement
    func observe(sidebar new: Bool) {
        guard sidebar != new else { return }
        let first = sidebar == nil
        sidebar = new
        guard !first else { return }
        lastChange = Date()
        // The dismissal came first: put the page back, without the push animation
        if let d = dismissed, Date().timeIntervalSince(d.at) < Self.window, d.model.detail == nil {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { d.model.detail = d.route }
        }
        dismissed = nil
    }

    /// Whether this dismissal is the layout switch's doing (then it's ignored). iPad only: the iPhone has no sidebar.
    func isLayoutDismissal(_ route: GameDetailRoute, model: HomeModel) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
        if Date().timeIntervalSince(lastChange) < Self.window { return true }
        dismissed = (route, model, Date())
        return false
    }
}

struct GameDetailDestination: ViewModifier {
    @ObservedObject var model: HomeModel
    let tab: StarlightTab
    let zoom: Namespace.ID

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: Binding(
            get: { model.detail?.tab == tab },
            set: { presented in
                // The iPad switching between the tab bar and the sidebar rebuilds the stack and reports
                // the page as dismissed: the page stays open then
                if !presented, let route = model.detail, route.tab == tab,
                   !SidebarLayoutSwitch.shared.isLayoutDismissal(route, model: model) {
                    model.detail = nil
                }
            }
        )) {
            if let route = model.detail, let game = model.games.first(where: { $0.id == route.gameId }) ?? Optional(route.game) {
                GameDetailView(model: model, game: game)
                    .modifier(ZoomDestination(id: route.source, zoom: zoom))
            }
        }
    }
}

struct GameDetailView: View {
    @ObservedObject var model: HomeModel
    @ObservedObject private var device = DeviceStatus.shared
    @ObservedObject private var focus = GameFocus.shared
    @ObservedObject private var steamArt = SteamOnlyArtwork.shared
    @ObservedObject private var store = SteamStore.shared
    @ObservedObject private var pro = ProStore.shared
    @ObservedObject private var sidebar = SidebarInset.shared
    /// Connect Early is asked once per page, not again if the page comes back (a pull-to-close let go)
    @State private var connectedEarly = false
    let game: GameItem
    @State private var page: GameDetailPage?
    @State private var media: GameMediaViewer?

    private var subtitle: String {
        var parts: [String] = []
        if !game.hostName.isEmpty { parts.append(game.hostName) }
        if let last = game.lastPlayed {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            parts.append("Played " + formatter.localizedString(for: last, relativeTo: Date()))
        } else {
            parts.append("Not played yet")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        // The page runs edge to edge. iPad with the sidebar, like the Apple TV app: the art starts at the sidebar's edge
        // and shrinks (16:9 of what's left), the text slides over, animated in step with the sidebar (SidebarInset),
        // and a mirrored copy of the art sits under the glass to tint it
        GeometryReader { geo in
            let side = isPhone ? 0 : sidebar.value
            let screenWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
            let screenHeight = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            let heroHeight = isPhone ? max(220, geo.size.height * 0.62)
                : HeroLayout.padHeight(width: screenWidth - side, screenHeight: screenHeight).rounded()
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    hero(height: heroHeight, side: side)
                        .id("detail-top")

                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 10) {
                            if !game.isInstalled {
                                Label("Not on this PC", systemImage: "icloud.and.arrow.down")
                                    .slFont(15, weight: .semibold)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 14)
                                    .frame(height: 40)
                                    .modifier(PanelGlass(corner: 20))
                                    .gameFocus("detail-play", scope: "detail", corner: 20) {}
                                // Only Edit Artwork applies to a game that isn't on the PC
                                optionsMenu
                            } else {
                            Button { model.launch(game) } label: {
                                HStack(spacing: 8) {
                                    Label(game.playTitle, systemImage: game.playAction == "join" ? "person.2.fill" : "play.fill")
                                    if device.controllerConnected {
                                        Image(systemName: PadGlyph.play)
                                            .slFont(16, weight: .regular)
                                            .opacity(0.6)
                                    }
                                }
                                .slFont(17, weight: .bold)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                            }
                            .primaryGlassButton()
                            .tint(.white)
                            .foregroundStyle(.black)
                            .gameFocus("detail-play", scope: "detail", corner: 24) { model.launch(game) }

                            if game.running {
                                Button(role: .destructive) { model.action("quit", game) } label: {
                                    Label("Quit", systemImage: "xmark")
                                        .slFont(17, weight: .semibold)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                }
                                .secondaryGlassButton()
                                .tint(.red)
                                .gameFocus("detail-quit", scope: "detail", corner: 24) { model.action("quit", game) }
                            }

                            // Same native menu as on Home; with a controller, Options opens the navigable version
                            optionsMenu
                            }
                        }
                        // iPhone: centred under the art, like the Home carousel
                        .frame(maxWidth: .infinity, alignment: isPhone ? .center : .leading)

                        if game.steamAppId != nil, !pro.isPro {
                            ProGameCard()
                                .padding(.top, 10)
                                .frame(maxWidth: .infinity, alignment: isPhone ? .center : .leading)
                        } else if let appid = game.steamAppId {
                            SteamPlaytimeRow(appid: appid)
                                .padding(.top, 4)
                                .frame(maxWidth: .infinity, alignment: isPhone ? .center : .leading)
                            steamSections(appid: appid, mediaHeight: min(170, max(110, geo.size.height * 0.26)))
                        }
                    }
                    .padding(.leading, (isPhone ? geo.safeAreaInsets.leading : side) + 24)
                    .padding(.trailing, geo.safeAreaInsets.trailing + 24)
                    .padding(.bottom, 40)
                }
            }
            .ignoresSafeArea(.container, edges: [.top, .horizontal])
            .modifier(FollowSidebarInset(leading: geo.safeAreaInsets.leading))
            .onChange(of: focus.focusedID) { _, focused in
                guard let focused = focused else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    if focused == "detail-play" || focused == "detail-quit" {
                        proxy.scrollTo("detail-top", anchor: .top)
                    } else if focused != "media-viewer" {
                        proxy.scrollTo(focused, anchor: .center)
                    }
                }
            }
            }
        }
        .overlay {
            if let media = media {
                GameMediaOverlay(viewer: media, gameName: game.name) { withAnimation { self.media = nil } }
            }
        }
        .toolbar(media == nil ? .automatic : .hidden, for: .navigationBar)
        // The tab bar as on the page underneath (the same request), so closing the page doesn't change it mid-gesture
        .modifier(DetailTabBarVisibility(mediaOpen: media != nil))
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } })) {
            pageView
        }
        .onAppear {
            GameFocus.shared.push("detail")
            // Connect Early: make sure the PC is awake before Play (once: a pull-to-close that's let go
            // brings the page back, and asking again would change the PC's state mid-gesture)
            if game.isInstalled, !connectedEarly {
                connectedEarly = true
                model.onHostAction?("connectEarly", game.host)
            }
        }
        .onDisappear { GameFocus.shared.pop("detail") }
        .task(id: game.steamAppId) {
            if let appid = game.steamAppId { await store.load(appid) }
        }
    }

    /// Steam store order: description, trailers & screenshots, patches, news, then achievements
    @ViewBuilder
    private func steamSections(appid: Int, mediaHeight: CGFloat) -> some View {
        if let info = store.info[appid] {
            GameAboutSection(info: info) { page = .about }
                .padding(.top, 10)
            if !info.featuredMovies.isEmpty || !info.screenshots.isEmpty {
                GameMediaRow(info: info, height: mediaHeight) { viewer in withAnimation { media = viewer } }
                    .padding(.top, 6)
            }
        }
        if let news = store.news[appid] {
            if !news.patches.isEmpty {
                GameNewsSection(title: "Patches", idPrefix: "patch", items: news.patches,
                                openItem: { page = .article($0.id) }, openAll: { page = .patches })
                    .padding(.top, 6)
            }
            if !news.news.isEmpty {
                GameNewsSection(title: "News", idPrefix: "news", items: news.news,
                                openItem: { page = .article($0.id) }, openAll: { page = .news })
                    .padding(.top, 6)
            }
        }
        GameAchievementsSummary(appid: appid) { page = .achievements }
            .padding(.top, 6)
    }

    @ViewBuilder
    private var pageView: some View {
        if let appid = game.steamAppId, let page = page {
            switch page {
            case .about:
                if let info = store.info[appid] { GameAboutPage(gameName: game.name, info: info) }
            case .patches:
                GameNewsListPage(title: "Patches", items: store.news[appid]?.patches ?? [])
            case .news:
                GameNewsListPage(title: "News", items: store.news[appid]?.news ?? [])
            case .article(let id):
                if let item = store.news[appid]?.items.first(where: { $0.id == id }) { NewsArticlePage(item: item) }
            case .achievements:
                GameAchievementsPage(appid: appid)
            }
        }
    }

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// Round glass ••• like the carousel's
    private var optionsMenu: some View {
        Menu {
            GameMenuItems(game: game, model: model)
        } label: {
            OptionsGlyph(size: 18)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .modifier(RoundGlass())
        .accessibilityLabel("Game options")
    }

    private func hero(height: CGFloat, side: CGFloat) -> some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - side)
            ZStack(alignment: .topLeading) {
                // Under the iPad sidebar: the art mirrored at the edge and blurred
                if side > 0.5 {
                    heroArt
                        .frame(width: width, height: height)
                        .scaleEffect(x: -1, y: 1)
                        .frame(width: side, height: height, alignment: .trailing)
                        .clipped()
                        .blur(radius: 20, opaque: true)
                        .clipped()
                        .modifier(HeroStretch(height: height))
                        .accessibilityHidden(true)
                }
                // iPhone: centred, in line with the Home carousel and the buttons below
                ZStack(alignment: isPhone ? .bottom : .bottomLeading) {
                    // Pulled down past the top: the art grows upwards from its bottom edge, so no black shows above
                    heroArt
                        .frame(width: width, height: height)
                        .clipped()
                        .modifier(HeroStretch(height: height))
                    heroText
                }
                .frame(width: width, height: height)
                .offset(x: side)
            }
        }
        .frame(height: height)
    }

    /// The game's art and its fade into the page
    private var heroArt: some View {
        ZStack {
            Color.clear
                .overlay(
                    ArtworkImage(path: game.artPath("hero") ?? game.artPath("grid"), fallbackText: "",
                                 remoteURL: game.isInstalled ? nil : game.steamAppId.flatMap { SteamManager.heroURL($0) })
                )
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.35), .black], startPoint: .center, endPoint: .bottom)
        }
    }

    private var heroText: some View {
            VStack(alignment: isPhone ? .center : .leading, spacing: 8) {
                if let logo = ArtworkCache.shared.image(game.artPath("logo")) {
                    Image(uiImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 380, maxHeight: 110, alignment: isPhone ? .center : .leading)
                        .shadow(color: .black.opacity(0.5), radius: 8)
                        .accessibilityLabel(game.name)
                } else if !game.isInstalled, let appid = game.steamAppId, let url = SteamManager.logoURL(appid) {
                    // While the Steam-only game's artwork downloads
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().aspectRatio(contentMode: .fit)
                        } else {
                            Text(game.name).slFont(36, weight: .heavy).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: 380, maxHeight: 110, alignment: isPhone ? .center : .leading)
                    .shadow(color: .black.opacity(0.5), radius: 8)
                } else {
                    Text(game.name)
                        .slFont(36, weight: .heavy)
                        .lineLimit(2)
                        .multilineTextAlignment(isPhone ? .center : .leading)
                }
                HStack(spacing: 8) {
                    if game.running {
                        HStack(spacing: 6) {
                            Circle().fill(SL.statusOnline).frame(width: 8, height: 8)
                            Text(game.runningBadge).slFont(12, weight: .semibold)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassCapsule()
                    }
                    // Same as the carousel's stats line
                    Text(subtitle)
                        .slFont(isPhone ? 14 : 15, weight: .semibold)
                        .foregroundStyle(SL.onArt)
                }
                if let controller = game.steamAppId.flatMap({ store.info[$0]?.controller }) {
                    ControllerSupportBadge(support: controller)
                }
            }
            .padding(.horizontal, isPhone ? 24 : 48)
            .padding(.bottom, 16)
    }
}

/// The game page asks for the tab bar what the tab's first page asks for (TabBarAutoHideVisibility), so closing
/// the page doesn't change it mid-gesture; hidden while a trailer or screenshot is open. One request, never a
/// branch, so opening a trailer doesn't rebuild the page.
struct DetailTabBarVisibility: ViewModifier {
    let mediaOpen: Bool
    @ObservedObject private var autoHide = TabBarAutoHide.shared
    @ObservedObject private var sidebar = SidebarInset.shared

    private var visibility: Visibility {
        if mediaOpen { return .hidden }
        // iPad with the sidebar: the first page leaves the tab bar alone
        if UIDevice.current.userInterfaceIdiom == .pad, sidebar.value > 0.5 { return .automatic }
        return autoHide.hidden ? .hidden : .visible
    }

    func body(content: Content) -> some View {
        content.toolbar(visibility, for: .tabBar)
    }
}

/// Stretchy header: pulled down past the top, the art grows upwards from its bottom edge so no black shows above.
/// Done as a visual effect from the scroll position, without updating the page's state on every frame
/// (that kept cancelling the pull-down that closes the page).
struct HeroStretch: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content.visualEffect { effect, proxy in
            let pull = max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY)
            return effect.scaleEffect(height > 0 ? 1 + pull / height : 1, anchor: .bottom)
        }
    }
}

/// Rows settle on a card edge, like the App Store
struct RowScrollTargetLayout: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollTargetLayout()
    }
}

/// Reports the card at the leading edge once a swipe settles
struct LeadingCardTracker: ViewModifier {
    let enabled: Bool
    @Binding var position: String?

    func body(content: Content) -> some View {
        if enabled {
            content.scrollPosition(id: $position, anchor: .leading)
        } else {
            content
        }
    }
}

struct RowSnapping: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollTargetBehavior(.viewAligned)
    }
}

// MARK: - Game page: Steam store sections (description, media, patches, news, achievements)

/// Pages pushed from the game page
enum GameDetailPage: Hashable {
    case about
    case patches
    case news
    case article(String)
    case achievements
}

/// Full-screen trailer or screenshots, drawn over the game page
enum GameMediaViewer: Equatable {
    case movie(SteamMovie)
    case screenshots([SteamScreenshot], Int)
}

private func sectionHeader(_ title: String, count: Int? = nil) -> some View {
    HStack(alignment: .firstTextBaseline) {
        Text(title).slFont(20, weight: .bold)
        if let count = count, count > 0 {
            Text("\(count)").slFont(14, weight: .semibold).foregroundStyle(.secondary)
        }
        Spacer()
    }
}

/// Playtime from Steam (kept near the top of the page)
struct SteamPlaytimeRow: View {
    let appid: Int
    @ObservedObject private var steam = SteamManager.shared

    var body: some View {
        if let owned = steam.owned(appid) {
            HStack(spacing: 22) {
                stat(SteamManager.formatPlaytime(owned.playtimeForever), "Played")
                if let recent = steam.recent(appid), recent.playtimeTwoWeeks > 0 {
                    stat(SteamManager.formatPlaytime(recent.playtimeTwoWeeks), "Last 2 weeks")
                }
                if let last = owned.lastPlayed {
                    stat(last.formatted(date: .abbreviated, time: .omitted), "Last played")
                }
                if let stats = steam.achievements[appid], !stats.achievements.isEmpty {
                    stat("\(stats.unlockedCount)/\(stats.achievements.count)", "Achievements")
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).slFont(18, weight: .bold)
            Text(label).slFont(12).foregroundStyle(.secondary)
        }
    }
}

/// Short description, with More for the full store text
struct GameAboutSection: View {
    let info: SteamStoreInfo
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("About")
            if !info.shortDescription.isEmpty {
                Text(info.shortDescription)
                    .slFont(15)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: 720, alignment: .leading)
            }
            HStack(spacing: 14) {
                if !info.genres.isEmpty {
                    Text(info.genres.prefix(3).joined(separator: " · "))
                        .slFont(13, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                Button(action: open) {
                    Text("More").slFont(14, weight: .semibold)
                }
                .buttonStyle(.plain)
                .foregroundStyle(SL.accent)
                .gameFocus("detail-about", scope: "detail", corner: 8, action: open)
            }
        }
    }
}

/// Trailers first, then screenshots, in one row (like the Steam store)
struct GameMediaRow: View {
    let info: SteamStoreInfo
    let height: CGFloat
    let show: (GameMediaViewer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Trailers & Screenshots")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(info.featuredMovies) { movie in
                        tile(url: movie.thumb, isMovie: true, id: "media-movie-\(movie.id)") { show(.movie(movie)) }
                    }
                    ForEach(Array(info.screenshots.enumerated()), id: \.offset) { index, shot in
                        tile(url: shot.thumb, isMovie: false, id: "media-shot-\(index)") {
                            show(.screenshots(info.screenshots, index))
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
            }
        }
    }

    private func tile(url: String, isMovie: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                CachedAsyncImage(url: URL(string: url)) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                if isMovie {
                    Image(systemName: "play.fill")
                        .slFont(22, weight: .bold)
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .glassCapsule()
                }
            }
            .frame(width: height * 16 / 9, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isMovie ? "Play trailer" : "Screenshot")
        .gameFocus(id, scope: "detail", corner: 12, action: action)
    }
}

/// Patches or News: the latest few, with See All
struct GameNewsSection: View {
    let title: String
    let idPrefix: String
    let items: [SteamNewsItem]
    let openItem: (SteamNewsItem) -> Void
    let openAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title, count: items.count)
            ForEach(items.prefix(3)) { item in
                NewsRow(item: item)
                    .onTapGesture { openItem(item) }
                    .gameFocus("\(idPrefix)-\(item.id)", scope: "detail", corner: 14) { openItem(item) }
            }
            if items.count > 3 {
                Button(action: openAll) {
                    Text("See All \(title)").slFont(14, weight: .semibold)
                }
                .buttonStyle(.plain)
                .foregroundStyle(SL.accent)
                .padding(.top, 2)
                .gameFocus("\(idPrefix)-all", scope: "detail", corner: 8, action: openAll)
            }
        }
    }
}

struct NewsRow: View {
    let item: SteamNewsItem

    var body: some View {
        HStack(spacing: 12) {
            if let url = SteamText.imageURLs(inBBCode: item.contents).first {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .slFont(15, weight: .semibold)
                    .lineLimit(2)
                Text(item.date.formatted(date: .abbreviated, time: .omitted))
                    .slFont(12)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .slFont(13, weight: .semibold)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: 720)
        .contentShape(Rectangle())
        .modifier(PanelGlass(corner: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Achievements, summarised: progress and the three most relevant, with See All
struct GameAchievementsSummary: View {
    let appid: Int
    let openAll: () -> Void
    @ObservedObject private var steam = SteamManager.shared

    var body: some View {
        Group {
            if let stats = steam.achievements[appid], !stats.achievements.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Achievements").slFont(20, weight: .bold)
                        Spacer()
                        Text("\(stats.unlockedCount) of \(stats.achievements.count)")
                            .slFont(14, weight: .semibold)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 560)
                    ProgressView(value: Double(stats.unlockedCount), total: Double(max(stats.achievements.count, 1)))
                        .tint(SL.accent)
                        .frame(maxWidth: 560)
                    ForEach(GameAchievementsSummary.sorted(stats.achievements).prefix(3)) { achievement in
                        AchievementRow(achievement: achievement)
                    }
                    Button(action: openAll) {
                        Text("See All Achievements").slFont(14, weight: .semibold)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(SL.accent)
                    .gameFocus("ach-all", scope: "detail", corner: 8, action: openAll)
                }
            } else if steam.achievements[appid] == nil && steam.isConfigured {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading achievements…").foregroundStyle(.secondary)
                }
            }
        }
        .task(id: appid) { await steam.loadAchievements(appid) }
    }

    /// Unlocked first (most recent first), then locked from most to least common
    static func sorted(_ list: [SteamAchievement]) -> [SteamAchievement] { list.inDisplayOrder }
}

// MARK: Pushed pages

/// Shared look for the pages pushed from the game page (○ goes back)
private struct DetailSubpage<Content: View>: View {
    let title: String
    let scope: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .modifier(FocusScrollFollower(proxy: proxy))
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .settingsScreen(scope, dismiss: dismiss)
    }
}

struct GameAboutPage: View {
    let gameName: String
    let info: SteamStoreInfo

    var body: some View {
        DetailSubpage(title: gameName, scope: "detail-about") {
            Text(SteamText.attributed(fromHTML: info.aboutHTML.isEmpty ? info.shortDescription : info.aboutHTML))
                .slFont(15)
                .tint(SL.accent)
                .frame(maxWidth: 760, alignment: .leading)
                // An invisible stop so ○ and the D-pad scroll work on this page
                .gameFocus("about-text", scope: "detail-about", corner: 4) {}
            VStack(alignment: .leading, spacing: 6) {
                fact("Developer", info.developers.joined(separator: ", "))
                fact("Publisher", info.publishers.joined(separator: ", "))
                fact("Genre", info.genres.joined(separator: ", "))
                fact("Released", info.releaseDate)
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).slFont(13, weight: .semibold).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
                Text(value).slFont(14)
            }
        }
    }
}

struct GameNewsListPage: View {
    let title: String
    let items: [SteamNewsItem]
    @State private var article: SteamNewsItem?

    var body: some View {
        DetailSubpage(title: title, scope: "detail-list") {
            ForEach(items) { item in
                NewsRow(item: item)
                    .onTapGesture { article = item }
                    .gameFocus("list-\(item.id)", scope: "detail-list", corner: 14) { article = item }
            }
        }
        .navigationDestination(isPresented: Binding(get: { article != nil }, set: { if !$0 { article = nil } })) {
            if let item = article { NewsArticlePage(item: item) }
        }
    }
}

struct NewsArticlePage: View {
    let item: SteamNewsItem

    var body: some View {
        DetailSubpage(title: item.isPatch ? "Patch Notes" : "News", scope: "detail-article") {
            if let url = SteamText.imageURLs(inBBCode: item.contents).first {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Color.white.opacity(0.06).frame(height: 180)
                    }
                }
                .frame(maxWidth: 760)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Text(item.title)
                .slFont(24, weight: .bold)
                .frame(maxWidth: 760, alignment: .leading)
            Text(item.date.formatted(date: .long, time: .omitted) + (item.author.isEmpty ? "" : " · \(item.author)"))
                .slFont(13)
                .foregroundStyle(.secondary)
            Text(SteamText.attributed(fromBBCode: item.contents))
                .slFont(15)
                .tint(SL.accent)
                .frame(maxWidth: 760, alignment: .leading)
                .gameFocus("article-text", scope: "detail-article", corner: 4) {}
            if let url = URL(string: item.url), !item.url.isEmpty {
                Link("Open on Steam", destination: url)
                    .slFont(14, weight: .semibold)
                    .foregroundStyle(SL.accent)
                    .padding(.top, 8)
                    .gameFocus("article-open", scope: "detail-article", corner: 8) { UIApplication.shared.open(url) }
            }
        }
    }
}

struct GameAchievementsPage: View {
    let appid: Int
    @ObservedObject private var steam = SteamManager.shared

    var body: some View {
        DetailSubpage(title: "Achievements", scope: "detail-achievements") {
            if let stats = steam.achievements[appid] {
                Text("\(stats.unlockedCount) of \(stats.achievements.count) unlocked")
                    .slFont(14, weight: .semibold)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(stats.unlockedCount), total: Double(max(stats.achievements.count, 1)))
                    .tint(SL.accent)
                    .frame(maxWidth: 560)
                ForEach(GameAchievementsSummary.sorted(stats.achievements)) { achievement in
                    AchievementRow(achievement: achievement)
                        .gameFocus("ach-\(achievement.id)", scope: "detail-achievements", corner: 14) {}
                }
            }
        }
    }
}

// MARK: Full-screen media

/// Trailer (the system's full-screen player, starts when opened) or screenshots (swipe, ← / → on the controller)
struct GameMediaOverlay: View {
    let viewer: GameMediaViewer
    var gameName: String = ""
    let close: () -> Void
    @State private var index = 0
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            switch viewer {
            case .movie:
                // Presented full screen over everything, like the Apple TV app: native close button, no tab bar
                if let player = player {
                    TrailerPlayerPresenter(player: player, onClose: close)
                        .ignoresSafeArea()
                }
            case .screenshots(let shots, _):
                TabView(selection: $index) {
                    ForEach(Array(shots.enumerated()), id: \.offset) { i, shot in
                        CachedAsyncImage(url: URL(string: shot.full)) { phase in
                            if let image = phase.image {
                                image.resizable().aspectRatio(contentMode: .fit)
                            } else {
                                ProgressView()
                            }
                        }
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .ignoresSafeArea()
            }
            if case .screenshots = viewer {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .slFont(17, weight: .bold)
                        .frame(width: 26, height: 26)
                }
                .secondaryGlassButton()
                .padding(20)
                .accessibilityLabel("Close")
            }
        }
        // One invisible controller stop for the whole viewer: ✕ play/pause, ← / → previous/next
        // screenshot (or ∓10 s on a trailer), ○ close
        .background(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .modifier(GameFocusModifier(id: "media-viewer", scope: "media", corner: 0, action: toggle, scales: false, adjust: step))
                .opacity(0)
        }
        .onAppear {
            if case .screenshots(_, let start) = viewer { index = start }
            if case .movie(let movie) = viewer, let url = URL(string: movie.hls) {
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                let item = AVPlayerItem(url: url)
                item.externalMetadata = TrailerPlayerPresenter.metadata(title: gameName, subtitle: movie.name)
                let player = AVPlayer(playerItem: item)
                self.player = player
            }
            GameFocus.shared.push("media")
            GameFocus.shared.focus("media-viewer")
            GameFocus.shared.setBack("media") { close() }
        }
        .onDisappear {
            player?.pause()
            player = nil
            GameFocus.shared.setBack("media", nil)
            GameFocus.shared.pop("media")
        }
        .transition(.opacity)
    }

    private func toggle() {
        guard let player = player else { return }
        if player.timeControlStatus == .playing { player.pause() } else { player.play() }
    }

    private func step(_ delta: Int) {
        if case .screenshots(let shots, _) = viewer {
            withAnimation { index = min(max(index + delta, 0), shots.count - 1) }
        } else if let player = player {
            // ← / → on a trailer: back / forward 10 s
            let target = player.currentTime().seconds + Double(delta * 10)
            player.seek(to: CMTime(seconds: max(0, target), preferredTimescale: 600))
        }
    }
}

// MARK: Trailer player (system, full screen)

/// Presents the system player full screen, as the Apple TV app does, kept simple: close, sound,
/// −10 s / play-pause / +10 s, the title and the time bar, plus AirPlay to send it to a TV.
/// No Picture in Picture and no playback-speed (•••) menu. Closing it (its own ✕ or ○ on the controller)
/// calls `onClose`.
struct TrailerPlayerPresenter: UIViewControllerRepresentable {
    let player: AVPlayer
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> TrailerHostController {
        let host = TrailerHostController()
        host.player = player
        host.onClose = onClose
        return host
    }

    func updateUIViewController(_ host: TrailerHostController, context: Context) {
        host.onClose = onClose
    }

    /// Title (the game) and subtitle (the trailer's name) for the player's info line
    static func metadata(title: String, subtitle: String) -> [AVMetadataItem] {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item.copy() as! AVMetadataItem
        }
        var items: [AVMetadataItem] = []
        if !title.isEmpty { items.append(item(.commonIdentifierTitle, title)) }
        if !subtitle.isEmpty { items.append(item(.iTunesMetadataTrackSubTitle, subtitle)) }
        return items
    }
}

/// Invisible host that presents the player once it's on screen, and takes it down if the overlay goes first
final class TrailerHostController: UIViewController {
    var player: AVPlayer?
    var onClose: () -> Void = {}
    private var didPresent = false
    private weak var playerController: TrailerPlayerController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent, let player = player else { return }
        didPresent = true
        let controller = TrailerPlayerController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = false
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.speeds = []
        // Over full screen, not .fullScreen: the page underneath stays alive, so neither it nor this host
        // gets a "disappear" (which would stop the trailer and take the player down as it opens)
        controller.modalPresentationStyle = .overFullScreen
        controller.onDismiss = { [weak self] in self?.onClose() }
        playerController = controller
        present(controller, animated: true) { player.play() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Only when this host is really going away (closed with ○ on the controller): take the player down too
        guard isMovingFromParent || isBeingDismissed || parent == nil else { return }
        if let controller = playerController, controller.presentingViewController != nil, !controller.isBeingDismissed {
            controller.onDismiss = nil
            controller.dismiss(animated: true)
        }
    }
}

/// The system player, reporting when it's dismissed (its ✕ or a swipe down)
final class TrailerPlayerController: AVPlayerViewController {
    var onDismiss: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            onDismiss?()
            onDismiss = nil
        }
    }
}
