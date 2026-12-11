//
//  TVStreamMenu.swift
//  Starlight (Apple TV)
//
//  The menu over a stream on Apple TV, in the system's style: a Liquid Glass bar at the bottom like the
//  video player's, opened with Back or Play/Pause on the Siri Remote, or by holding Start on a controller.
//  Its items come from Core (StreamMenu) and its Stream Settings and Controls pages from the settings
//  definition (Core/Settings), so they are the same as on iPhone and iPad. Values are the Apple TV's own,
//  kept where Settings › Starlight keeps them (TVStreamSettingsStore).
//

import SwiftUI
import UIKit

// MARK: - The Apple TV's stream settings (the keys Moonlight's Apple TV code reads)

enum TVStreamSettingsStore {
    /// streamResolution → size, as TemporarySettings reads it
    static let sizes: [Int: (width: Int, height: Int)] = [0: (1280, 720), 1: (1920, 1080), 2: (3840, 2160), 3: (2560, 1440)]

    private static var defaults: UserDefaults { .standard }
    private static func key(_ setting: SettingKey) -> String? { SettingsSchema.shared.item(setting).tv?.key }

    private static func int(_ setting: SettingKey, _ fallback: Int) -> Int {
        guard let key = key(setting), defaults.object(forKey: key) != nil else { return fallback }
        let value = defaults.integer(forKey: key)
        return value == 0 && fallback != 0 && setting != .codec ? fallback : value
    }

    private static func bool(_ setting: SettingKey, _ fallback: Bool) -> Bool {
        guard let key = key(setting), defaults.object(forKey: key) != nil else { return fallback }
        // Toggles, and Moonlight's older 0/1 choices (frame pacing)
        return defaults.integer(forKey: key) != 0 || defaults.bool(forKey: key)
    }

    /// The resolutions offered on Apple TV: (streamResolution value, name), in the definition's order
    static var resolutions: [SettingsSchema.Choice] {
        SettingsSchema.shared.item(.resolution).tv?.choices ?? []
    }

    static func resolutionIndex(width: Int, height: Int) -> Int {
        sizes.first { $0.value.width == width && $0.value.height == height }?.key ?? 1
    }

    /// The saved values, with this Apple TV's rules applied (as for streaming)
    static func load() -> StreamSettings {
        var s = StreamSettings()
        let size = sizes[int(.resolution, 1)] ?? (1920, 1080)
        s.width = size.width
        s.height = size.height
        s.framerate = int(.framerate, 60)
        s.bitrate = int(.bitrate, 20000)
        s.codec = int(.codec, 0)
        s.hdr = bool(.hdr, false)
        s.framePacing = bool(.framePacing, false)
        s.audioConfig = int(.audioChannels, 2)
        s.audioOnPC = bool(.audioOnPC, false)
        s.optimizeGames = bool(.optimizeGames, true)
        s.statsOverlay = bool(.statsOverlay, false)
        s.multiController = bool(.multiController, true)
        s.swapABXY = bool(.swapABXY, false)
        s.btMouse = bool(.btMouse, false)
        return StreamSettings(s.dictionary(includingOnScreenGamepad: false), options: .device())
    }

    static func save(_ s: StreamSettings) {
        func set(_ setting: SettingKey, _ value: Any) {
            if let key = key(setting) { defaults.set(value, forKey: key) }
        }
        set(.resolution, String(resolutionIndex(width: s.width, height: s.height)))
        set(.framerate, String(s.framerate))
        set(.bitrate, String(s.bitrate))
        set(.codec, String(s.codec))
        set(.hdr, s.hdr)
        set(.framePacing, s.framePacing)
        set(.audioChannels, String(s.audioConfig))
        set(.audioOnPC, s.audioOnPC)
        set(.optimizeGames, s.optimizeGames)
        set(.statsOverlay, s.statsOverlay)
        set(.multiController, s.multiController)
        set(.swapABXY, s.swapABXY)
        set(.btMouse, s.btMouse)
    }
}

// MARK: - Bridge used by StreamFrameViewController (Apple TV)

@objc(StarlightTVStreamMenu)
final class TVStreamMenu: NSObject, RubylightMenu {
    private let model: TVStreamMenuModel
    private lazy var host: UIHostingController<TVStreamMenuView> = {
        let controller = UIHostingController(rootView: TVStreamMenuView(model: model))
        controller.view.backgroundColor = .clear
        return controller
    }()

    /// Full screen and transparent, over the stream
    @objc var viewController: UIViewController { host }
    @objc var isOpen: Bool { model.isOpen }

