//
//  StarlightStreamMenu.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security

// MARK: - Stream menu (shown over a running stream)

/// Liquid Glass menu over a running stream. It lives for the whole stream: closed, it is a small
/// Opened from the ••• in the middle of the on-screen controller, by a long press at the top centre of the
/// screen, or by holding Start on a controller. The press and the hold stretch a ••• glass button at the
/// top centre, which morphs into the menu panel (and back into the button when closed).
/// While it's open the game is slightly blurred behind it. Works by touch and with the D-pad / left stick and the face buttons.
@objc(StarlightStreamMenu)
final class StarlightStreamMenu: NSObject, RubylightMenu {
    private let state: StreamMenuState
    private lazy var host = StreamMenuHostController(state: state)

    /// "resume", "keyboard", "pip", "display", "stats", "disconnect", "quit"
    @objc var onAction: ((String) -> Void)? {
        didSet { state.onAction = onAction }
    }

    /// Full-screen and transparent: touches outside the button (closed) reach the game
    @objc var viewController: UIViewController { host }

    @objc var isOpen: Bool { state.isOpen }

    @objc func open() { state.open() }

    @objc func close() { state.close() }

    /// Called when the menu opens (true) or closes (false), however that happened
    @objc var onOpenChanged: ((Bool) -> Void)? {
        didSet { state.onOpenChanged = onOpenChanged }
    }

    /// Shows the ••• button for a few seconds
    @objc func flashButton() { state.flashButton(seconds: 4) }

    /// With the on-screen controller: the ••• ball stays shown, in its usual place at the top centre (the
    /// controller's centre row is laid out around it); the menu opens from it and closes back into it.
    /// The point is where the controller expects it (only used to know it's on screen).
    @objc(pinButtonAt:) func pinButton(at point: CGPoint) { state.pin(at: point) }

    /// Without it: the ball only shows while the top centre is held (or Start), and after the menu closes
    @objc func unpinButton() { state.unpin() }

    /// The left-edge swipe, from UIKit: horizontal translation while the finger moves
    @objc func dragChanged(_ translation: CGFloat) { state.dragChanged(translation) }

    /// End of the swipe: translation, and where it would have ended given its speed
    @objc func dragEnded(_ translation: CGFloat, predicted: CGFloat) { state.dragEnded(translation, predicted: predicted) }

    /// Holding Start on the controller pulls the button open like a finger would (0…1 of the hold)
    @objc func holdProgress(_ progress: CGFloat) { state.holdProgress(progress) }

    @objc func holdCancelled() { state.dragEnded(0, predicted: 0) }

    @objc init(gameName: String, statsVisible: Bool) {
        state = StreamMenuState(gameName: gameName, statsVisible: statsVisible)
        super.init()
    }

    @objc func setStatsVisible(_ visible: Bool) {
        state.statsVisible = visible
    }

    /// Shows "Picture in Picture" (Settings › Picture in Picture on, and supported)
    @objc func setPictureInPictureAvailable(_ available: Bool) {
        state.pipAvailable = available
    }

    /// With a TV connected: 1 = mirroring (offer the TV as a second screen), 2 = stream on the TV (offer mirroring), 0 = no TV
    @objc func setDisplayOption(_ option: Int) {
        state.displayOption = option
    }

    /// Controller input: "up", "down", "left", "right", "select", "back"
    @objc func navigate(_ action: String) {
        state.navigate(action)
    }

    /// Stream Settings as MainFrameViewController's dictionary (same keys as StreamSettingsView)
    @objc func setStreamSettings(_ settings: [String: Any]) {
        state.loadSettings(settings)
    }

    /// Changed settings (the full dictionary to save) and whether the stream must reconnect to use them
    @objc var onSettings: (([String: Any], Bool) -> Void)? {
        didSet { state.onSettings = onSettings }
    }

    /// Rubylight: the PC's guest list (GET /session/guests). A new request to join opens the menu on Guests.
    @objc func setGuests(_ info: [String: Any]) {
        state.loadGuests(info)
    }

    /// Guest actions: ("approve" | "deny" | "kick" | "revoke" | "permission", guest id, permission or "")
    /// Rubylight's Quick Suspend: visible (Bool), enabled (Bool), title (String). Hidden when the game can't be suspended
    @objc func setQuickSuspend(_ info: [String: Any]) {
        state.setQuickSuspend(info)
    }

    /// Controller Layout changed by itself (a controller of another type connected)
    @objc func setControllerLayout(_ layout: Int) {
        state.setControls { $0.onscreenControls = layout }
    }

    /// On-Screen Gamepad turned on or off by itself (something connected or disconnected)
    @objc func setOnScreenGamepad(_ on: Bool) {
        state.setControls { $0.onScreenGamepad = on }
    }

    /// A short message in a glass card at the bottom of the open menu, for a few seconds
    @objc func showNotice(_ text: String) {
        state.showNotice(text)
    }

    @objc var onGuestAction: ((String, String, String) -> Void)? {
        didSet { state.onGuestAction = onGuestAction }
    }
}

final class StreamMenuState: ObservableObject {
    /// The items and their rules are shared with every platform (Core/Stream/StreamMenu.swift)
    typealias Item = StreamMenuItem

    enum Page { case main, settings, controls, guests }

    /// Changing these needs the stream to reconnect
    struct VideoValues: Equatable {
        var width = 1920
        var height = 1080
        var framerate = 60
        var bitrate = 20000
        var codec = 0
        var hdr = false
        var framePacing = false
        var multiController = true
        /// Audio channels: 2 Stereo, 6 5.1 Surround, 8 7.1 Surround
        var audioConfig = 2
        var audioOnPC = false
        var optimizeGames = true
        var btMouse = false
    }

