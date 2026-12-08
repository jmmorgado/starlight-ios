//
//  StarlightComponents.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security
import CryptoKit

// MARK: - Status cluster

/// Clock, game controller, network and battery. iPhone hides the system status bar in landscape,
/// so the app shows its own (like game consoles and Backbone do), drawn with SF Symbols.
final class DeviceStatus: ObservableObject {
    static let shared = DeviceStatus()

    enum Network { case wifi, cellular, wired, none }
    enum ControllerBrand { case playstation, xbox, other }

    @Published var now = Date()
    @Published var batteryLevel: Float = -1
    @Published var charging = false
    @Published var network: Network = .none
    @Published var controllerConnected = false
    @Published var controllerBattery: Float?
    @Published var controllerBrand: ControllerBrand = .other

    private let monitor = NWPathMonitor()
    private var timer: Timer?

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBattery()
        refreshControllers()

        monitor.pathUpdateHandler = { [weak self] path in
            let network: Network
            if path.status != .satisfied {
                network = .none
            } else if path.usesInterfaceType(.wifi) {
                network = .wifi
            } else if path.usesInterfaceType(.wiredEthernet) {
                network = .wired
            } else if path.usesInterfaceType(.cellular) {
                network = .cellular
            } else {
                network = .wifi
            }
            DispatchQueue.main.async { self?.network = network }
        }
        monitor.start(queue: DispatchQueue(label: "starlight.network-status"))

        let center = NotificationCenter.default
        center.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.refreshBattery() }
        center.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.refreshBattery() }
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.refreshControllers() }
        center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.refreshControllers() }

        // Clock and controller battery (no change notifications for the latter)
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.now = Date()
            self?.refreshControllers()
        }
    }

    private func refreshBattery() {
        batteryLevel = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        charging = state == .charging || state == .full
    }

    private func refreshControllers() {
        let controllers = GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }
        controllerConnected = !controllers.isEmpty
        let category = (controllers.first?.productCategory ?? "").lowercased()
        if category.contains("dualsense") || category.contains("dualshock") || category.contains("playstation") {
            controllerBrand = .playstation
        } else if category.contains("xbox") {
            controllerBrand = .xbox
        } else {
            controllerBrand = .other
        }
        if let level = controllers.compactMap({ $0.battery?.batteryLevel }).first, level > 0 {
            controllerBattery = level
        } else {
            controllerBattery = nil
        }
    }
}

struct StatusCluster: View {
    var body: some View {
        StatusIcons()
            .padding(.horizontal, 6)
            .modifier(ToolbarItemGlass())
    }
}

/// Clock, controller, network and battery (inside the PC capsule in the navigation bar)
struct StatusIcons: View {
    @ObservedObject private var status = DeviceStatus.shared

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: status.now)
    }

    private var batterySymbol: String {
        if status.charging { return "battery.100.bolt" }
        let level = status.batteryLevel
        if level < 0 { return "battery.100" }
        switch level {
        case ..<0.13: return "battery.0"
        case ..<0.38: return "battery.25"
        case ..<0.63: return "battery.50"
        case ..<0.88: return "battery.75"
        default: return "battery.100"
        }
    }

    private var networkSymbol: String {
        switch status.network {
        case .wifi: return "wifi"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .wired: return "cable.connector"
        case .none: return "wifi.slash"
        }
    }

    private var controllerSymbol: String {
        switch status.controllerBrand {
        case .playstation: return "playstation.logo"
        case .xbox: return "xbox.logo"
        case .other: return "gamecontroller.fill"
        }
    }

    var body: some View {
        // Same layout as console-style launchers: clock, then controller, network and battery icons
        HStack(spacing: 12) {
            Text(timeText)
                .slFont(15, weight: .semibold)
                .monospacedDigit()
            if status.controllerConnected {
                Image(systemName: controllerSymbol)
                    .accessibilityLabel(status.controllerBattery.map { "Controller connected, battery \(Int(($0 * 100).rounded())) percent" } ?? "Controller connected")
            }
            Image(systemName: networkSymbol)
                .accessibilityLabel(status.network == .none ? "No network" : "Network connected")
            Image(systemName: batterySymbol)
                .foregroundStyle(!status.charging && status.batteryLevel >= 0 && status.batteryLevel < 0.2 ? Color.red : Color.white)
                .accessibilityLabel(status.batteryLevel >= 0 ? "Battery \(Int((status.batteryLevel * 100).rounded())) percent" : "Battery")
        }
        .slFont(15, weight: .semibold)
        .foregroundStyle(.white)
        .lineLimit(1)
        .fixedSize()
    }
}

/// iOS 26 wraps navigation bar items in Liquid Glass itself; earlier versions get a material capsule
struct ToolbarItemGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}