    /// "resume", "keyboard", "stats", "disconnect", "quit", "reconnect" (settings saved; reconnect to use them),
    /// "controls" (settings saved; apply the ones that don't reconnect)
    @objc var onAction: ((String) -> Void)? {
        didSet { model.onAction = onAction }
    }

    /// Opened (true) or closed (false), however that happened
    @objc var onOpenChanged: ((Bool) -> Void)? {
        didSet { model.onOpenChanged = onOpenChanged }
    }

    @objc init(gameName: String, statsVisible: Bool) {
        model = TVStreamMenuModel(gameName: gameName, statsVisible: statsVisible)
        super.init()
    }

    @objc func open() { model.open() }
    @objc func close() { model.close() }

    /// Back on the remote: a settings page goes back to the menu, the menu closes
    @objc func back() { model.back() }

    @objc func setStatsVisible(_ visible: Bool) { model.statsVisible = visible }

    // MARK: Rubylight (the same calls as the iPhone's menu, from the shared Rubylight code)

    /// The PC's guest list (GET /session/guests). A new request to join opens the menu on Guests.
    @objc func setGuests(_ info: [String: Any]) { model.loadGuests(info) }

    /// Quick Suspend: visible (Bool), enabled (Bool), title (String). Hidden when the game can't be suspended
    @objc func setQuickSuspend(_ info: [String: Any]) { model.quickSuspend = StreamMenu.quickSuspend(info) }

    /// A short message at the top of the open menu, for a few seconds (why the game wasn't suspended)
    @objc func showNotice(_ text: String) { model.showNotice(text) }

    /// ("approve" | "deny" | "kick" | "revoke" | "permission", guest id, permission or "")
    @objc var onGuestAction: ((String, String, String) -> Void)? {
        didSet { model.onGuestAction = onGuestAction }
    }
}

// MARK: - State

final class TVStreamMenuModel: ObservableObject {
    enum Page: Equatable {
        case main
        case settings(String)   // "settings" or "controls"
        case guests
    }

    struct Guest: Identifiable, Equatable {
        let id: String
        let name: String
        var permission: String
        var streaming: Bool
    }

    let gameName: String
    @Published private(set) var isOpen = false
    @Published var page: Page = .main
    @Published var confirmQuit = false
    @Published var statsVisible: Bool
    /// Edited here; the settings that reconnect wait for Apply
    @Published var edited = StreamSettings()
    private(set) var saved = StreamSettings()
    let options = StreamOptions.device()

    var onAction: ((String) -> Void)?
    var onOpenChanged: ((Bool) -> Void)?
    var onGuestAction: ((String, String, String) -> Void)?

    // Rubylight
    @Published var quickSuspend: StreamMenuItem?
    @Published private(set) var notice: String?
    @Published private(set) var guestsAvailable = false
    @Published private(set) var guestRequests: [Guest] = []
    @Published private(set) var guests: [Guest] = []
    private var seenRequests = Set<String>()
    private var noticeWork: DispatchWorkItem?

    static let guestPermissions = ["view", "controller", "controller-keyboard-mouse"]
    static func permissionName(_ permission: String) -> String {
        switch permission {
        case "view": return "View Only"
        case "controller-keyboard-mouse": return "Controller, Keyboard & Mouse"
        default: return "Controller"
        }
    }

    private var schema: SettingsSchema { .shared }

    init(gameName: String, statsVisible: Bool) {
        self.gameName = gameName
        self.statsVisible = statsVisible
    }

    func open() {
        guard !isOpen else { return }
        saved = TVStreamSettingsStore.load()
        edited = saved
        page = .main
        confirmQuit = false
        isOpen = true
        onOpenChanged?(true)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        onOpenChanged?(false)
    }

    func back() {
        if case .settings = page {
            edited = saved
            page = .main
        } else if page == .guests {
            page = .main
        } else if confirmQuit {
            confirmQuit = false
        } else {
            close()
        }
    }

    /// The menu's items (Core), with Rubylight's Guests and Quick Suspend when the PC offers them
    var items: [StreamMenuItem] {
        StreamMenu.items(StreamMenuContext(confirmQuit: confirmQuit, canChangeSettings: true, settingsLoaded: true,
                                           guestsAvailable: guestsAvailable, guestsWaiting: guestRequests.count,
                                           guestCount: guests.count, quickSuspend: quickSuspend,
                                           statsVisible: statsVisible))
    }