    /// These apply right away
    struct ControlValues: Equatable {
        /// Controller Layout: 1 Xbox, 2 DualSense, 3 Nintendo Switch
        var onscreenControls = 1
        var onScreenGamepad = true
        var absoluteTouch = false
        var swapABXY = false
        var alwaysShowButton = false
    }

    struct Resolution: Equatable {
        let label: String
        let width: Int
        let height: Int
    }

    let gameName: String
    @Published var page: Page = .main
    @Published var video = VideoValues()
    @Published var controls = ControlValues()
    private var gamepadEdited = false
    /// The video settings as saved: the edits are only saved by Apply & Reconnect
    var savedVideo = VideoValues()
    var resolutions: [Resolution] = []
    /// What this screen and device support (frame rate, codecs, HDR): the same rules as Settings
    var options = StreamOptions()
    /// The settings as last read: what the menu doesn't edit itself is saved back as it was
    private var others = StreamSettings()
    var onSettings: (([String: Any], Bool) -> Void)?
    @Published var statsVisible: Bool
    @Published var pipAvailable = false
    @Published var displayOption = 0
    @Published var confirmQuit = false
    @Published var focus = 0
    var onAction: ((String) -> Void)?

    // MARK: Guests (Rubylight)

    struct Guest: Identifiable, Equatable {
        let id: String
        let name: String
        var permission: String
        var waiting: Bool
        var streaming: Bool
    }

    /// The PC offers guests and this device may manage them (it plays the game)
    @Published private(set) var guestsAvailable = false
    /// Quick Suspend button (Rubylight with it on): nil when it doesn't show
    @Published private(set) var quickSuspend: Item?
    /// Short message in a glass card (why the game wasn't suspended)
    @Published private(set) var notice: String?
    private var noticeWork: DispatchWorkItem?

