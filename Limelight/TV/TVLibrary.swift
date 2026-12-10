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
                HStack(spacing: 30) {
                    Picker("Show", selection: $filter) {
                        ForEach(GameCollection.Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 900)
                    Menu {
                        Picker("Sort By", selection: $sort) {
                            ForEach(GameCollection.Sort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                    }
                    Spacer()
                    Text("\(games.count) games")
                        .font(.callout)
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

/// Games in a grid of covers, select opens the game page, press and hold opens the game menu
struct TVGameGrid: View {
    let games: [GameItem]
    @ObservedObject var model: TVModel

    private let columns = Array(repeating: GridItem(.fixed(380), spacing: 48), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 56) {
            ForEach(games) { game in
                VStack(alignment: .leading, spacing: 10) {
                    TVGameCard(game: game, model: model, width: 380, row: games)
                    Text(game.name)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 380, alignment: .leading)
                }
            }
        }
        .focusSection()
    }
}

/// Search the PC's games and your Steam games, with the system's search field (keyboard or dictation)
struct TVSearchView: View {
    @ObservedObject var model: TVModel
    @ObservedObject private var steam = SteamManager.shared
    @State private var query = ""

    private var results: [GameItem] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        return GameCollection.entries(library: model.library, steam: steam)
            .filter { $0.name.localizedCaseInsensitiveContains(text) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