    func choose(_ id: String) {
        switch id {
        case "settings": page = .settings("settings")
        case "controls": page = .settings("controls")
        case "guests": page = .guests
        // Stays open: the game is suspended while the menu is up, and resumes as it closes
        case "quickSuspend": onAction?(id)
        case "askQuit": confirmQuit = true
        case "cancelQuit": confirmQuit = false
        case "resume":
            close()
        default:
            close()
            onAction?(id)
        }
    }

    // MARK: Rubylight

    func showNotice(_ text: String) {
        noticeWork?.cancel()
        notice = text
        let work = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    func loadGuests(_ info: [String: Any]) {
        func id(_ value: Any?) -> String? {
            if let n = value as? NSNumber { return n.stringValue }
            if let s = value as? String, !s.isEmpty { return s }
            return nil
        }
        let manage = (info["manage"] as? NSNumber)?.boolValue ?? false
        let waiting: [Guest] = (info["waiting"] as? [[String: Any]] ?? []).compactMap {
            guard let gid = id($0["id"]) else { return nil }
            return Guest(id: gid, name: $0["name"] as? String ?? "A device", permission: "", streaming: false)
        }
        let joined: [Guest] = (info["guests"] as? [[String: Any]] ?? []).compactMap {
            guard let gid = id($0["id"]) else { return nil }
            return Guest(id: gid, name: $0["name"] as? String ?? "A device",
                         permission: $0["permission"] as? String ?? "controller",
                         streaming: ($0["streaming"] as? NSNumber)?.boolValue ?? false)
        }
        if manage != guestsAvailable { guestsAvailable = manage }
        if waiting != guestRequests { guestRequests = waiting }
        if joined != guests { guests = joined }

        // Someone new asks to join: the menu opens on Guests so the player can answer
        let newRequests = Set(waiting.map(\.id)).subtracting(seenRequests)
        seenRequests.formUnion(waiting.map(\.id))
        if manage && !newRequests.isEmpty {
            if !isOpen { open() }
            confirmQuit = false
            page = .guests
        }
    }

    func guestAction(_ action: String, _ guest: Guest) {
        switch action {
        case "permission":
            guard let index = guests.firstIndex(where: { $0.id == guest.id }) else { return }
            let options = Self.guestPermissions
            let current = options.firstIndex(of: guests[index].permission) ?? 1
            let next = options[(current + 1) % options.count]
            guests[index].permission = next
            onGuestAction?("permission", guest.id, next)
        default:
            onGuestAction?(action, guest.id, "")
        }
    }

    // MARK: Settings pages

    func sections(_ page: String) -> [SettingsSchema.Section] { schema.sections(page: page) }
    func footer(_ page: String) -> String? { schema.page(page)?.footer }
    func title(_ page: String) -> String { schema.page(page)?.title ?? "" }

    func needsReconnect(_ page: String) -> Bool {
        sections(page).contains { $0.items.contains { schema.reconnects($0) && differs($0) } }
    }

    private func differs(_ key: SettingKey) -> Bool {
        switch key {
        case .resolution: return edited.width != saved.width || edited.height != saved.height
        case .framerate: return edited.framerate != saved.framerate
        case .bitrate: return edited.bitrate != saved.bitrate
        case .codec: return edited.codec != saved.codec
        case .hdr: return edited.hdr != saved.hdr
        case .framePacing: return edited.framePacing != saved.framePacing
        case .audioChannels: return edited.audioConfig != saved.audioConfig
        case .audioOnPC: return edited.audioOnPC != saved.audioOnPC
        case .optimizeGames: return edited.optimizeGames != saved.optimizeGames
        case .multiController: return edited.multiController != saved.multiController
        case .btMouse: return edited.btMouse != saved.btMouse
        default: return false
        }
    }

    /// Saved and applied now (they don't reconnect): Swap A/B and X/Y, Statistics Overlay
    func applyNow(_ change: (inout StreamSettings) -> Void) {
        change(&edited)
        change(&saved)
        TVStreamSettingsStore.save(saved)
        if statsVisible != saved.statsOverlay {
            onAction?("stats")
        }
        onAction?("controls")
    }

    func applyAndReconnect() {
        saved = edited
        TVStreamSettingsStore.save(saved)
        page = .main
        close()
        onAction?("reconnect")
    }

    var recommendedBitrate: Int {
        StreamOptions.recommendedBitrate(width: edited.width, height: edited.height, framerate: edited.framerate)
    }
}

// MARK: - Views

struct TVStreamMenuView: View {
    @ObservedObject var model: TVStreamMenuModel

