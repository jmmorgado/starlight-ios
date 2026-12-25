//
//  Trailers.swift
//  Starlight (Core)
//
//  The rules for trailers that every platform follows: the Autoplay Trailers setting, when the network
//  allows it, which trailer a game shows, and the carousel's clock (how long on the art, when the trailer
//  starts, when to move on). The screens only draw and play.
//

import Foundation
import Network
import Combine

/// Settings › Autoplay Trailers (the same key on every platform; each device keeps its own value)
enum TrailerAutoplay: String, CaseIterable, Identifiable {
    case always, wifi, off

    static let key = "StarlightTrailerAutoplay"

    /// iPhone and iPad: Wi-Fi only (cellular data costs). Apple TV: on (it's always on a home network).
    #if os(tvOS)
    static let platformDefault: TrailerAutoplay = .always
    #else
    static let platformDefault: TrailerAutoplay = .wifi
    #endif

    static var current: TrailerAutoplay {
        UserDefaults.standard.string(forKey: key).flatMap(TrailerAutoplay.init(rawValue:)) ?? platformDefault
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .always: return "Always"
        case .wifi: return "Wi-Fi Only"
        case .off: return "Off"
        }
    }

    /// Whether a trailer may start by itself now (trailers are a Pro feature)
    static var allowed: Bool {
        guard ProStore.isPro else { return false }
        switch current {
        case .always: return true
        case .off: return false
        case .wifi: return !TrailerNetwork.shared.expensive
        }
    }
}

/// Watches the network for "Wi-Fi Only"
final class TrailerNetwork: ObservableObject {
    static let shared = TrailerNetwork()

    /// On cellular data only (no Wi-Fi or wired network), or in Low Data Mode
    @Published private(set) var expensive = false
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            // Not path.isExpensive: it can be on while the iPhone is on Wi-Fi (Wi-Fi Assist, a hotspot or the
            // cellular interface kept alongside), which stopped every trailer on Wi-Fi
            let onLocalNetwork = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            let cellularOnly = path.usesInterfaceType(.cellular) && !onLocalNetwork
            let expensive = cellularOnly || path.isConstrained
            DispatchQueue.main.async { self?.expensive = expensive }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
    }
}

extension SteamStoreInfo {
    /// The trailer a game plays in the carousel and from its page's trailer button
    var mainTrailer: SteamMovie? { featuredMovies.first ?? movies.first }
    var mainTrailerURL: URL? { mainTrailer.flatMap { URL(string: $0.hls) } }
}

extension GameItem {
    /// The line under a game's name: running · genre (· release date) · PC (or "Not on your PC")
    func infoLine(_ info: SteamStoreInfo?, withDate: Bool = false) -> String {
        var parts: [String] = []
        if running { parts.append(runningBadge) }
        if let info {
            if let genre = info.genres.first { parts.append(genre) }
            if withDate, !info.releaseDate.isEmpty { parts.append(info.releaseDate) }
        }
        parts.append(isInstalled ? hostName : "Not on your PC")
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The carousel's clock: art first, then the trailer, then the next game
struct CarouselClock {
    /// Seconds on the art before the trailer starts
    var artDelay: Double = 5
    /// Seconds on a game without a trailer before the next one comes in
    var artOnly: Double = 8
    /// Extra seconds to wait for the store details before moving on without them (offline)
    var infoTimeout: Double = 6

    static let standard = CarouselClock()

    enum Step: Equatable {
        case wait
        case startTrailer(URL)
        case advance
    }

    /// Will this game get a trailer? (true while its details are still on their way; false with autoplay off)
    func expectsTrailer(_ game: GameItem, store: SteamStore) -> Bool {
        guard TrailerAutoplay.allowed, let appid = game.steamAppId else { return false }
        if let info = store.info[appid] { return !info.movies.isEmpty }
        return true
    }

    /// How far the current game's dot has filled (0…1): the art, then the trailer as it plays, so the dot
    /// reaches its end when the trailer does. Without a trailer coming, the art alone fills it.
    func progress(elapsed: Double, trailerTime: Double?, trailerDuration: Double?, expectsTrailer: Bool) -> Double {
        if let time = trailerTime {
            guard let duration = trailerDuration, duration.isFinite, duration > 0 else {
                return artDelay / (artDelay + 60)
            }
            return min(1, (artDelay + max(0, time)) / (artDelay + duration))
        }
        if expectsTrailer { return min(1, elapsed / (artDelay + 60)) }
        return min(1, elapsed / artOnly)
    }

    /// What to do after `elapsed` seconds on `game` (call while no trailer is playing)
    func step(elapsed: Double, game: GameItem, store: SteamStore) -> Step {
        let allowed = TrailerAutoplay.allowed
        let info = game.steamAppId.flatMap { store.info[$0] }
        if elapsed >= artDelay, allowed, let url = info?.mainTrailerURL {
            return .startTrailer(url)
        }
        if !expectsTrailer(game, store: store), elapsed >= artOnly { return .advance }
        if elapsed >= artDelay + infoTimeout { return .advance }
        return .wait
    }
}
