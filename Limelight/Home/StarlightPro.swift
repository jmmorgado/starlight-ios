//
//  StarlightPro.swift
//  Starlight
//
//  Starlight Pro on iPhone and iPad: the Pro screen (what's in it, the purchase, Restore Purchases), and the
//  rows and cards that open it from a locked feature. The rules and the purchase are in Core/Pro/ProStore.swift.
//

import SwiftUI
import StoreKit

// MARK: - Pro screen

/// Opens from a locked feature (which comes first in the list), from Settings and from About
struct ProView: View {
    let feature: ProFeature?
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.dismiss) private var dismiss

    private var features: [ProFeature] {
        guard let feature else { return ProFeature.allCases }
        return [feature] + ProFeature.allCases.filter { $0 != feature }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image("StarlightLogo")
                            .resizable()
                            .frame(width: 84, height: 84)
                            .accessibilityHidden(true)
                        Text("Starlight Pro")
                            .slFont(30, weight: .bold)
                        Text(pro.isPro ? "Unlocked on this Apple Account. Thank you!" : heading)
                            .slFont(16)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(features) { ProFeatureRow(feature: $0, highlighted: $0 == feature) }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(PanelGlass(corner: 26))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                if !pro.isPro {
                    ProPurchaseButtons()
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task { await pro.loadProduct() }
        .onChange(of: pro.isPro) { _, isPro in
            if isPro { dismiss() }
        }
    }

    private var heading: String {
        let once = "One purchase, for iPhone, iPad and Apple TV. No subscription."
        guard let feature else { return once }
        return "\(feature.title) \(feature == .trailers || feature == .rubylight ? "are" : "is") part of Starlight Pro. " + once
    }
}

struct ProFeatureRow: View {
    let feature: ProFeature
    var highlighted = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: feature.symbol)
                .slFont(17, weight: .semibold)
                .foregroundStyle(SL.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .slFont(16, weight: .semibold)
                    .foregroundStyle(highlighted ? SL.accent : .primary)
                Text(feature.detail)
                    .slFont(13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Unlock (with the App Store's price) and Restore Purchases, with how the last try went
struct ProPurchaseButtons: View {
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.purchase) private var purchase

    var body: some View {
        VStack(spacing: 10) {
            if let message = pro.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Task { await pro.buy { try await purchase($0) } }
            } label: {
                Group {
                    if pro.busy {
                        ProgressView().tint(.black)
                    } else {
                        Text(pro.price.map { "Unlock Pro for \($0)" } ?? "Unlock Pro")
                    }
                }
                .slFont(17, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .primaryGlassButton()
            .tint(.white)
            .foregroundStyle(.black)
            Button("Restore Purchases") { Task { await pro.restore() } }
                .slFont(14, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(minHeight: 32)
        }
        .disabled(pro.busy)
    }
}

// MARK: - Settings

/// At the top of Settings without Pro: what it is, and Restore Purchases
struct ProSettingsSection: View {
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        if !pro.isPro {
            Section {
                Button { pro.ask(nil) } label: {
                    HStack {
                        Label("Unlock Starlight Pro", systemImage: "star.fill")
                        Spacer()
                        if let price = pro.price {
                            Text(price).foregroundStyle(.secondary)
                        }
                    }
                }
                .settingsFocus("set-pro", scope: "settings") { pro.ask(nil) }
                Button { Task { await pro.restore() } } label: {
                    HStack {
                        Label("Restore Purchases", systemImage: "arrow.clockwise")
                        if pro.busy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(pro.busy)
                .settingsFocus("set-prorestore", scope: "settings") { Task { await pro.restore() } }
            } footer: {
                Text(pro.message ?? "Steam, game artwork, trailers, Rubylight features, iCloud Sync and Handoff. One purchase for iPhone, iPad and Apple TV.")
            }
        }
    }
}

/// A Settings row that needs Pro: in its usual place, with a lock, and opens the Pro screen
struct ProLockedRow: View {
    let title: String
    let symbol: String
    let feature: ProFeature

    var body: some View {
        Button { ProStore.shared.ask(feature) } label: {
            HStack {
                Label(title, systemImage: symbol)
                    .foregroundStyle(.primary)
                Spacer()
                Label("Pro", systemImage: "lock.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsFocus("set-locked-\(title)", scope: "settings") { ProStore.shared.ask(feature) }
        .accessibilityHint("Part of Starlight Pro")
    }
}

/// The version in About. For someone who bought Pro, six taps offer the free version to try
struct ProVersionRow: View {
    let version: String
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        HStack {
            Text("Version")
            Spacer()
            Text(version).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { pro.versionTapped() }
        .alert("Starlight Version", isPresented: $pro.choosingVersion) {
            Button("Free") { pro.use(free: true) }
            Button("Pro") { pro.use(free: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Free shows Starlight as it is without Pro. Your purchase stays, and you can come back to Pro here. Now using: \(pro.isPro ? "Pro" : "Free").")
        }
    }
}

// MARK: - Game page

/// On a Steam game's page without Pro, in place of its Steam sections
struct ProGameCard: View {
    var body: some View {
        Button { ProStore.shared.ask(.steam) } label: {
            HStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .slFont(17, weight: .semibold)
                    .foregroundStyle(SL.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("More with Starlight Pro").slFont(16, weight: .semibold)
                    Text("Trailers, screenshots, playtime, achievements, patches and news for this game")
                        .slFont(13)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .slFont(13, weight: .bold)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: 560)
            .contentShape(Rectangle())
            .modifier(PanelGlass(corner: 20))
        }
        .buttonStyle(.plain)
        .gameFocus("detail-pro", scope: "detail", corner: 20) { ProStore.shared.ask(.steam) }
    }
}