    var body: some View {
        ZStack(alignment: .bottom) {
            if model.isOpen {
                // The game stays visible; darker towards the menu, for legibility
                LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.15), .clear],
                               startPoint: .bottom, endPoint: .top)
                    .ignoresSafeArea()
                    .transition(.opacity)
                if let notice = model.notice {
                    // Why the game wasn't suspended, at the top for a few seconds
                    Label(notice, systemImage: "exclamationmark.circle")
                        .font(.headline)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 20)
                        .modifier(TVPanelGlass(cornerRadius: 36))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 60)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                switch model.page {
                case .main:
                    TVStreamMenuBar(model: model)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                case .guests:
                    HStack {
                        Spacer()
                        TVGuestsPanel(model: model)
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                case .settings(let page):
                    HStack {
                        Spacer()
                        TVStreamSettingsPanel(model: model, page: page)
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: model.isOpen)
        .animation(.smooth(duration: 0.35), value: model.page)
        .animation(.smooth(duration: 0.25), value: model.confirmQuit)
        .animation(.smooth(duration: 0.3), value: model.notice)
    }
}

/// Rubylight's guests: requests to join (Let In, Deny), and who plays with you (what they can do, Kick, Block)
private struct TVGuestsPanel: View {
    @ObservedObject var model: TVStreamMenuModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Guests")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 20)
            List {
                if !model.guestRequests.isEmpty {
                    Section("Asking to Join") {
                        ForEach(model.guestRequests) { guest in
                            Label(guest.name, systemImage: "person.crop.circle.badge.questionmark")
                            Button { model.guestAction("approve", guest) } label: {
                                Label("Let In", systemImage: "checkmark.circle")
                            }
                            Button(role: .destructive) { model.guestAction("deny", guest) } label: {
                                Label("Deny", systemImage: "xmark.circle")
                            }
                        }
                    }
                }
                Section {
                    if model.guests.isEmpty {
                        Text("Nobody yet. Another device can join this game with Join.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.guests) { guest in
                        Label(guest.streaming ? guest.name : "\(guest.name) (Away)",
                              systemImage: guest.streaming ? "person.fill" : "person")
                        Button { model.guestAction("permission", guest) } label: {
                            LabeledContent("Can", value: TVStreamMenuModel.permissionName(guest.permission))
                        }
                        Button { model.guestAction("kick", guest) } label: {
                            Label("Kick", systemImage: "person.badge.minus")
                        }
                        Button(role: .destructive) { model.guestAction("revoke", guest) } label: {
                            Label("Block", systemImage: "hand.raised")
                        }
                    }
                } header: {
                    Text("Playing with You")
                } footer: {
                    Text("Guests see your screen and play with their own controller. Block keeps a device out until the game ends.")
                }
            }
            .listStyle(.grouped)
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
        .frame(width: 860)
        .frame(maxHeight: .infinity)
        .modifier(TVPanelGlass(cornerRadius: 44))
        .padding(.vertical, 50)
        .padding(.trailing, 60)
        .focusSection()
    }
}

/// The bar at the bottom, like the video player's info panel
private struct TVStreamMenuBar: View {
    @ObservedObject var model: TVStreamMenuModel
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.gameName)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                if model.confirmQuit {
                    Text("Quit the game on your PC? Anything not saved in the game is lost.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 22) {
                    ForEach(model.items) { item in
                        Button {
                            model.choose(item.id)
                        } label: {
                            Label(item.title, systemImage: item.symbol)
                        }
                        .tvButton()
                        .disabled(item.disabled)
                        .focused($focused, equals: item.id)
                    }
                }
                .padding(.vertical, 20)
                .padding(.horizontal, 6)
            }
            .scrollClipDisabled()
            // A new row from its start (Quit Game sits at the end: asking to quit kept that scroll, which put
            // Quit Game and Cancel to the left of the title)
            .id(model.confirmQuit)
        }
        .padding(.horizontal, 50)
        .padding(.top, 36)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(TVPanelGlass(cornerRadius: 44))
        .padding(.horizontal, 60)
        .padding(.bottom, 50)
        .focusSection()
        .defaultFocus($focused, model.confirmQuit ? "cancelQuit" : "resume")
        .onAppear { focused = "resume" }
        .onChange(of: model.confirmQuit) { _, asking in
            // Cancel first, so a stray press doesn't quit
            DispatchQueue.main.async { focused = asking ? "cancelQuit" : "askQuit" }
        }
    }
}

/// Stream Settings and Controls: the sections and options of the settings definition
private struct TVStreamSettingsPanel: View {
    @ObservedObject var model: TVStreamMenuModel
    let page: String

