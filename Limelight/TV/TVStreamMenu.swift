//
//  TVStreamMenu.swift
//  Starlight (Apple TV)
//
//  The menu over a stream on Apple TV, laid out like the Apple TV's Settings app: the game's name at the top
//  (a page's name once inside one) with what the focused row does under it, the list on the right, the left
//  side empty so the game shows. No background, only a soft blur while the game is suspended (Quick Suspend).
//  Opened with Back or Play/Pause on the Siri Remote, or by holding Start on a controller.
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

    /// Back on the remote: a page goes back one level, the first page closes the menu
    @objc func back() { model.back() }

    @objc func setStatsVisible(_ visible: Bool) { model.statsVisible = visible }

    // MARK: Rubylight (the same calls as the iPhone's menu, from the shared Rubylight code)

    /// The PC's guest list (GET /session/guests). A new request to join opens the menu on Guests.
    @objc func setGuests(_ info: [String: Any]) { model.loadGuests(info) }

    /// Quick Suspend: visible (Bool), enabled (Bool), title (String). Hidden when the game can't be suspended
    @objc func setQuickSuspend(_ info: [String: Any]) {
        model.quickSuspend = StreamMenu.quickSuspend(info)
        model.suspended = info["visible"] as? Bool == true && info["suspended"] as? Bool == true
    }

    /// A short message at the top of the open menu, for a few seconds (why the game wasn't suspended)
    @objc func showNotice(_ text: String) { model.showNotice(text) }

    /// ("approve" | "deny" | "kick" | "revoke" | "permission", guest id, permission or "")
    @objc var onGuestAction: ((String, String, String) -> Void)? {
        didSet { model.onGuestAction = onGuestAction }
    }
}

// MARK: - State

final class TVStreamMenuModel: ObservableObject {
    /// The pages, like the Settings app's: the first, Stream Settings or Controls (separate, as in Settings),
    /// and Guests. A setting's value changes with left and right on its row, without a page of its own
    enum Page: Hashable {
        case main
        case stream(String)   // "settings" or "controls"
        case guests
    }

    typealias Guest = StreamGuest

    let gameName: String
    @Published private(set) var isOpen = false
    /// The pages opened from the first one (empty: the first page)
    @Published private(set) var path: [Page] = []
    var page: Page { path.last ?? .main }
    /// The game is suspended on the PC (Quick Suspend): a soft blur behind the menu
    @Published var suspended = false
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
    private var requests = StreamGuestRequests()
    private var noticeWork: DispatchWorkItem?

    static func permissionName(_ permission: String) -> String { StreamGuests.permissionName(permission) }

    private var schema: SettingsSchema { .shared }

    init(gameName: String, statsVisible: Bool) {
        self.gameName = gameName
        self.statsVisible = statsVisible
    }

    func open() {
        guard !isOpen else { return }
        saved = TVStreamSettingsStore.load()
        edited = saved
        path = []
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
        if confirmQuit {
            confirmQuit = false
        } else if let last = path.popLast() {
            // Leaving Stream Settings without Apply and Reconnect drops the changes, as before
            if case .stream = last { edited = saved }
        } else {
            close()
        }
    }

    func push(_ page: Page) { path.append(page) }

    /// The first page's rows: the menu's items (Stream Settings and Controls separate, as in Settings)
    var mainItems: [StreamMenuItem] { items }

    /// The menu's items (Core), with Rubylight's Guests and Quick Suspend when the PC offers them
    var items: [StreamMenuItem] {
        StreamMenu.items(StreamMenuContext(confirmQuit: confirmQuit, canChangeSettings: true, settingsLoaded: true,
                                           guestsAvailable: guestsAvailable, guestsWaiting: guestRequests.count,
                                           guestCount: guests.count, quickSuspend: quickSuspend,
                                           statsVisible: statsVisible))
    }

