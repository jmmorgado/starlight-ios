//
//  ProStore.swift
//  Starlight (Core)
//
//  Starlight Pro: one app for everyone, with the Pro features unlocked by a one-time purchase in the App Store
//  (the same purchase on iPhone, iPad and Apple TV). Everything that depends on it asks `ProStore.isPro`; the
//  screens observe `ProStore.shared` and open the Pro screen with `ask(_:)`. No interface here.
//

import Foundation
import Combine
import StoreKit

/// What Starlight Pro adds, as its screens list it
enum ProFeature: String, CaseIterable, Identifiable {
    case steam, artwork, trailers, rubylight, iCloud, handoff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steam: return "Steam"
        case .artwork: return "Game Artwork"
        case .trailers: return "Trailers"
        case .rubylight: return "Rubylight Features"
        case .iCloud: return "iCloud Sync"
        case .handoff: return "Handoff"
        }
    }

    /// SF Symbol
    var symbol: String {
        switch self {
        case .steam: return "person.crop.circle"
        case .artwork: return "photo.on.rectangle.angled"
        case .trailers: return "play.rectangle"
        case .rubylight: return "sparkles.tv"
        case .iCloud: return "icloud"
        case .handoff: return "arrow.left.arrow.right"
        }
    }

    var detail: String {
        switch self {
        case .steam: return "Your whole collection, playtime, achievements, screenshots, patches and news"
        case .artwork: return "Covers, backgrounds and logos from Steam and SteamGridDB, and Edit Artwork"
        case .trailers: return "On the Home carousel and on game pages"
        case .rubylight: return "Continue Here, Join, Guests, Launch Curtain and Quick Suspend"
        case .iCloud: return "Pinned and hidden games, keys and artwork choices on all your devices"
        case .handoff: return "Move a game between iPhone and iPad"
        }
    }
}

/// The Pro screen, asked for from somewhere: the feature that was locked, or nil (Settings)
struct ProOffer: Identifiable {
    let id = UUID()
    let feature: ProFeature?
}

@objc(StarlightPro)
final class ProStore: NSObject, ObservableObject {
    static let shared = ProStore()

    /// The non-consumable in App Store Connect
    static let productID = "com.jmmorgado.starlight.pro"
    /// Posted on the main queue after Pro was unlocked, or went away
    static let changedNotification = Notification.Name("StarlightProChanged")

    /// The purchase as last seen on this device, for the launch and offline; the App Store has the last word
    private static let ownedKey = "StarlightProOwned"
    private static let simulateFreeKey = "StarlightProSimulateFree"

    /// Pro is on: bought, and not trying the free version. Safe from any thread
    @objc static var isPro: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: ownedKey) && !defaults.bool(forKey: simulateFreeKey)
    }

    /// The same for the screens, which redraw when it changes
    @Published private(set) var isPro = ProStore.isPro
    /// In the user's currency ("4,99 €"), once the App Store has answered
    @Published private(set) var price: String?
    /// A purchase or Restore Purchases is running
    @Published private(set) var busy = false
    /// How the last purchase or restore went, when there's something to say
    @Published private(set) var message: String?
    /// The Pro screen to show
    @Published var offer: ProOffer?
    /// The Free / Pro choice opened from the version in About
    @Published var choosingVersion = false

    private var product: Product?
    private var updates: Task<Void, Never>?
    private var versionTaps = 0
    private var lastVersionTap = Date.distantPast

    private override init() { super.init() }

    // MARK: Purchase

    /// At launch: what this Apple Account owns, and purchases that arrive on their own from now on (another
    /// device, Family Sharing, Ask to Buy, a refund)
    func start() {
        guard updates == nil else { return }
        updates = Task { @MainActor [weak self] in
            await self?.refresh()
            await self?.loadProduct()
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    @MainActor
    private func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        UserDefaults.standard.set(owned, forKey: Self.ownedKey)
        apply()
    }

    /// The product from the App Store (its price); nil while it can't be reached
    @MainActor
    @discardableResult
    func loadProduct() async -> Product? {
        if let product { return product }
        product = try? await Product.products(for: [Self.productID]).first
        price = product?.displayPrice
        return product
    }

    /// `confirm` shows the system's purchase sheet (the screen's `purchase` environment action)
    @MainActor
    func buy(confirm: (Product) async throws -> Product.PurchaseResult) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        guard let product = await loadProduct() else {
            message = "Starlight Pro isn't available from the App Store right now. Try again later."
            return
        }
        do {
            switch try await confirm(product) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                unlock()
            case .success(.unverified):
                message = "The App Store couldn't verify the purchase. Try Restore Purchases."
            case .pending:
                message = "Waiting for approval. Pro unlocks as soon as the purchase is approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = "The purchase didn't go through. Try again later."
        }
    }

    @MainActor
    func restore() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = "Couldn't reach the App Store. Try again later."
            return
        }
        await refresh()
        if UserDefaults.standard.bool(forKey: Self.ownedKey) {
            unlock()
            message = "Starlight Pro is unlocked."
        } else {
            message = "No Starlight Pro purchase was found for this Apple Account."
        }
    }

    @MainActor
    private func unlock() {
        UserDefaults.standard.set(true, forKey: Self.ownedKey)
        UserDefaults.standard.set(false, forKey: Self.simulateFreeKey)
        apply()
    }

    /// Opens the Pro screen, for a locked feature or for Pro in general
    func ask(_ feature: ProFeature?) {
        message = nil
        offer = ProOffer(feature: feature)
    }

    /// The same from Moonlight's side: a link, Shortcut or pinned game that needs Continue Here or Join
    @objc static func askForRubylight() { shared.ask(.rubylight) }

    // MARK: Free or Pro (the version in About)

    /// Six taps on the version, by someone who bought Pro, offer the free version to try. Free users see nothing
    func versionTapped() {
        let now = Date()
        versionTaps = now.timeIntervalSince(lastVersionTap) < 1.5 ? versionTaps + 1 : 1
        lastVersionTap = now
        guard versionTaps >= 6 else { return }
        versionTaps = 0
        choosingVersion = UserDefaults.standard.bool(forKey: Self.ownedKey)
    }

    /// Free: the app as it is without Pro. The purchase stays
    func use(free: Bool) {
        UserDefaults.standard.set(free, forKey: Self.simulateFreeKey)
        apply()
    }

    // MARK: Changes

    /// Lets everything that depends on Pro start or stop
    private func apply() {
        guard isPro != Self.isPro else { return }
        isPro = Self.isPro
        StarlightCloud.shared.proChanged()
        SteamManager.shared.proChanged()
        SteamStore.shared.proChanged()
        SteamGridDBManager.shared().proChanged()
        NotificationCenter.default.post(name: Self.changedNotification, object: nil)
    }
}
