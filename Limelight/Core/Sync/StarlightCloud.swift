//
//  StarlightCloud.swift
//  Starlight
//
//  iCloud sync: the library choices follow the Apple ID to every device with Starlight. Nothing goes to a
//  server of ours; the data lives in the user's iCloud (key-value store, and the iCloud Keychain for the keys).
//

import Foundation
import Security
import UIKit

/// Keeps a few of Starlight's library choices in iCloud's key-value store, the same on every device signed in to
/// the same Apple ID: pinned games, hidden games, when each game was last played, the Steam account (ID), and the
/// artwork picked in Edit Artwork (SteamGridDB matches and images). The Steam and SteamGridDB keys are in the
/// Keychain on each device and are mirrored here too, because Apple TV doesn't take part in the iCloud Keychain:
/// that's how a key entered on the iPhone reaches the Apple TV (and the other way round).
///
/// Not synced, on purpose: PCs and pairing (each device is its own client on the PC, with its own access) and the
/// stream, controller and audio settings (each device has its own).
///
/// Each value carries the time it was last changed; the newer one wins, and a value that was there before sync
/// existed counts as the oldest, so a new device takes what iCloud has. Last played is merged game by game.
/// Without iCloud (signed out, or an app re-signed by someone else, like the unsigned .ipa) everything keeps
/// working on this device alone.
@objc final class StarlightCloud: NSObject, ObservableObject {
    @objc static let shared = StarlightCloud()

    enum Status: Equatable {
        case on
        case signedOut
        case unavailable
        /// Part of Starlight Pro, which isn't unlocked: nothing is sent or received
        case needsPro
    }

    @Published private(set) var status: Status = .unavailable

    static let pinnedKey = "StarlightPinnedApps"
    static let hiddenKey = "StarlightHiddenGames"
    static let lastPlayedKey = "StarlightLastPlayed"
    static let steamIDKey = "StarlightSteamID"
    static let matchKey = "StarlightSteamGridDBMatchOverrides"
    static let artKey = "StarlightSteamGridDBArtOverrides"
    private static let syncedKeys = [pinnedKey, hiddenKey, lastPlayedKey, steamIDKey, matchKey, artKey]
    /// The API keys, kept in the Keychain here and as text in iCloud ("" in iCloud = removed on another device)
    enum Secret: String, CaseIterable {
        case steam = "StarlightCloudSteamWebAPIKey"
        case steamGridDB = "StarlightCloudSteamGridDBAPIKey"
    }
    /// Posted (object: the Secret's raw value) when a key is saved or removed on this device
    static let secretChangedNotification = Notification.Name("StarlightSecretChanged")
    /// When each value last changed on this device (seconds since 1970)
    private static let stampsKey = "StarlightCloudStamps"
    /// In iCloud: when Reset Starlight erased iCloud too. Anything changed before it is dropped on every device
    /// instead of being sent back, so the reset reaches devices that were off or offline at the time
    private static let resetKey = "StarlightCloudResetAt"

    private let store = NSUbiquitousKeyValueStore.default
    private let defaults = UserDefaults.standard
    private var started = false
    /// What was last sent or received for each key, to spot local changes
    private var snapshot: [String: Data] = [:]
    /// Set while values from iCloud are being written, so they aren't sent back
    private var applying = false
    /// Hidden games from iCloud waiting for the games to load
    private var pendingHidden: Set<String>?

    private override init() { super.init() }

    // MARK: Start