// MARK: - Shared pieces

// MARK: - Images (memory and disk cache)

/// Every image Starlight shows goes through here: artwork files already on the device, and images from the web
/// (Steam's artwork, trailers' posters, screenshots, achievement icons, SteamGridDB thumbnails). Decoded images
/// stay in memory (up to 150 MB, NSCache lets them go under memory pressure); web images are also kept on disk in
/// Caches/StarlightImages (up to 300 MB, the least recently used go first), so they show at once next time and
/// without a connection. iOS may clear Caches when space is short, and Reset Starlight empties it.
final class ImageStore {
    static let shared = ImageStore()

    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 150 * 1024 * 1024
        return cache
    }()
    private let folder: URL
    private let diskLimit = 300 * 1024 * 1024
    private let queue = DispatchQueue(label: "starlight.images", qos: .utility)
    /// Callbacks waiting for a download already under way (main thread only)
    private var waiting: [URL: [(UIImage?) -> Void]] = [:]
    private var writesSinceTrim = 0

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("StarlightImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        queue.async { [weak self] in self?.trim() }
    }

    private func cost(_ image: UIImage) -> Int {
        Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    /// Decoded once, here, rather than while the screen draws (smoother scrolling)
    private func decoded(_ image: UIImage) -> UIImage {
        image.preparingForDisplay() ?? image
    }

    // MARK: Files on the device

    func image(atPath path: String?) -> UIImage? {
        guard let path = path else { return nil }
        if let cached = memory.object(forKey: path as NSString) { return cached }
        guard let file = UIImage(contentsOfFile: path) else { return nil }
        let image = decoded(file)
        memory.setObject(image, forKey: path as NSString, cost: cost(image))
        return image
    }

    func remove(paths: [String?]) {
        for case let path? in paths { memory.removeObject(forKey: path as NSString) }
        ArtworkRevision.shared.bump()
    }

    // MARK: Images from the web

    func cachedImage(for url: URL) -> UIImage? {
        memory.object(forKey: url.absoluteString as NSString)
    }

    private func diskURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(digest)
    }

    /// Memory, then disk, then the network. The completion runs on the main thread.
    func load(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let image = cachedImage(for: url) { completion(image); return }
        if waiting[url] != nil { waiting[url]?.append(completion); return }
        waiting[url] = [completion]
        let file = diskURL(for: url)
        queue.async { [weak self] in
            guard let self = self else { return }
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
                // Least recently used: a read counts as a use
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                self.finish(url, self.decoded(image))
                return
            }
            URLSession.shared.dataTask(with: url) { data, response, _ in
                guard let data = data, (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                      let image = UIImage(data: data) else {
                    self.finish(url, nil)
                    return
                }
                self.queue.async {
                    try? data.write(to: file, options: .atomic)
                    self.writesSinceTrim += 1
                    if self.writesSinceTrim >= 50 { self.trim() }
                    self.finish(url, self.decoded(image))
                }
            }.resume()
        }
    }

    private func finish(_ url: URL, _ image: UIImage?) {
        if let image = image {
            memory.setObject(image, forKey: url.absoluteString as NSString, cost: cost(image))
        }
        DispatchQueue.main.async { [weak self] in
            let callbacks = self?.waiting.removeValue(forKey: url) ?? []
            callbacks.forEach { $0(image) }
        }
    }

    /// Keeps the disk cache under its limit, least recently used first (on `queue`)
    private func trim() {
        writesSinceTrim = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { file -> (URL, Int, Date)? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > diskLimit else { return }
        entries.sort { $0.2 < $1.2 }
        for (file, size, _) in entries where total > diskLimit {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }
}

/// Moves on whenever artwork on the device is replaced (Edit Artwork, new downloads). Artwork views observe it, so
/// they draw the new file even though its path is the same (SwiftUI would otherwise keep showing the old image)
final class ArtworkRevision: ObservableObject {
    static let shared = ArtworkRevision()
    @Published private(set) var value = 0

    func bump() {
        if Thread.isMainThread { value += 1 } else { DispatchQueue.main.async { self.value += 1 } }
    }
}

/// AsyncImage with Starlight's memory and disk cache: the same content closure and phases, but an image seen
/// before shows at once (also offline) instead of being downloaded again.
struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    private let content: (AsyncImagePhase) -> Content
    @State private var phase: AsyncImagePhase

    init(url: URL?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.content = content
        if let url = url, let image = ImageStore.shared.cachedImage(for: url) {
            _phase = State(initialValue: .success(Image(uiImage: image)))
        } else {
            _phase = State(initialValue: .empty)
        }
    }

    var body: some View {
        content(phase)
            .task(id: url) { await load() }
    }

    private func load() async {
        guard let url = url else { phase = .empty; return }
        if let image = ImageStore.shared.cachedImage(for: url) {
            phase = .success(Image(uiImage: image))
            return
        }
        phase = .empty
        let image: UIImage? = await withCheckedContinuation { continuation in
            ImageStore.shared.load(url) { continuation.resume(returning: $0) }
        }
        guard !Task.isCancelled else { return }
        phase = image.map { .success(Image(uiImage: $0)) } ?? .failure(URLError(.cannotDecodeContentData))
    }
}

