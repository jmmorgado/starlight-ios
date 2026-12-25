//
//  TVPro.swift
//  Starlight (Apple TV)
//
//  Starlight Pro on Apple TV: the Pro screen, and the rows and card that open it from a locked feature. The
//  rules and the purchase (the same one as on iPhone and iPad) are in Core/Pro/ProStore.swift.
//

import SwiftUI
import StoreKit

/// What Pro adds on the right, the purchase on the left
struct TVProView: View {
    let feature: ProFeature?
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(alignment: .center, spacing: 90) {
            VStack(alignment: .leading, spacing: 26) {
                Image(systemName: "star.fill")
                    .font(.system(size: 80, weight: .semibold))
                    .foregroundStyle(TV.accent)
                Text("Starlight Pro")
                    .font(.system(size: 60, weight: .bold))
                Text(pro.isPro ? "Unlocked on this Apple Account. Thank you!"
                               : "One purchase, for Apple TV, iPhone and iPad. No subscription.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if pro.isPro {
                    Button("Done") { dismiss() }.tvButton()
                } else {
                    TVProPurchaseButtons()
                }
            }
            .frame(width: 620, alignment: .leading)
            .focusSection()
            TVProFeatureList(highlighted: feature)
                .padding(44)
                .frame(width: 900, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 40, style: .continuous).fill(Color.white.opacity(0.08)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await pro.loadProduct() }
        .onChange(of: pro.isPro) { _, isPro in
            if isPro { dismiss() }
        }
    }
}

struct TVProFeatureList: View {
    var highlighted: ProFeature?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(ProFeature.allCases) { feature in
                HStack(alignment: .top, spacing: 18) {
                    Image(systemName: feature.symbol)
                        .font(.title3)
                        .foregroundStyle(TV.accent)
                        .frame(width: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(feature.title)
                            .font(.headline)
                            .foregroundStyle(feature == highlighted ? TV.accent : .primary)
                        Text(feature.detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Unlock (with the App Store's price) and Restore Purchases, with how the last try went
struct TVProPurchaseButtons: View {
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.purchase) private var purchase

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Not disabled while busy: the focus would jump away (a second press does nothing)
            Button {
                Task { await pro.buy { try await purchase($0) } }
            } label: {
                Text(pro.busy ? "Please Wait…" : pro.price.map { "Unlock Pro for \($0)" } ?? "Unlock Pro")
            }
            .tvButton()
            Button("Restore Purchases") { Task { await pro.restore() } }
                .tvButton()
            if let message = pro.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Shows the Pro screen when something locked asks for it. On the root and on the full-screen game page,
/// `active` on the one that's in front
struct TVProOffer: ViewModifier {
    let active: Bool
    @ObservedObject private var pro = ProStore.shared

    func body(content: Content) -> some View {
        content.fullScreenCover(item: Binding(get: { active ? pro.offer : nil }, set: { pro.offer = $0 })) { offer in
            TVProView(feature: offer.feature)
                .background(.regularMaterial)
        }
    }
}

// MARK: - Settings

/// At the top of Settings without Pro: what it is, and Restore Purchases
struct TVProSettingsSection: View {
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        if !pro.isPro {
            Section {
                Button { pro.ask(nil) } label: {
                    TVValueRow(title: "Unlock Starlight Pro", symbol: "star.fill", value: pro.price ?? "")
                }
                Button { Task { await pro.restore() } } label: {
                    TVValueRow(title: "Restore Purchases", symbol: "arrow.clockwise", value: pro.busy ? "Please Wait…" : "")
                }
            } footer: {
                Text(pro.message ?? "Steam, game artwork, trailers, Rubylight features, iCloud Sync and Handoff. One purchase for Apple TV, iPhone and iPad.")
            }
        }
    }
}

/// A Settings row that needs Pro: in its usual place, with a lock, and opens the Pro screen
struct TVProLockedRow: View {
    let title: String
    let symbol: String
    let feature: ProFeature

    var body: some View {
        Button { ProStore.shared.ask(feature) } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text("Pro").foregroundStyle(.secondary)
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
            }
        }
    }
}

/// The version in About. For someone who bought Pro, six presses offer the free version to try
struct TVProVersionRow: View {
    let version: String
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        Button { pro.versionTapped() } label: {
            TVValueRow(title: "Version", symbol: "info.circle", value: version)
        }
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
struct TVProGameCard: View {
    var body: some View {
        Button { ProStore.shared.ask(.steam) } label: {
            HStack(spacing: 24) {
                Image(systemName: "lock.fill")
                    .font(.title3)
                    .foregroundStyle(TV.accent)
                VStack(alignment: .leading, spacing: 6) {
                    Text("More with Starlight Pro").font(.headline)
                    Text("Trailers, screenshots, achievements, patches and news for this game")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(30)
            .frame(width: 1000, alignment: .leading)
        }
        .buttonStyle(.card)
    }
}