    private var schema: SettingsSchema { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.title(page))
                .font(.title3.weight(.bold))
                .padding(.horizontal, 20)
            List {
                ForEach(model.sections(page)) { section in
                    Section {
                        ForEach(section.items, id: \.self) { key in
                            row(key)
                        }
                    } header: {
                        if page == "settings" { Text(section.title) }
                    } footer: {
                        if let footer = section.footer { Text(footer) }
                    }
                }
                if let footer = model.footer(page) {
                    Section {
                    } footer: {
                        Text(footer)
                    }
                }
            }
            .listStyle(.grouped)
            if model.needsReconnect(page) {
                Button {
                    model.applyAndReconnect()
                } label: {
                    Label("Apply and Reconnect", systemImage: "arrow.triangle.2.circlepath")
                }
                .tvButton()
                .padding(.horizontal, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
        .frame(width: 860)
        .frame(maxHeight: .infinity)
        .modifier(TVPanelGlass(cornerRadius: 44))
        .padding(.vertical, 50)
        .padding(.trailing, 60)
        .focusSection()
        .animation(.smooth(duration: 0.25), value: model.needsReconnect(page))
    }

    @ViewBuilder private func row(_ key: SettingKey) -> some View {
        let title = schema.title(key)
        switch key {
        case .resolution:
            Picker(title, selection: Binding(
                get: { TVStreamSettingsStore.resolutionIndex(width: model.edited.width, height: model.edited.height) },
                set: { index in
                    let size = TVStreamSettingsStore.sizes[index] ?? (1920, 1080)
                    model.edited.width = size.width
                    model.edited.height = size.height
                    model.edited.bitrate = model.recommendedBitrate
                })) {
                ForEach(TVStreamSettingsStore.resolutions, id: \.value) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.menu)
        case .framerate:
            Picker(title, selection: Binding(
                get: { model.edited.framerate },
                set: { model.edited.framerate = $0; model.edited.bitrate = model.recommendedBitrate })) {
                ForEach(model.options.framerates, id: \.self) { Text(schema.label(.framerate, $0) ?? "\($0) FPS").tag($0) }
            }
            .pickerStyle(.menu)
        case .bitrate:
            Picker(title, selection: $model.edited.bitrate) {
                ForEach(StreamOptions.bitrates(recommended: model.recommendedBitrate,
                                               keeping: [model.saved.bitrate, model.edited.bitrate]), id: \.self) { kbps in
                    Text(kbps == model.recommendedBitrate
                         ? StreamOptions.bitrateLabel(kbps) + " (Recommended)" : StreamOptions.bitrateLabel(kbps))
                        .tag(kbps)
                }
            }
            .pickerStyle(.menu)
        case .codec:
            Picker(title, selection: Binding(
                get: { model.edited.codec },
                set: { codec in
                    model.edited.codec = codec
                    if !model.options.hdrAvailable(codec: codec) { model.edited.hdr = false }
                })) {
                ForEach(model.options.codecs, id: \.self) { Text(StreamOptions.codecName($0)).tag($0) }
            }
            .pickerStyle(.menu)
        case .hdr:
            Toggle(title, isOn: $model.edited.hdr)
                .disabled(!model.options.hdrAvailable(codec: model.edited.codec))
        case .framePacing:
            Toggle(title, isOn: $model.edited.framePacing)
        case .audioChannels:
            Picker(title, selection: $model.edited.audioConfig) {
                ForEach(StreamOptions.audioChannels, id: \.self) { Text(StreamOptions.audioName($0)).tag($0) }
            }
            .pickerStyle(.menu)
        case .audioOnPC:
            Toggle(title, isOn: $model.edited.audioOnPC)
        case .optimizeGames:
            Toggle(title, isOn: $model.edited.optimizeGames)
        case .statsOverlay:
            Toggle(title, isOn: Binding(get: { model.saved.statsOverlay },
                                        set: { on in model.applyNow { $0.statsOverlay = on } }))
        case .multiController:
            Toggle(title, isOn: $model.edited.multiController)
        case .swapABXY:
            Toggle(title, isOn: Binding(get: { model.saved.swapABXY },
                                        set: { on in model.applyNow { $0.swapABXY = on } }))
        case .btMouse:
            Toggle(title, isOn: $model.edited.btMouse)
        case .controllerLayout, .touchMode, .onScreenGamepad, .alwaysShowMenuButton:
            // Touch screen only (not offered on Apple TV)
            EmptyView()
        }
    }
}

/// Liquid Glass on tvOS 26, a dark material before
private struct TVPanelGlass: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(tvOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}