    func choose(_ id: String) {
        switch id {
        case "settings": push(.stream("settings"))
        case "controls": push(.stream("controls"))
        case "guests": push(.guests)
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
        let list = StreamGuests(info)
        if list.manage != guestsAvailable { guestsAvailable = list.manage }
        if list.waiting != guestRequests { guestRequests = list.waiting }
        if list.joined != guests { guests = list.joined }

        // Someone new asks to join: the menu opens on Guests so the player can answer
        if requests.arrived(list) {
            if !isOpen { open() }
            confirmQuit = false
            if page != .guests { path = [.guests] }
        }
    }

    func guestAction(_ action: String, _ guest: Guest) {
        switch action {
        case "permission":
            guard let index = guests.firstIndex(where: { $0.id == guest.id }) else { return }
            let next = StreamGuests.permission(guests[index].permission, moved: 1)
            guests[index].permission = next
            onGuestAction?("permission", guest.id, next)
        default:
            onGuestAction?(action, guest.id, "")
        }
    }

    // MARK: Settings pages

    /// A page's sections: Video, Audio and Host for Stream Settings; Controls for Controls
    func sections(_ page: String) -> [SettingsSchema.Section] { schema.sections(page: page) }

    func needsReconnect(_ page: String) -> Bool {
        sections(page).contains { $0.items.contains { schema.reconnects($0) && differs($0) } }
    }

    /// The title at the top: the game, or the page's name
    var title: String {
        switch page {
        case .main: return gameName
        case .stream(let page): return schema.page(page)?.title ?? "Stream Settings"
        case .guests: return "Guests"
        }
    }

    /// What the focused row does, under the title
    func subtitle(focused id: String?) -> String {
        if confirmQuit { return "Quit the game on your PC? Anything not saved in the game is lost." }
        switch id {
        case "resume": return "Go back to the game."
        case "keyboard": return "Type on the PC with the on-screen keyboard."
        case "quickSuspend": return suspended ? "The game is paused on the PC. Press to resume it here, without leaving the menu."
                                              : "Pause the game on the PC while this menu is open."
        case "settings": return "Resolution, frame rate, bitrate, video and audio for this stream."
        case "controls": return "Controllers, buttons and mouse."
        case "guests": return "Who's asking to join, and who plays with you."
        case "stats": return statsVisible ? "Hide the statistics at the top of the screen."
                                          : "Show latency, frame rate and network drops at the top of the screen."
        case "disconnect": return "Leave the stream. The game keeps running on the PC."
        case "askQuit": return "Close the game on the PC."
        case "apply": return "Some changes need the stream to reconnect."
        default:
            if let id, let key = SettingKey(rawValue: id) {
                let change = choices(key).isEmpty ? "Press to turn on or off." : "Swipe left or right to change."
                return change + (schema.reconnects(key) ? " Takes effect when the stream reconnects." : " Takes effect now.")
            }
            return ""
        }
    }

    // MARK: Choices (a setting's own page, as in Settings)

    func choices(_ key: SettingKey) -> [(value: Int, title: String)] {
        switch key {
        case .resolution:
            return TVStreamSettingsStore.resolutions.map { ($0.value, $0.title) }
        case .framerate:
            return options.framerates.map { ($0, schema.label(.framerate, $0) ?? "\($0) FPS") }
        case .bitrate:
            return StreamOptions.bitrates(recommended: recommendedBitrate, keeping: [saved.bitrate, edited.bitrate]).map {
                ($0, $0 == recommendedBitrate ? StreamOptions.bitrateLabel($0) + " (Recommended)" : StreamOptions.bitrateLabel($0))
            }
        case .codec:
            return options.codecs.map { ($0, StreamOptions.codecName($0)) }
        case .audioChannels:
            return StreamOptions.audioChannels.map { ($0, StreamOptions.audioName($0)) }
        default:
            return []
        }
    }

    func value(_ key: SettingKey) -> Int {
        switch key {
        case .resolution: return TVStreamSettingsStore.resolutionIndex(width: edited.width, height: edited.height)
        case .framerate: return edited.framerate
        case .bitrate: return edited.bitrate
        case .codec: return edited.codec
        case .audioChannels: return edited.audioConfig
        default: return 0
        }
    }

    func valueName(_ key: SettingKey) -> String {
        choices(key).first { $0.value == value(key) }?.title.replacingOccurrences(of: " (Recommended)", with: "") ?? ""
    }

    func choose(_ key: SettingKey, _ value: Int) {
        switch key {
        case .resolution:
            let size = TVStreamSettingsStore.sizes[value] ?? (1920, 1080)
            edited.width = size.width
            edited.height = size.height
            edited.bitrate = recommendedBitrate
        case .framerate:
            edited.framerate = value
            edited.bitrate = recommendedBitrate
        case .bitrate: edited.bitrate = value
        case .codec:
            edited.codec = value
            if !options.hdrAvailable(codec: value) { edited.hdr = false }
        case .audioChannels: edited.audioConfig = value
        default: break
        }
    }

    /// Left (-1) or right (+1) on a setting's row: the previous or next value (stops at the ends); an On/Off
    /// setting turns on with right and off with left
    func step(_ key: SettingKey, by delta: Int) {
        let list = choices(key)
        if list.isEmpty {
            if isOn(key) != (delta > 0) { toggle(key) }
            return
        }
        guard let index = list.firstIndex(where: { $0.value == value(key) }) else {
            if let first = list.first { choose(key, first.value) }
            return
        }
        let next = min(max(index + delta, 0), list.count - 1)
        if next != index { choose(key, list[next].value) }
    }

    /// On/Off settings: changed in place; Swap A/B and X/Y and Statistics apply now, the rest wait for Apply
    func isOn(_ key: SettingKey) -> Bool {
        switch key {
        case .hdr: return edited.hdr
        case .framePacing: return edited.framePacing
        case .audioOnPC: return edited.audioOnPC
        case .optimizeGames: return edited.optimizeGames
        case .statsOverlay: return saved.statsOverlay
        case .multiController: return edited.multiController
        case .swapABXY: return saved.swapABXY
        case .btMouse: return edited.btMouse
        default: return false
        }
    }

    func toggle(_ key: SettingKey) {
        switch key {
        case .hdr: if options.hdrAvailable(codec: edited.codec) { edited.hdr.toggle() }
        case .framePacing: edited.framePacing.toggle()
        case .audioOnPC: edited.audioOnPC.toggle()
        case .optimizeGames: edited.optimizeGames.toggle()
        case .statsOverlay: let on = !saved.statsOverlay; applyNow { $0.statsOverlay = on }
        case .multiController: edited.multiController.toggle()
        case .swapABXY: let on = !saved.swapABXY; applyNow { $0.swapABXY = on }
        case .btMouse: edited.btMouse.toggle()
        default: break
        }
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
        path = []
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
        ZStack {
            if model.isOpen {
                // No background: the game shows. A soft blur only while it's suspended on the PC
                if model.suspended {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
                TVStreamMenuPages(model: model)
                    .transition(.opacity)
            }
            if let notice = model.notice {
                // Why the game wasn't suspended, at the bottom for a few seconds
                Label(notice, systemImage: "exclamationmark.circle")
                    .font(.headline)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 20)
                    .modifier(TVPanelGlass(cornerRadius: 36))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 60)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 0.3), value: model.isOpen)
        .animation(.smooth(duration: 0.4), value: model.suspended)
        .animation(.smooth(duration: 0.3), value: model.notice)
    }
}

