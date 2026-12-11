//
//  TVLibrary.swift
//  Starlight (Apple TV)
//
//  Library and Search. Both use the same collection as on iPhone and iPad
//  (GameCollection: the games on the PC and the Steam games that aren't on it).
//

import SwiftUI

struct TVLibraryView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @State private var filter: GameCollection.Filter = .all
    @State private var sort: GameCollection.Sort = .name

    private var games: [GameItem] {
        let entries = GameCollection.entries(library: model.library, steam: steam)
        return GameCollection.apply(entries, filter: filter, sort: sort, steam: steam, library: model.library)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 40) {
                // Native menu buttons, as the system's filters (no gold here)
                HStack(spacing: 24) {
                    Menu {
                        Picker("Show", selection: $filter) {
                            ForEach(GameCollection.Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label("Show: \(filter.rawValue)", systemImage: "line.3.horizontal.decrease")
                    }
                    .menuStyle(.button)
                    .tvButton()
                    Menu {
                        Picker("Sort By", selection: $sort) {
                            ForEach(GameCollection.Sort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label("Sort: \(sort.rawValue)", systemImage: "arrow.up.arrow.down")
                    }
                    .menuStyle(.button)
                    .tvButton()
                    Spacer()
                    Text("\(games.count) games")
                        .font(TV.metaFont)
                        .foregroundStyle(.secondary)
                }
                .focusSection()
                TVGameGrid(games: games, model: model)
            }
            .padding(.horizontal, TV.margin)
            .padding(.top, 60)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }
}

/// Games in a grid of portrait covers, as the Apple TV app's library: select opens the full game page, press and
/// hold opens the game menu
struct TVGameGrid: View {
    let games: [GameItem]
    @ObservedObject var model: TVModel

    private static let width: CGFloat = 248
    private let columns = Array(repeating: GridItem(.fixed(TVGameGrid.width), spacing: 44), count: 6)

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 50) {
            ForEach(games) { game in
                VStack(alignment: .leading, spacing: 12) {
                    TVPosterCard(game: game, model: model, width: Self.width)
                    Text(game.name)
                        .font(TV.cardTitleFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: Self.width, alignment: .leading)
                }
            }
        }
        .focusSection()
    }
}

/// A portrait cover with the system's focus lift and parallax; opens the full game page on its own
struct TVPosterCard: View {
    let game: GameItem
    @ObservedObject var model: TVModel
    var width: CGFloat = 248

    var body: some View {
        Button {
            model.showDetail(game, in: [game], paged: false)
        } label: {
            TVArtwork(path: game.artPath("grid") ?? game.artPath("hero"), fallback: game.name,
                      remoteURL: game.isInstalled ? nil : game.steamAppId.flatMap { SteamManager.coverURL($0) })
                .frame(width: width, height: width * 3 / 2)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if game.running {
                        Text(game.playTitle == "Join" ? "Playing" : "Running")
                            .font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .foregroundStyle(.white)
                            // A native grey glass, not a colour (as the Apple TV app's badges)
                            .background(.thinMaterial, in: Capsule())
                            .environment(\.colorScheme, .dark)
                            .padding(12)
                    }
                }
        }
        .buttonStyle(.card)
        .contextMenu { TVGameMenuItems(game: game, model: model) }
        .accessibilityLabel(game.name)
    }
}

/// Search the PC's games and your Steam games, with the system's search field (keyboard or dictation)
struct TVSearchView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @State private var query = ""

    private var results: [GameItem] {
        // Nothing until something is typed
        query.trimmingCharacters(in: .whitespaces).isEmpty
            ? [] : GameCollection.search(query, library: model.library, steam: steam)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                if results.isEmpty {
                    Text(query.isEmpty ? "Find a game on your PC or in your Steam library." : "No games match “\(query)”.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 120)
                } else {
                    TVGameGrid(games: results, model: model)
                        .padding(.horizontal, TV.margin)
                        .padding(.vertical, 40)
                }
            }
            .searchable(text: $query, prompt: "Games")
        }
    }
}