struct ArtworkImage: View {
    let path: String?
    let fallbackText: String
    var remoteURL: URL? = nil
    /// Redraws when artwork is replaced in place
    @ObservedObject private var revision = ArtworkRevision.shared

    var body: some View {
        if let image = ArtworkCache.shared.image(path) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else if let url = remoteURL {
            CachedAsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Group {
            ZStack {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.10)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(fallbackText)
                    .slFont(13, weight: .semibold)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(8)
            }
        }
    }
}

/// The game options shown in the ••• menu and on long-press
/// A game card's ••• (and long press): Play first, then the same options as the game page's •••
struct GameCardMenuItems: View {
    let game: GameItem
    @ObservedObject var model: HomeModel

    var body: some View {
        if game.isInstalled {
            Button { model.launch(game) } label: {
                Label("Play", systemImage: "play.fill")
            }
            Divider()
        }
        GameMenuItems(game: game, model: model)
    }
}

struct GameMenuItems: View {
    let game: GameItem
    @ObservedObject var model: HomeModel

    var body: some View {
        if game.isInstalled {
            installedItems
        } else {
            // Steam games that aren't on the PC: only the artwork can be changed
            Button { model.editingGame = game } label: {
                Label("Edit Artwork…", systemImage: "photo.on.rectangle.angled")
            }
        }
    }

    @ViewBuilder
    private var installedItems: some View {
        if game.canContinueHere {
            // Rubylight: take the game over from the device playing it
            Button { model.action("continueHere", game) } label: {
                Label("Continue Here", systemImage: "arrow.down.forward.and.arrow.up.backward")
            }
            Divider()
        }
        Button { model.action("pin", game) } label: {
            Label(game.pinned ? "Unpin" : "Pin", systemImage: game.pinned ? "pin.slash" : "pin")
        }
        Button { model.action("copyLink", game) } label: {
            Label("Copy Shortcut Link", systemImage: "link")
        }
        Button { model.action("saveIcon", game) } label: {
            Label("Save Icon to Photos", systemImage: "photo")
        }
        Button { model.editingGame = game } label: {
            Label("Edit Artwork…", systemImage: "photo.on.rectangle.angled")
        }
        Button { model.action("hide", game) } label: {
            Label(game.hidden ? "Show Game" : "Hide Game", systemImage: game.hidden ? "eye" : "eye.slash")
        }
        if game.running {
            Button(role: .destructive) { model.action("quit", game) } label: {
                Label("Quit Game", systemImage: "xmark.circle")
            }
        }
    }
}

struct EmptyStateView: View {
    @ObservedObject var model: HomeModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: model.hosts.isEmpty ? "desktopcomputer" : "gamecontroller")
                .slFont(40, weight: .light)
                .foregroundStyle(SL.accent)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if model.hosts.isEmpty {
                Button { model.command("addHost") } label: {
                    Label("Add PC", systemImage: "plus")
                }
                .primaryGlassButton()
            } else if let host = model.currentHost, !host.paired {
                Button { model.onSelectHost?(host.id) } label: {
                    Label("Pair with \(host.name)", systemImage: "link")
                }
                .primaryGlassButton()
            } else if let host = model.currentHost {
                Button { model.hostAction("refresh", host) } label: {
                    Label("Refresh Games", systemImage: "arrow.clockwise")
                }
                .primaryGlassButton()
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        if model.hosts.isEmpty { return "No PCs yet" }
        guard let host = model.currentHost else { return "Choose a PC" }
        if host.permissionDenied { return "\(host.name) isn't sharing its games" }
        return host.paired ? "No games found" : "\(host.name) isn't paired"
    }

    private var message: String {
        if model.hosts.isEmpty { return "Starlight finds PCs running Sunshine or Vibepollo on your network. You can also add one by address." }
        guard let host = model.currentHost else { return "Pick a PC from the menu at the top." }
        if host.permissionDenied {
            return "On the PC, open the Vibepollo Web UI, go to Client Management, select this iPhone and turn on \u{201C}List applications\u{201D} and \u{201C}Launch applications\u{201D}. Then refresh."
        }
        return host.paired ? "Refresh to load the games from \(host.name)." : "Pair once to see and stream its games."
    }
}