    func showNotice(_ text: String) {
        noticeWork?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { notice = text }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.3)) { self?.notice = nil }
        }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    func setQuickSuspend(_ info: [String: Any]) {
        guard let item = StreamMenu.quickSuspend(info) else {
            if quickSuspend != nil { quickSuspend = nil }
            return
        }
        if item != quickSuspend {
            withAnimation(.easeInOut(duration: 0.2)) { quickSuspend = item }
        }
    }
    @Published private(set) var guestRequests: [Guest] = []
    @Published private(set) var guests: [Guest] = []
    private var seenRequests = Set<String>()
    var onGuestAction: ((String, String, String) -> Void)?

    static let guestPermissions = ["view", "controller", "controller-keyboard-mouse"]
    static func permissionName(_ permission: String) -> String {
        switch permission {
        case "view": return "View Only"
        case "controller-keyboard-mouse": return "Controller, Keyboard & Mouse"
        default: return "Controller"
        }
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
            return Guest(id: gid, name: $0["name"] as? String ?? "A device", permission: "", waiting: true, streaming: false)
        }
        let joined: [Guest] = (info["guests"] as? [[String: Any]] ?? []).compactMap {
            guard let gid = id($0["id"]) else { return nil }
            return Guest(id: gid, name: $0["name"] as? String ?? "A device",
                         permission: $0["permission"] as? String ?? "controller",
                         waiting: false, streaming: ($0["streaming"] as? NSNumber)?.boolValue ?? false)
        }
        let available = manage
        if available != guestsAvailable { guestsAvailable = available }
        if waiting != guestRequests { withAnimation(Self.pageSpring) { guestRequests = waiting } }
        if joined != guests { withAnimation(Self.pageSpring) { guests = joined } }

        // Someone new asks to join: bring up Guests so the player can answer (by touch or controller)
        let newRequests = Set(waiting.map(\.id)).subtracting(seenRequests)
        seenRequests.formUnion(waiting.map(\.id))
        if manage && !newRequests.isEmpty {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            if isOpen {
                if page != .guests { go(to: .guests, forward: true, focus: 0) }
            } else {
                open()
                page = .guests
                focus = 0
            }
        }
    }

    /// Focus order on the Guests page: Let in / Deny for each request, then each guest's permission, Kick and Block
    var guestFocusIDs: [String] {
        guestRequests.flatMap { ["approve:\($0.id)", "deny:\($0.id)"] }
            + guests.flatMap { ["perm:\($0.id)", "kick:\($0.id)", "block:\($0.id)"] }
    }

    func guestAction(_ focusID: String, delta: Int = 1) {
        let parts = focusID.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        let (kind, gid) = (parts[0], parts[1])
        switch kind {
        case "approve": onGuestAction?("approve", gid, "")
        case "deny": onGuestAction?("deny", gid, "")
        case "kick": onGuestAction?("kick", gid, "")
        case "block": onGuestAction?("revoke", gid, "")
        case "perm":
            guard let index = guests.firstIndex(where: { $0.id == gid }) else { return }
            let options = Self.guestPermissions
            let current = options.firstIndex(of: guests[index].permission) ?? 1
            let next = options[(current + delta + options.count) % options.count]
            guests[index].permission = next
            onGuestAction?("permission", gid, next)
        default: break
        }
    }

    func leaveGuests() {
        go(to: .main, forward: false, focus: mainFocusIDs.firstIndex(of: "guests") ?? 0)
    }

    private func navigateGuests(_ action: String) {
        let ids = guestFocusIDs
        let count = ids.count
        if action == "back" { leaveGuests(); return }
        guard count > 0 else { return }
        focus = min(focus, count - 1)
        let id = ids[focus]
        switch action {
        case "up": focus = (focus - 1 + count) % count
        case "down": focus = (focus + 1) % count
        case "left":
            if id.hasPrefix("perm:") { guestAction(id, delta: -1) } else if focus > 0 { focus -= 1 }
        case "right":
            if id.hasPrefix("perm:") { guestAction(id, delta: 1) } else if focus < count - 1 { focus += 1 }
        case "select": guestAction(id)
        default: break
        }
    }

    // MARK: Page navigation

    /// Entering a section pushes from the right; going back pops to the right
    @Published private(set) var pageForward = true
    static let pageSpring = Animation.spring(response: 0.38, dampingFraction: 0.86)

    /// The direction is set first (so the outgoing page also slides the right way), then the page changes
    private func go(to newPage: Page, forward: Bool, focus newFocus: Int) {
        pageForward = forward
        DispatchQueue.main.async {
            withAnimation(Self.pageSpring) {
                self.page = newPage
                self.focus = newFocus
            }
        }
    }

    // MARK: Open / close and the ••• button

    @Published private(set) var isOpen = false
    @Published private(set) var buttonVisible = false
    /// Where the ball stays while the on-screen controller is shown
    @Published private(set) var pinnedCenter: CGPoint?
    /// Room the StreamHUD takes at the top while it shows: the ••• moves down by it (0 without the HUD)
    @Published private(set) var topInset: CGFloat = 0
    private var hudInsetObserver: NSObjectProtocol?
    /// How far the button is being pulled (points: by a long press, holding Start, or dragging the button)
    @Published private(set) var drag: CGFloat = 0
    private var hideWork: DispatchWorkItem?
    private var passedThreshold = false
    var onOpenChanged: ((Bool) -> Void)?
    /// Pull this far (or flick) to open
    static let openDistance: CGFloat = 70
    private static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)

    func open() {
        hideWork?.cancel()
        let wasOpen = isOpen
        // Each opening starts on the main page
        page = .main
        confirmQuit = false
        focus = 0
        passedThreshold = false
        withAnimation(Self.spring) {
            isOpen = true
            drag = 0
        }
        if !wasOpen { onOpenChanged?(true) }
    }

    func close() {
        guard isOpen else { return }
        // The panel shrinks back into the button, which then fades away
        withAnimation(Self.spring) {
            isOpen = false
            buttonVisible = true
        }
        onOpenChanged?(false)
        scheduleHide(after: 1.2)
    }

    func flashButton(seconds: Double) {
        guard !isOpen else { return }
        withAnimation(.easeOut(duration: 0.3)) { buttonVisible = true }
        scheduleHide(after: seconds)
    }

    func dragChanged(_ translation: CGFloat) {
        guard !isOpen else { return }
        hideWork?.cancel()
        if !buttonVisible {
            withAnimation(.easeOut(duration: 0.15)) { buttonVisible = true }
        }
        drag = max(0, translation)
        let passed = drag >= Self.openDistance
        if passed && !passedThreshold {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        passedThreshold = passed
    }

    func holdProgress(_ progress: CGFloat) {
        guard !isOpen else { return }
        // Ease out, so it feels pulled; stops just short of the open distance (the hold opens it at 1 s)
        let p = min(max(progress, 0), 1)
        let eased = 1 - pow(1 - p, 2)
        hideWork?.cancel()
        if !buttonVisible {
            withAnimation(.easeOut(duration: 0.15)) { buttonVisible = true }
        }
        drag = eased * (Self.openDistance - 1)
    }

    func dragEnded(_ translation: CGFloat, predicted: CGFloat) {
        guard !isOpen else { return }
        if translation >= Self.openDistance || predicted >= Self.openDistance * 2.5 {
            open()
        } else {
            passedThreshold = false
            withAnimation(Self.spring) { drag = 0 }
            scheduleHide(after: 2)
        }
    }

    func pin(at point: CGPoint) {
        hideWork?.cancel()
        pinnedCenter = point
        if !isOpen && !buttonVisible {
            withAnimation(.easeOut(duration: 0.25)) { buttonVisible = true }
        }
    }

    func unpin() {
        guard pinnedCenter != nil else { return }
        pinnedCenter = nil
        if !isOpen && drag == 0 && !Self.alwaysShowButton {
            withAnimation(.easeOut(duration: 0.25)) { buttonVisible = false }
        }
    }

    /// Settings › Controls › Always Show Menu Button
    static var alwaysShowButton: Bool { UserDefaults.standard.bool(forKey: "StarlightAlwaysShowMenuButton") }

    private func scheduleHide(after seconds: Double) {
        hideWork?.cancel()
        // Pinned on the on-screen controller, or always shown: it stays
        guard pinnedCenter == nil, !Self.alwaysShowButton else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isOpen, self.drag == 0, self.pinnedCenter == nil else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.buttonVisible = false }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    deinit {
        if let observer = hudInsetObserver { NotificationCenter.default.removeObserver(observer) }
    }

    init(gameName: String, statsVisible: Bool) {
        self.gameName = gameName
        self.statsVisible = statsVisible
        buttonVisible = Self.alwaysShowButton
        hudInsetObserver = NotificationCenter.default.addObserver(forName: Notification.Name("StarlightStreamHUDInsetChanged"),
                                                                  object: nil, queue: .main) { [weak self] note in
            let inset = (note.userInfo?["inset"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            withAnimation(.easeInOut(duration: 0.25)) { self?.topInset = inset }
        }
    }

    var items: [Item] {
        StreamMenu.items(StreamMenuContext(
            confirmQuit: confirmQuit, canChangeSettings: !resolutions.isEmpty, settingsLoaded: settingsLoaded,
            guestsAvailable: guestsAvailable, guestsWaiting: guestRequests.count, guestCount: guests.count,
            quickSuspend: quickSuspend, pipAvailable: pipAvailable, displayOption: displayOption,
            statsVisible: statsVisible))
    }

    /// The Controls page shows once the stream's settings are known
    @Published private(set) var settingsLoaded = false

    /// Focus order on the main page
    var mainFocusIDs: [String] { items.map(\.id) }

    func activate(_ id: String) {
        switch id {
        case "settings":
            video = savedVideo
            go(to: .settings, forward: true, focus: 0)
        case "controls":
            go(to: .controls, forward: true, focus: 0)
        case "guests":
            go(to: .guests, forward: true, focus: 0)
        case "askQuit":
            withAnimation(Self.pageSpring) {
                confirmQuit = true
                focus = 1   // Cancel first, so a stray press doesn't quit
            }
        case "quickSuspend" where quickSuspend?.disabled ?? true:
            // Greyed: nothing to do (the reason is under it)
            break
        case "cancelQuit":
            withAnimation(Self.pageSpring) {
                confirmQuit = false
                focus = mainFocusIDs.firstIndex(of: "askQuit") ?? 0
            }
        default:
            onAction?(id)
        }
    }

    func navigate(_ action: String) {
        if page == .settings {
            navigateSettings(action)
            return
        }
        if page == .controls {
            navigateControls(action)
            return
        }
        if page == .guests {
            navigateGuests(action)
            return
        }
        let ids = mainFocusIDs
        let count = ids.count
        guard count > 0 else { return }
        focus = min(focus, count - 1)
        let id = ids[focus]
        switch action {
        case "up": focus = (focus - 1 + count) % count
        case "down": focus = (focus + 1) % count
        case "select": activate(id)
        case "back":
            if confirmQuit { activate("cancelQuit") } else { onAction?("resume") }
        default: break
        }
    }

    // MARK: Stream Settings page

    struct SettingRow: Identifiable {
        let id: String
        let title: String
        let value: String
        var isToggle = false
        var isOn = false
        /// A line under the title (the recommended bitrate)
        var detail: String? = nil
        /// Greyed out and can't be changed (HDR with H.264, or on a device that can't show it)
        var disabled = false
    }

    var videoChanged: Bool { video != savedVideo }

    private var framerates: [Int] { options.framerates }
    private var bitrateOptions: [Int] {
        StreamOptions.bitrates(recommended: recommendedBitrate, keeping: [savedVideo.bitrate])
    }
    /// Moonlight's recommended bitrate for the chosen resolution and frame rate
    var recommendedBitrate: Int {
        StreamOptions.recommendedBitrate(width: video.width, height: video.height, framerate: video.framerate)
    }
    private var hdrAvailable: Bool { options.hdrAvailable(codec: video.codec) }
    private var codecs: [Int] { options.codecs }
    private var resolutionOptions: [Resolution] {
        if resolutions.contains(where: { $0.width == video.width && $0.height == video.height }) { return resolutions }
        return resolutions + [Resolution(label: "Custom", width: video.width, height: video.height)]
    }

    // Rows, sections and order come from the settings definition (Core/Settings), the same on every device

    private var schema: SettingsSchema { .shared }

    /// The sections on a page of the menu: "settings" (Stream Settings) or "controls" (Controls)
    func sections(_ page: String) -> [SettingsSchema.Section] { schema.sections(page: page) }

    func rows(_ section: SettingsSchema.Section) -> [SettingRow] { section.items.map(row) }

    func footer(_ page: String) -> String? { schema.page(page)?.footer }

    private func row(_ key: SettingKey) -> SettingRow {
        let id = key.rawValue
        let title = schema.title(key)
        func toggle(_ on: Bool, disabled: Bool = false) -> SettingRow {
            SettingRow(id: id, title: title, value: "", isToggle: true, isOn: on, disabled: disabled)
        }
        switch key {
        case .resolution:
            let res = resolutionOptions.first { $0.width == video.width && $0.height == video.height }
            return SettingRow(id: id, title: title, value: "\(res?.label ?? "Custom") · \(video.width)×\(video.height)")
        case .framerate:
            return SettingRow(id: id, title: title, value: schema.label(.framerate, video.framerate) ?? "\(video.framerate) FPS")
        case .bitrate:
            return SettingRow(id: id, title: title, value: StreamOptions.bitrateLabel(video.bitrate),
                              detail: "Recommended: " + StreamOptions.bitrateLabel(recommendedBitrate))
        case .codec: return SettingRow(id: id, title: title, value: StreamOptions.codecName(video.codec))
        case .hdr: return toggle(video.hdr && hdrAvailable, disabled: !hdrAvailable)
        case .framePacing: return toggle(video.framePacing)
        case .audioChannels: return SettingRow(id: id, title: title, value: StreamOptions.audioName(video.audioConfig))
        case .audioOnPC: return toggle(video.audioOnPC)
        case .optimizeGames: return toggle(video.optimizeGames)
        case .statsOverlay: return toggle(statsVisible)
        case .controllerLayout: return SettingRow(id: id, title: title, value: StreamOptions.layoutName(controls.onscreenControls))
        case .touchMode:
            return SettingRow(id: id, title: title, value: schema.label(.touchMode, controls.absoluteTouch ? 1 : 0) ?? "")
        case .onScreenGamepad: return toggle(controls.onScreenGamepad)
        case .multiController: return toggle(video.multiController)
        case .swapABXY: return toggle(controls.swapABXY)
        case .btMouse: return toggle(video.btMouse)
        case .alwaysShowMenuButton: return toggle(controls.alwaysShowButton)
        }
    }

    /// Changed here and not applied yet (only the settings that reconnect wait for Apply)
    private func differs(_ key: SettingKey) -> Bool {
        switch key {
        case .resolution: return video.width != savedVideo.width || video.height != savedVideo.height
        case .framerate: return video.framerate != savedVideo.framerate
        case .bitrate: return video.bitrate != savedVideo.bitrate
        case .codec: return video.codec != savedVideo.codec
        case .hdr: return video.hdr != savedVideo.hdr
        case .framePacing: return video.framePacing != savedVideo.framePacing
        case .audioChannels: return video.audioConfig != savedVideo.audioConfig
        case .audioOnPC: return video.audioOnPC != savedVideo.audioOnPC
        case .optimizeGames: return video.optimizeGames != savedVideo.optimizeGames
        case .multiController: return video.multiController != savedVideo.multiController
        case .btMouse: return video.btMouse != savedVideo.btMouse
        default: return false
        }
    }

    /// A page has changes that need Apply and Reconnect
    func needsReconnect(_ page: String) -> Bool {
        sections(page).contains { $0.items.contains { schema.reconnects($0) && differs($0) } }
    }

    private func focusIDs(_ page: String) -> [String] {
        sections(page).flatMap(\.items).map(\.rawValue) + (needsReconnect(page) ? ["apply"] : [])
    }

    /// Focus order on the Controls page: the rows, then Apply & Reconnect
    var controlsFocusIDs: [String] { focusIDs("controls") }

    /// Focus order on the Stream Settings page: the rows, then Apply & Reconnect
    var settingsFocusIDs: [String] { focusIDs("settings") }

    func loadSettings(_ settings: [String: Any]) {
        resolutions = StreamResolution.list(from: settings).map { Resolution(label: $0.label, width: $0.width, height: $0.height) }
        options = StreamOptions(settings)
        // The shared reading of the settings (StreamSettings): this device's rules already applied
        let saved = StreamSettings(settings, options: options)
        savedVideo = VideoValues(width: saved.width, height: saved.height,
                                 framerate: saved.framerate, bitrate: saved.bitrate,
                                 codec: saved.codec, hdr: saved.hdr,
                                 framePacing: saved.framePacing,
                                 multiController: saved.multiController,
                                 audioConfig: saved.audioConfig,
                                 audioOnPC: saved.audioOnPC,
                                 optimizeGames: saved.optimizeGames,
                                 btMouse: saved.btMouse)
        video = savedVideo
        controls = ControlValues(onscreenControls: saved.onscreenControls,
                                 onScreenGamepad: saved.onScreenGamepad,
                                 absoluteTouch: saved.absoluteTouch,
                                 swapABXY: saved.swapABXY,
                                 alwaysShowButton: Self.alwaysShowButton)
        settingsLoaded = true
        others = saved
    }

    private func dictionary(video values: VideoValues) -> [String: Any] {
        var settings = others
        settings.width = values.width
        settings.height = values.height
        settings.framerate = values.framerate
        settings.bitrate = values.bitrate
        settings.codec = values.codec
        settings.hdr = values.hdr
        settings.framePacing = values.framePacing
        settings.audioConfig = values.audioConfig
        settings.audioOnPC = values.audioOnPC
        settings.multiController = values.multiController
        settings.optimizeGames = values.optimizeGames
        settings.btMouse = values.btMouse
        settings.onscreenControls = controls.onscreenControls
        settings.onScreenGamepad = controls.onScreenGamepad
        settings.absoluteTouch = controls.absoluteTouch
        settings.swapABXY = controls.swapABXY
        // The on-screen gamepad only when switched here: the stream changes it by itself too (touch mode, devices)
        return settings.dictionary(includingOnScreenGamepad: gamepadEdited)
    }

    /// Changed by the stream itself (already saved and applied): just shown
    func setControls(_ change: (inout ControlValues) -> Void) {
        var values = controls
        change(&values)
        if values != controls {
            withAnimation(.easeInOut(duration: 0.2)) { controls = values }
        }
    }

    /// Controls: saved and applied now (with the video settings as saved)
    private func controlsChanged() {
        onSettings?(dictionary(video: savedVideo), false)
        gamepadEdited = false
    }

    func applyAndReconnect() {
        guard videoChanged else { return }
        savedVideo = video
        onSettings?(dictionary(video: video), true)
    }

    func leaveSettings() {
        video = savedVideo
        go(to: .main, forward: false, focus: mainFocusIDs.firstIndex(of: "settings") ?? 0)
    }

    private func cycle<T: Equatable>(_ value: T, in options: [T], by delta: Int) -> T {
        guard !options.isEmpty else { return value }
        let index = options.firstIndex(of: value) ?? 0
        return options[(index + delta + options.count) % options.count]
    }

    /// ← / → (or a tap on the arrows): previous / next value; toggles: ← off, → on
    func adjust(_ id: String, by delta: Int) {
        guard let key = SettingKey(rawValue: id) else { return }
        switch key {
        case .resolution:
            let next = cycle(resolutionOptions.first { $0.width == video.width && $0.height == video.height }
                             ?? resolutionOptions[0], in: resolutionOptions, by: delta)
            video.width = next.width
            video.height = next.height
            // A new resolution or frame rate: the recommended bitrate (one set by hand stays until then)
            video.bitrate = recommendedBitrate
        case .framerate:
            video.framerate = cycle(video.framerate, in: framerates, by: delta)
            video.bitrate = recommendedBitrate
        case .bitrate: video.bitrate = cycle(video.bitrate, in: bitrateOptions, by: delta)
        case .codec:
            video.codec = cycle(video.codec, in: codecs, by: delta)
            if !hdrAvailable { video.hdr = false }
        case .hdr: if hdrAvailable { video.hdr = delta > 0 }
        case .framePacing: video.framePacing = delta > 0
        case .audioChannels: video.audioConfig = cycle(video.audioConfig, in: StreamOptions.audioChannels, by: delta)
        case .audioOnPC: video.audioOnPC = delta > 0
        case .optimizeGames: video.optimizeGames = delta > 0
        case .statsOverlay:
            // Saved, and shown or hidden now
            let on = delta > 0
            others.statsOverlay = on
            controlsChanged()
            if statsVisible != on { onAction?("stats") }
        case .alwaysShowMenuButton:
            controls.alwaysShowButton = delta > 0
            UserDefaults.standard.set(controls.alwaysShowButton, forKey: "StarlightAlwaysShowMenuButton")
        case .multiController: video.multiController = delta > 0
        case .btMouse: video.btMouse = delta > 0
        case .touchMode:
            controls.absoluteTouch.toggle()
            controlsChanged()
        case .controllerLayout:
            controls.onscreenControls = cycle(controls.onscreenControls, in: StreamOptions.layouts, by: delta)
            controlsChanged()
        case .onScreenGamepad:
            controls.onScreenGamepad = delta > 0
            gamepadEdited = true
            controlsChanged()
        case .swapABXY:
            controls.swapABXY = delta > 0
            controlsChanged()
        }
    }

    /// ✕ (or a tap on the row): toggles flip, choices go to the next value, Apply applies
    func select(_ id: String) {
        if id == "apply" { applyAndReconnect(); return }
        guard let key = SettingKey(rawValue: id) else { return }
        let r = row(key)
        if r.isToggle {
            if !r.disabled { adjust(id, by: r.isOn ? -1 : 1) }
        } else {
            adjust(id, by: 1)
        }
    }

    func leaveControls() {
        video.multiController = savedVideo.multiController
        video.btMouse = savedVideo.btMouse
        go(to: .main, forward: false, focus: mainFocusIDs.firstIndex(of: "controls") ?? 0)
    }

    private func navigateControls(_ action: String) {
        let ids = controlsFocusIDs
        let count = ids.count
        guard count > 0 else { return }
        focus = min(focus, count - 1)
        switch action {
        case "up": focus = (focus - 1 + count) % count
        case "down": focus = (focus + 1) % count
        case "left": adjust(ids[focus], by: -1)
        case "right": adjust(ids[focus], by: 1)
        case "select": select(ids[focus])
        case "back": leaveControls()
        default: break
        }
    }

    private func navigateSettings(_ action: String) {
        let ids = settingsFocusIDs
        let count = ids.count
        guard count > 0 else { return }
        focus = min(focus, count - 1)
        switch action {
        case "up": focus = (focus - 1 + count) % count
        case "down": focus = (focus + 1) % count
        case "left": adjust(ids[focus], by: -1)
        case "right": adjust(ids[focus], by: 1)
        case "select": select(ids[focus])
        case "back": leaveSettings()
        default: break
        }
    }
}

struct StreamMenuView: View {
    @ObservedObject var state: StreamMenuState
    @ObservedObject private var device = DeviceStatus.shared
    /// The ••• button and the panel share one glass shape, so one morphs into the other (iOS 26)
    @Namespace private var glassSpace
    /// The controller's focus ring slides between items
    @Namespace private var focusSpace

    var body: some View {
        StreamGlassContainer {
            ZStack(alignment: .top) {
                if state.isOpen {
                    // The game, slightly blurred behind the menu; tap it to go back to the game
                    StreamMenuBackdrop()
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { state.onAction?("resume") }
                        .accessibilityLabel("Back to game")
                        .accessibilityAddTraits(.isButton)
                        .transition(.opacity)

                    panel
                        .transition(Self.panelTransition)
                } else if state.buttonVisible {
                    moreButton
                        .padding(.top, StreamMenuHostController.margin + state.topInset)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) {
                if let notice = state.notice, state.isOpen {
                    Label(notice, systemImage: "info.circle")
                        .slFont(14, weight: .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: 360)
                        .modifier(StreamMenuGlass(dark: true))
                        .padding(.bottom, 28)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: state.focus)
    }

    /// iOS 26 morphs the glass; earlier versions slide the panel in
    private static var panelTransition: AnyTransition {
        if #available(iOS 26.0, *) {
            return .opacity
        }
        return .move(edge: .top).combined(with: .opacity)
    }

    // MARK: ••• button

    private var moreButton: some View {
        // Stretches as it's pulled, with resistance
        let stretch = min(state.drag * 0.6, 70)
        return Image(systemName: "ellipsis")
            .slFont(17, weight: .bold)
            .foregroundStyle(.white)
            .frame(width: StreamMenuHostController.buttonSize + stretch, height: StreamMenuHostController.buttonSize)
            .modifier(StreamMenuGlass(namespace: glassSpace, capsule: true))
            .contentShape(Capsule())
            .onTapGesture { state.open() }
            .accessibilityLabel("Stream menu")
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Stream Settings page

    private var settingsPanel: some View {
        let focusedID: String? = device.controllerConnected && state.settingsFocusIDs.indices.contains(state.focus)
            ? state.settingsFocusIDs[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Button { state.leaveSettings() } label: {
                Label("Stream Settings", systemImage: "chevron.left")
                    .slFont(20, weight: .bold)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            ScrollViewReader { proxy in
                FittingScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(state.sections("settings")) { section in
                            sectionTitle(section.title)
                            ForEach(state.rows(section)) { settingRow($0, focused: focusedID == $0.id) }
                        }
                        Text(state.footer("settings") ?? "")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 6)
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: focusedID) { _, id in
                    guard let id, id != "apply" else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }

            if state.needsReconnect("settings") {
                Button { state.applyAndReconnect() } label: {
                    Label("Apply and Reconnect", systemImage: "arrow.triangle.2.circlepath")
                        .slFont(16, weight: .semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                }
                .modifier(StreamMenuButtonStyle(prominent: true, destructive: false))
                .overlay(focusRing(Capsule(), lineWidth: 3, visible: focusedID == "apply"))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(StreamMenuState.pageSpring, value: state.needsReconnect("settings"))
    }

    // MARK: Controls page

    private var controlsPanel: some View {
        let ids = state.controlsFocusIDs
        let focusedID: String? = device.controllerConnected && ids.indices.contains(state.focus) ? ids[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Button { state.leaveControls() } label: {
                Label("Controls", systemImage: "chevron.left")
                    .slFont(20, weight: .bold)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            FittingScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(state.sections("controls")) { section in
                        ForEach(state.rows(section)) { settingRow($0, focused: focusedID == $0.id) }
                    }
                    Text(state.footer("controls") ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(.vertical, 2)
            }

            if state.needsReconnect("controls") {
                Button { state.applyAndReconnect() } label: {
                    Label("Apply and Reconnect", systemImage: "arrow.triangle.2.circlepath")
                        .slFont(16, weight: .semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                }
                .modifier(StreamMenuButtonStyle(prominent: true, destructive: false))
                .overlay(focusRing(Capsule(), lineWidth: 3, visible: focusedID == "apply"))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(StreamMenuState.pageSpring, value: state.needsReconnect("controls"))
    }

    // MARK: Guests page (Rubylight)

    private var guestsPanel: some View {
        let ids = state.guestFocusIDs
        let focusedID: String? = device.controllerConnected && ids.indices.contains(state.focus) ? ids[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Button { state.leaveGuests() } label: {
                Label("Guests", systemImage: "chevron.left")
                    .slFont(20, weight: .bold)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            FittingScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !state.guestRequests.isEmpty {
                        sectionTitle("Asking to join")
                        ForEach(state.guestRequests) { guest in
                            VStack(alignment: .leading, spacing: 8) {
                                Label(guest.name, systemImage: "person.crop.circle.badge.questionmark")
                                    .slFont(15, weight: .semibold)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    guestButton("Let In", id: "approve:\(guest.id)", prominent: true, destructive: false, focusedID: focusedID)
                                    guestButton("Deny", id: "deny:\(guest.id)", prominent: false, destructive: true, focusedID: focusedID)
                                }
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    sectionTitle("Playing with you")
                    if state.guests.isEmpty {
                        Text("Nobody yet. Another device can join this game with Join.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                    ForEach(state.guests) { guest in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(guest.name, systemImage: guest.streaming ? "person.fill" : "person")
                                    .slFont(15, weight: .semibold)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if !guest.streaming {
                                    Text("Away").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            settingRow(StreamMenuState.SettingRow(id: "perm:\(guest.id)", title: "Can",
                                                                  value: StreamMenuState.permissionName(guest.permission)),
                                       focused: focusedID == "perm:\(guest.id)",
                                       adjust: { state.guestAction("perm:\(guest.id)", delta: $0) })
                            HStack(spacing: 8) {
                                guestButton("Kick", id: "kick:\(guest.id)", prominent: false, destructive: false, focusedID: focusedID)
                                guestButton("Block", id: "block:\(guest.id)", prominent: false, destructive: true, focusedID: focusedID)
                            }
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text("Guests see your screen and play with their own controller. Block keeps a device out until the game ends.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func guestButton(_ title: String, id: String, prominent: Bool, destructive: Bool, focusedID: String?) -> some View {
        Button { state.guestAction(id) } label: {
            Text(title)
                .slFont(15, weight: .semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .modifier(StreamMenuButtonStyle(prominent: prominent, destructive: destructive))
        .overlay(focusRing(Capsule(), lineWidth: 3, visible: focusedID == id))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.top, 4)
    }

    private func settingRow(_ row: StreamMenuState.SettingRow, focused: Bool, adjust: ((Int) -> Void)? = nil) -> some View {
        let change: (Int) -> Void = adjust ?? { state.adjust(row.id, by: $0) }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .slFont(15, weight: .medium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(row.disabled ? .secondary : .primary)
                if let detail = row.detail {
                    Text(detail)
                        .slFont(12)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 4)
            if row.isToggle {
                Toggle(row.title, isOn: Binding(get: { row.isOn },
                                                set: { state.adjust(row.id, by: $0 ? 1 : -1) }))
                    .labelsHidden()
                    .tint(SL.accent)
                    .disabled(row.disabled)
            } else {
                Button { change(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Previous \(row.title)")
                Text(row.value)
                    .slFont(14, weight: .semibold, monospacedDigits: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Button { change(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Next \(row.title)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(focused ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(focusRing(RoundedRectangle(cornerRadius: 14, style: .continuous), lineWidth: 2, visible: focused))
        .contentShape(Rectangle())
        .onTapGesture { if !row.isToggle { if adjust != nil { change(1) } else { state.select(row.id) } } }
        .id(row.id)
        .accessibilityElement(children: .combine)
    }

    /// One glass panel for every page: its width springs to the page's, its height is the page's options
    /// (scrolling only when they don't fit), and the page content slides inside it like a navigation push
    /// (forward) or pop (back)
    private var panel: some View {
        ZStack(alignment: .topLeading) {
            pageContent
                .id(state.page)
                .transition(pageTransition)
        }
        .frame(width: state.page == .main ? 300 : 340)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .modifier(StreamMenuGlass(namespace: glassSpace))
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var pageContent: some View {
        if state.page == .settings {
            settingsPanel
        } else if state.page == .controls {
            controlsPanel
        } else if state.page == .guests {
            guestsPanel
        } else {
            mainPanel
        }
    }

    private var pageTransition: AnyTransition {
        let forward = state.pageForward
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private var mainPanel: some View {
        let ids = state.mainFocusIDs
        let focusedID: String? = device.controllerConnected && ids.indices.contains(state.focus) ? ids[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Text(state.confirmQuit ? "Quit \(state.gameName)?" : state.gameName)
                .slFont(20, weight: .bold)
                .lineLimit(2)
            if state.confirmQuit {
                Text("The game closes on your PC. Unsaved progress may be lost.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Scrolls with a finger when the menu doesn't fit (iPhone in landscape)
            ScrollViewReader { proxy in
                FittingScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(state.items) { item in
                            if item.id == "disconnect" {
                                Spacer(minLength: 8)
                            }
                            menuButton(item, focused: focusedID == item.id)
                                .id(item.id)
                            if item.id == "disconnect" {
                                Text("The game keeps running on your PC.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .onChange(of: focusedID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func menuButton(_ item: StreamMenuState.Item, focused: Bool) -> some View {
        Button(role: item.destructive ? .destructive : nil) {
            state.activate(item.id)
        } label: {
            Label(item.title, systemImage: item.symbol)
                .slFont(16, weight: .semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
        }
        .modifier(StreamMenuButtonStyle(prominent: item.prominent, destructive: item.destructive))
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.5 : 1)
        .overlay(focusRing(Capsule(), lineWidth: 3, visible: focused))
        .scaleEffect(focused ? 1.03 : 1)
        .accessibilityAddTraits(focused ? .isSelected : [])
        // Quit / Cancel slide in when confirming
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The gold controller focus ring: one shape that slides from item to item
    @ViewBuilder
    private func focusRing<S: Shape>(_ shape: S, lineWidth: CGFloat, visible: Bool) -> some View {
        if visible {
            shape
                .stroke(SL.accent, lineWidth: lineWidth)
                .matchedGeometryEffect(id: "focusRing", in: focusSpace)
        }
    }
}

/// Clear (most transparent) Liquid Glass. Button and panels share one glass id so they morph.
private struct StreamMenuGlass: ViewModifier {
    var namespace: Namespace.ID? = nil
    var capsule = false
    /// Frosted and darker, so white text reads on any picture (the notice card)
    var dark = false

    func body(content: Content) -> some View {
        let panel = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if capsule {
            identified(content.slGlass(Capsule(), interactive: true))
        } else if dark {
            content.slGlass(panel, tint: Color.black.opacity(0.45))
        } else {
            identified(content.slGlass(panel, clear: true))
        }
    }

    /// The ••• and the panel share a glass identity, so one morphs into the other (iOS 26)
    @ViewBuilder
    private func identified<V: View>(_ view: V) -> some View {
        if #available(iOS 26.0, *) {
            view.streamGlassID(namespace)
        } else {
            view
        }
    }
}

@available(iOS 26.0, *)
private extension View {
    @ViewBuilder
    func streamGlassID(_ namespace: Namespace.ID?) -> some View {
        if let namespace {
            glassEffectID("streamMenu", in: namespace)
        } else {
            self
        }
    }
}

/// GlassEffectContainer on iOS 26 (needed for the morph), nothing before
private struct StreamGlassContainer<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 20) { content }
        } else {
            content
        }
    }
}

/// Hosts the menu over the stream for the whole session. Only the ••• button (closed) or the
/// whole screen (open) takes touches; everything else falls through to the game.
final class StreamMenuHostController: UIViewController {
    /// The ••• ball: the same size and place with and without the on-screen controller (OnScreenControls lays its centre row out around it)
    static let buttonSize: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 48 : 38
    static let margin: CGFloat = 12

    private let state: StreamMenuState
    private let hosting: UIHostingController<StreamMenuView>

    init(state: StreamMenuState) {
        self.state = state
        hosting = UIHostingController(rootView: StreamMenuView(state: state))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let passthrough = StreamMenuPassthroughView()
        passthrough.state = state
        passthrough.backgroundColor = .clear
        view = passthrough
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        hosting.view.backgroundColor = .clear
        addChild(hosting)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
    }
}

private final class StreamMenuPassthroughView: UIView {
    weak var state: StreamMenuState?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let state, !isHidden, isUserInteractionEnabled else { return nil }
        if state.isOpen {
            return super.hitTest(point, with: event)
        }
        guard state.buttonVisible else { return nil }
        let size = StreamMenuHostController.buttonSize
        let margin = StreamMenuHostController.margin
        // The button at the top centre (also with the on-screen controller), with room for it to stretch;
        // narrower when pinned so the controller's Share and Start beside it get their own touches
        let width = state.pinnedCenter != nil ? size + 16 : size + 70 + 48
        let area = CGRect(x: bounds.midX - width / 2, y: safeAreaInsets.top + state.topInset,
                          width: width, height: margin + size + 24)
        return area.contains(point) ? super.hitTest(point, with: event) : nil
    }
}

private struct StreamMenuButtonStyle: ViewModifier {
    let prominent: Bool
    let destructive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent).tint(SL.accent)
            } else {
                content.buttonStyle(.glass).tint(destructive ? .red : nil)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent).tint(SL.accent)
            } else {
                content.buttonStyle(.bordered).tint(destructive ? .red : nil)
            }
        }
    }
}


/// The game behind the open menu: a light native blur (glass on iOS 26)
private struct StreamMenuBackdrop: UIViewRepresentable {
    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {}
}

/// A scroll view as tall as what it holds, and no taller than the room it's given (then it scrolls)
private struct FittingScrollView<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(showsIndicators: false) {
            content.background(
                GeometryReader { geo in
                    Color.clear.preference(key: FittingHeightKey.self, value: geo.size.height)
                }
            )
        }
        .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
        .onPreferenceChange(FittingHeightKey.self) { contentHeight = $0 }
    }
}

private struct FittingHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