/// The Settings app's layout: title and subtitle at the top, the left side empty, the list on the right
private struct TVStreamMenuPages: View {
    @ObservedObject var model: TVStreamMenuModel
    @FocusState private var focused: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text(model.title)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                Text(model.subtitle(focused: focused))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 70, alignment: .top)
            }
            // Legible over a bright game without a background
            .shadow(color: .black.opacity(0.6), radius: 12)
            .padding(.top, 50)
            .padding(.horizontal, 200)
            .animation(.easeInOut(duration: 0.2), value: model.title)

            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: 640)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        switch model.page {
                        case .main: mainRows
                        case .stream(let page): streamRows(page)
                        case .guests: guestRows
                        }
                    }
                    .padding(.vertical, 20)
                }
                // The focused row grows and lifts: nothing of it is cut at the sides
                .scrollClipDisabled()
                .frame(width: 1060)
                .id(model.page)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
            .frame(maxHeight: .infinity)
        }
        .animation(.smooth(duration: 0.3), value: model.page)
        .defaultFocus($focused, firstFocus)
        .onAppear { focused = firstFocus }
        .onChange(of: model.page) { _, _ in DispatchQueue.main.async { focused = firstFocus } }
        .onChange(of: model.confirmQuit) { _, asking in
            // Cancel first, so a stray press doesn't quit
            DispatchQueue.main.async { focused = asking ? "cancelQuit" : "askQuit" }
        }
    }

    /// Where the focus goes on each page: Back to Game, the first setting, the chosen value
    private var firstFocus: String? {
        switch model.page {
        case .main: return model.confirmQuit ? "cancelQuit" : "resume"
        case .stream(let page): return model.sections(page).first?.items.first?.rawValue
        case .guests: return nil
        }
    }

    // MARK: Pages

    @ViewBuilder private var mainRows: some View {
        TVMenuSection {
            ForEach(model.mainItems) { item in
                Button(role: item.destructive ? .destructive : nil) {
                    model.choose(item.id)
                } label: {
                    HStack {
                        Label(item.title, systemImage: item.symbol)
                            .foregroundStyle(item.destructive ? Color.red : Color.primary)
                        Spacer()
                        if item.id == "settings" || item.id == "guests" {
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(item.disabled)
                .focused($focused, equals: item.id)
                .buttonStyle(TVMenuRowStyle())
            }
        }
    }

    @ViewBuilder private func streamRows(_ page: String) -> some View {
        if model.needsReconnect(page) {
            TVMenuSection {
                Button {
                    model.applyAndReconnect()
                } label: {
                    Label("Apply and Reconnect", systemImage: "arrow.triangle.2.circlepath")
                }
                .focused($focused, equals: "apply")
                .buttonStyle(TVMenuRowStyle())
            }
        }
        ForEach(model.sections(page)) { section in
            TVMenuSection {
                ForEach(section.items.filter { !Self.touchOnly.contains($0) }, id: \.self) { key in
                    settingRow(key)
                }
            } header: {
                if page == "settings" { Text(section.title) }
            } footer: {
                if let footer = section.footer { Text(footer) }
            }
        }
    }

    /// Touch screen only (not on Apple TV)
    private static let touchOnly: Set<SettingKey> = [.controllerLayout, .touchMode, .onScreenGamepad, .alwaysShowMenuButton]

    /// A setting changes in place: left and right go through its values (‹ value ›), Select moves on (or turns
    /// an On/Off setting on or off)
    @ViewBuilder private func settingRow(_ key: SettingKey) -> some View {
        let title = SettingsSchema.shared.title(key)
        let hasChoices = !model.choices(key).isEmpty
        let isFocused = focused == key.rawValue
        Button {
            if hasChoices {
                let list = model.choices(key)
                let index = list.firstIndex { $0.value == model.value(key) } ?? 0
                model.choose(key, list[(index + 1) % list.count].value)
            } else {
                model.toggle(key)
            }
        } label: {
            HStack(spacing: 14) {
                Text(title)
                Spacer()
                if hasChoices {
                    Image(systemName: "chevron.left")
                        .font(.callout.weight(.semibold))
                        .opacity(isFocused ? 0.8 : 0)
                    Text(model.valueName(key))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.callout.weight(.semibold))
                        .opacity(isFocused ? 0.8 : 0)
                } else {
                    Text(model.isOn(key) ? "On" : "Off")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(key == .hdr && !model.options.hdrAvailable(codec: model.edited.codec))
        .focused($focused, equals: key.rawValue)
        .onMoveCommand { direction in
            switch direction {
            case .left: model.step(key, by: -1)
            case .right: model.step(key, by: 1)
            default: break
            }
        }
        .buttonStyle(TVMenuRowStyle())
    }

    /// Rubylight's guests: requests to join (Let In, Deny), and who plays with you (what they can do, Kick, Block)
    @ViewBuilder private var guestRows: some View {
        if !model.guestRequests.isEmpty {
            TVMenuSection(title: "Asking to Join") {
                ForEach(model.guestRequests) { guest in
                    Label(guest.name, systemImage: "person.crop.circle.badge.questionmark")
                        .modifier(TVMenuStaticRow())
                    Button { model.guestAction("approve", guest) } label: {
                        Label("Let In", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(TVMenuRowStyle())
                    Button(role: .destructive) { model.guestAction("deny", guest) } label: {
                        Label("Deny", systemImage: "xmark.circle")
                    }
                    .buttonStyle(TVMenuRowStyle())
                }
            }
        }
        TVMenuSection {
            if model.guests.isEmpty {
                Text("Nobody yet. Another device can join this game with Join.")
                    .foregroundStyle(.secondary)
                    .modifier(TVMenuStaticRow())
            }
            ForEach(model.guests) { guest in
                Label(guest.streaming ? guest.name : "\(guest.name) (Away)",
                      systemImage: guest.streaming ? "person.fill" : "person")
                    .modifier(TVMenuStaticRow())
                Button { model.guestAction("permission", guest) } label: {
                    TVValueRow(title: "Can", value: TVStreamMenuModel.permissionName(guest.permission))
                }
                .buttonStyle(TVMenuRowStyle())
                Button { model.guestAction("kick", guest) } label: {
                    Label("Kick", systemImage: "person.badge.minus")
                }
                .buttonStyle(TVMenuRowStyle())
                Button(role: .destructive) { model.guestAction("revoke", guest) } label: {
                    Label("Block", systemImage: "hand.raised")
                }
                .buttonStyle(TVMenuRowStyle())
            }
        } header: {
            Text("Playing with You")
        } footer: {
            Text("Guests see your screen and play with their own controller. Block keeps a device out until the game ends.")
        }
    }
}

/// A section of the menu, as in Settings: a small header, the rows, and a note under them
private struct TVMenuSection<Content: View, Header: View, Footer: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @ViewBuilder var header: Header
    @ViewBuilder var footer: Footer

    init(title: String? = nil, @ViewBuilder content: () -> Content,
         @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let title { Text(title) }
                header
            }
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 28)
            VStack(spacing: 10) { content }
            footer
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 28)
        }
        .shadow(color: .black.opacity(0.5), radius: 10)
        .padding(.bottom, 34)
    }
}

extension TVMenuSection where Header == EmptyView, Footer == EmptyView {
    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, content: content, header: { EmptyView() }, footer: { EmptyView() })
    }
}

/// A row as in the Apple TV's Settings: a solid dark platter that turns white and lifts when focused, with the
/// whole shape drawn by the row itself (nothing for the system's focus effect to cut)
private struct TVMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    struct Row: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 29, weight: .medium))
                .foregroundStyle(focused ? Color.black : Color.white)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(focused ? AnyShapeStyle(Color.white) : AnyShapeStyle(.regularMaterial))
                        .environment(\.colorScheme, .dark)
                )
                .scaleEffect(focused ? (configuration.isPressed ? 1.0 : 1.04) : 1)
                .shadow(color: .black.opacity(focused ? 0.35 : 0), radius: 20, y: 12)
                .opacity(enabled ? 1 : 0.45)
                .animation(.easeOut(duration: 0.18), value: focused)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

/// A row that isn't a button (a guest's name, a note), on the same platter
private struct TVMenuStaticRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 29, weight: .medium))
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
                .environment(\.colorScheme, .dark))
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