    /// Called once the Home has its first state
    @objc func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.removeObserver(self)
        refreshStatus()
        NotificationCenter.default.addObserver(self, selector: #selector(identityChanged),
                                               name: .NSUbiquityIdentityDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(secretChanged(_:)),
                                               name: Self.secretChangedNotification, object: nil)
        if status == .needsPro {
            // Changes made meanwhile are only dated, so the newest wins once Pro is unlocked
            for key in Self.syncedKeys { snapshot[key] = data(defaults.object(forKey: key)) }
            NotificationCenter.default.addObserver(self, selector: #selector(localChanged),
                                                   name: UserDefaults.didChangeNotification, object: defaults)
        }
        guard status == .on else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(cloudChanged(_:)),
                                               name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store)
        NotificationCenter.default.addObserver(self, selector: #selector(localChanged),
                                               name: UserDefaults.didChangeNotification, object: defaults)
        merge(keys: Self.syncedKeys, initial: true)
        mergeSecrets(Secret.allCases)
        store.synchronize()
    }

    /// Pro was unlocked (sync starts, and merges with what's in iCloud) or went away (it stops)
    func proChanged() {
        guard started else { return }
        started = false
        start()
    }

    private func refreshStatus() {
        guard ProStore.isPro else {
            if status != .needsPro { status = .needsPro }
            return
        }
        // synchronize() is false when the app isn't entitled to iCloud (re-signed .ipa)
        let entitled = store.synchronize()
        #if os(tvOS)
        // Apple TV has no iCloud Drive, so the identity token stays nil even when signed in to iCloud; the
        // key-value store works with the iCloud account alone (and keeps values locally when signed out)
        let signedIn = entitled
        #else
        let signedIn = FileManager.default.ubiquityIdentityToken != nil
        #endif
        let newStatus: Status = !entitled ? .unavailable : (signedIn ? .on : .signedOut)
        if status != newStatus { status = newStatus }
    }

    @objc private func identityChanged() {
        DispatchQueue.main.async {
            let wasOn = self.status == .on
            self.refreshStatus()
            if !wasOn && self.status == .on {
                self.started = false
                self.start()
            }
        }
    }

    // MARK: Stamps

    private func localStamp(_ key: String) -> Double {
        (defaults.dictionary(forKey: Self.stampsKey)?[key] as? NSNumber)?.doubleValue ?? 0
    }

    private func setLocalStamp(_ key: String, _ stamp: Double) {
        var stamps = defaults.dictionary(forKey: Self.stampsKey) ?? [:]
        stamps[key] = stamp
        defaults.set(stamps, forKey: Self.stampsKey)
    }

    private func cloudStamp(_ key: String) -> Double { store.double(forKey: key + ".stamp") }

    private var resetAt: Double { store.double(forKey: Self.resetKey) }

    private func data(_ value: Any?) -> Data? {
        guard let value = value else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }

    // MARK: Merge

    /// Brings this device and iCloud to the same values for `keys`
    private func merge(keys: [String], initial: Bool) {
        var changedHere: [String] = []
        let reset = resetAt
        applying = true
        for key in keys {
            var local = defaults.object(forKey: key)
            var cloud = store.object(forKey: key)
            if key == Self.lastPlayedKey {
                // Game by game, the latest time; plays from before an iCloud reset are dropped
                let original = local as? [String: Any] ?? [:]
                let afterReset: ([String: Any]) -> [String: Any] = { list in
                    reset > 0 ? list.filter { (($0.value as? NSNumber)?.doubleValue ?? 0) > reset } : list
                }
                let mine = afterReset(original)
                let theirs = afterReset(cloud as? [String: Any] ?? [:])
                var merged = mine
                for (game, time) in theirs {
                    let other = (time as? NSNumber)?.doubleValue ?? 0
                    if other > ((merged[game] as? NSNumber)?.doubleValue ?? 0) { merged[game] = time }
                }
                if data(merged) != data(original) {
                    if merged.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(merged, forKey: key) }
                    changedHere.append(key)
                }
                if data(merged) != data(cloud as? [String: Any] ?? [:]) {
                    if merged.isEmpty { store.removeObject(forKey: key) } else { store.set(merged, forKey: key) }
                }
                snapshot[key] = merged.isEmpty ? nil : data(merged)
                continue
            }
            if reset > 0 {
                // Changed before the iCloud reset (or never stamped): drop it here and in iCloud
                if local != nil && localStamp(key) <= reset {
                    defaults.removeObject(forKey: key)
                    setLocalStamp(key, 0)
                    local = nil
                    changedHere.append(key)
                }
                if cloud != nil && cloudStamp(key) <= reset {
                    store.removeObject(forKey: key)
                    store.removeObject(forKey: key + ".stamp")
                    cloud = nil
                }
                if local == nil && cloud == nil {
                    snapshot[key] = nil
                    continue
                }
            }
            let mineStamp = localStamp(key)
            let theirStamp = cloudStamp(key)
            if cloud != nil && (local == nil || theirStamp > mineStamp) {
                if data(cloud) != data(local) {
                    defaults.set(cloud, forKey: key)
                    changedHere.append(key)
                }
                setLocalStamp(key, theirStamp)
                snapshot[key] = data(cloud)
            } else if local != nil && (cloud == nil || mineStamp > theirStamp) {
                store.set(local, forKey: key)
                store.set(mineStamp, forKey: key + ".stamp")
                snapshot[key] = data(local)
            } else {
                snapshot[key] = data(local)
            }
        }
        applying = false
        if !changedHere.isEmpty { applied(changedHere, initial: initial) }
    }

    @objc private func cloudChanged(_ note: Notification) {
        let keys = (note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]) ?? []
        if keys.contains(Self.resetKey) {
            // Another device erased iCloud too: drop everything from before it, keys included
            DispatchQueue.main.async {
                SteamGridDBManager.shared().reloadApiKey()
                self.merge(keys: Self.syncedKeys, initial: false)
                self.mergeSecrets(Secret.allCases)
            }
            return
        }
        let secrets = Secret.allCases.filter { keys.contains($0.rawValue) || keys.contains($0.rawValue + ".stamp") }
        if !secrets.isEmpty { DispatchQueue.main.async { self.mergeSecrets(secrets) } }
        let ours = Set(keys.map { $0.hasSuffix(".stamp") ? String($0.dropLast(6)) : $0 }).intersection(Self.syncedKeys)
        guard !ours.isEmpty else { return }
        DispatchQueue.main.async { self.merge(keys: Array(ours), initial: false) }
    }

    @objc private func localChanged() {
        guard !applying, status == .on || status == .needsPro else { return }
        let now = Date().timeIntervalSince1970
        for key in Self.syncedKeys {
            let value = defaults.object(forKey: key)
            let current = data(value)
            guard current != snapshot[key] else { continue }
            snapshot[key] = current
            if key != Self.lastPlayedKey {
                applying = true
                setLocalStamp(key, now)
                applying = false
            }
            guard status == .on else { continue }
            if key != Self.lastPlayedKey { store.set(now, forKey: key + ".stamp") }
            if let value = value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
        }
    }

    // MARK: Keys

    private func localSecret(_ secret: Secret) -> String? {
        let key: String?
        switch secret {
        case .steam: key = SteamKeychain.load()
        case .steamGridDB: key = SteamGridDBManager.shared().apiKey
        }
        return (key?.isEmpty ?? true) ? nil : key
    }

    /// Writes a key that came from iCloud (nil: removed on another device), without sending it back
    private func setLocalSecret(_ secret: Secret, _ value: String?) {
        applying = true
        switch secret {
        case .steam:
            if let value = value { SteamKeychain.save(value) } else { SteamKeychain.delete() }
        case .steamGridDB:
            SteamGridDBManager.shared().apiKey = value
        }
        applying = false
    }

    /// The user saved or removed a key here: it's the newest, so it goes to iCloud
    @objc private func secretChanged(_ note: Notification) {
        guard !applying, let raw = note.object as? String, let secret = Secret(rawValue: raw) else { return }
        let now = Date().timeIntervalSince1970
        setLocalStamp(secret.rawValue, now)
        guard status == .on else { return }
        store.set(localSecret(secret) ?? "", forKey: secret.rawValue)
        store.set(now, forKey: secret.rawValue + ".stamp")
    }

    /// Brings this device and iCloud to the same keys: the newer change wins; a device that never had a key takes
    /// iCloud's, and a key saved before this sync existed goes to iCloud when iCloud has none
    private func mergeSecrets(_ secrets: [Secret]) {
        guard status == .on else { return }
        let reset = resetAt
        var arrived: [Secret] = []
        for secret in secrets {
            let key = secret.rawValue
            var local = localSecret(secret)
            var cloud = store.string(forKey: key)
            let mine = localStamp(key)
            let theirs = cloudStamp(key)
            if reset > 0 {
                if cloud != nil && theirs <= reset {
                    store.removeObject(forKey: key)
                    store.removeObject(forKey: key + ".stamp")
                    cloud = nil
                }
                if local != nil && mine <= reset {
                    setLocalSecret(secret, nil)
                    setLocalStamp(key, 0)
                    local = nil
                    arrived.append(secret)
                }
            }
            guard let cloudValue = cloud else {
                if let local = local {
                    store.set(local, forKey: key)
                    store.set(mine, forKey: key + ".stamp")
                }
                continue
            }
            if theirs > mine || (local == nil && mine == 0) {
                let value = cloudValue.isEmpty ? nil : cloudValue
                if value != local {
                    setLocalSecret(secret, value)
                    arrived.append(secret)
                }
                setLocalStamp(key, theirs)
            } else if mine > theirs {
                store.set(local ?? "", forKey: key)
                store.set(mine, forKey: key + ".stamp")
            }
        }
        for secret in Set(arrived) {
            switch secret {
            case .steam:
                Task { @MainActor in SteamManager.shared.reloadAccountFromDefaults() }
            case .steamGridDB:
                // The Home picks up the key and downloads the artwork
                NotificationCenter.default.post(name: Notification.Name("StarlightArtworkKeySynced"), object: nil)
            }
        }
    }

    // MARK: Reset

    /// Reset Starlight › This Device and iCloud: erases the Steam key from the iCloud Keychain and the library
    /// choices from iCloud, and marks the time, so every device drops what it had from before (the SteamGridDB key
    /// is erased by its manager). This device's own data is erased by the reset that follows.
    @objc func eraseEverywhere() {
        SteamKeychain.delete()
        guard status == .on else { return }
        store.set(Date().timeIntervalSince1970, forKey: Self.resetKey)
        for key in Self.syncedKeys + Secret.allCases.map(\.rawValue) {
            store.removeObject(forKey: key)
            store.removeObject(forKey: key + ".stamp")
        }
        store.synchronize()
    }

    /// Reset Starlight: stop sending and receiving before this device's data is erased, so emptying it here
    /// isn't taken for a change and sent to iCloud
    @objc func stopForReset() {
        NotificationCenter.default.removeObserver(self)
        applying = true
    }

    // MARK: Values that arrived from iCloud

    private func applied(_ keys: [String], initial: Bool) {
        if keys.contains(Self.matchKey) || keys.contains(Self.artKey) {
            // Download the artwork picked on another device
            SteamGridDBManager.shared().applySyncedChoices()
        }
        if keys.contains(Self.hiddenKey) {
            pendingHidden = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
            if let model = model { applyHidden(model) }
        }
        if keys.contains(Self.steamIDKey) {
            Task { @MainActor in SteamManager.shared.reloadAccountFromDefaults() }
        }
        // Pinned, last played and artwork: the Home refreshes from them
        NotificationCenter.default.post(name: Notification.Name("StarlightArtworkUpdated"), object: nil)
    }

    // MARK: Hidden games

    private weak var model: LibraryStore?

    /// The games are in: hidden games follow iCloud, and the hidden list starts from this device's if there's none
    func gamesUpdated(_ model: LibraryStore) {
        self.model = model
        guard !model.games.isEmpty else { return }
        if defaults.object(forKey: Self.hiddenKey) == nil {
            // First time: this device's hidden games, as the oldest value (iCloud's, if any, wins)
            applying = true
            defaults.set(model.games.filter(\.hidden).map(\.id).sorted(), forKey: Self.hiddenKey)
            applying = false
            if status == .on {
                merge(keys: [Self.hiddenKey], initial: true)
            } else {
                snapshot[Self.hiddenKey] = data(defaults.object(forKey: Self.hiddenKey))
            }
        }
        applyHidden(model)
    }

    private func applyHidden(_ model: LibraryStore) {
        guard let wanted = pendingHidden, !model.games.isEmpty else { return }
        pendingHidden = nil
        for game in model.games where game.hidden != wanted.contains(game.id) {
            model.actionWithoutSync("hide", game)
        }
    }

    /// The user hid or showed a game here
    func setHidden(_ id: String, _ hidden: Bool) {
        var list = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
        if hidden { list.insert(id) } else { list.remove(id) }
        defaults.set(list.sorted(), forKey: Self.hiddenKey)
    }

    // MARK: Settings

    var statusText: String {
        switch status {
        case .on: return "On"
        case .signedOut: return "Sign in to iCloud"
        case .unavailable: return "Not available"
        case .needsPro: return "Pro"
        }
    }
}

/// Keychain items that sync through the iCloud Keychain (end-to-end encrypted by Apple) when it's available, and
/// stay on the device otherwise
enum SyncedKeychain {
    static func load(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func save(_ data: Data, service: String, account: String) {
        delete(service: service, account: account)
        var item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrSynchronizable as String: true,
            kSecValueData as String: data
        ]
        if SecItemAdd(item as CFDictionary, nil) != errSecSuccess {
            // No iCloud Keychain for this app (re-signed .ipa): on this device only
            item[kSecAttrSynchronizable as String] = false
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// An item saved before sync existed (on this device only) moves to the iCloud Keychain
    static func migrate(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return }
        save(data, service: service, account: account)
    }
}
