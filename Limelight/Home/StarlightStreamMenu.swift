//
//  StarlightStreamMenu.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security
import Speech
import AVFoundation

// MARK: - Stream menu (shown over a running stream)

/// Liquid Glass menu over a running stream. It lives for the whole stream: closed, it is a small
/// Opened from the ••• in the middle of the on-screen controller, by a long press at the top centre of the
/// screen, or by holding Start on a controller. The press and the hold stretch a ••• glass button at the
/// top centre, which morphs into the menu panel (and back into the button when closed).
/// While it's open the game is slightly blurred behind it. Works by touch and with the D-pad / left stick and the face buttons.
@objc(StarlightStreamMenu)
final class StarlightStreamMenu: NSObject {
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

    // MARK: Controller keyboard

    /// What the keyboard does: ("text", typed text), ("key", "backspace" | "enter"),
    /// ("closed", "user") when ○ or the hide key closes it
    @objc var onKeyboard: ((String, String) -> Void)? {
        didSet { state.onKeyboard = onKeyboard }
    }

    @objc var keyboardVisible: Bool { state.keyboardOpen }

    /// Holding Select: a glass ball at the bottom centre stretches, as the ••• does for the menu
    @objc func keyboardHoldProgress(_ progress: CGFloat) { state.keyboardHoldProgress(progress) }
    @objc func keyboardHoldCancelled() { state.keyboardHoldCancelled() }

    /// The keyboard morphs out of the ball. inputType / flags: Rubylight's, or -1 / 0 when opened by hand;
    /// controller: shows the focus and the button hints (touch works either way)
    @objc func openKeyboard(inputType: Int, flags: Int, controller: Bool) {
        state.openKeyboard(inputType: inputType, flags: flags, controller: controller)
    }
    @objc func updateKeyboardField(inputType: Int, flags: Int) { state.updateKeyboardField(inputType: inputType, flags: flags) }
    @objc func closeKeyboard() { state.closeKeyboard(reason: nil) }
    /// The screen was touched: the keyboard drops the controller focus and hints
    @objc func keyboardTouched() { state.keyboardTouched() }

    /// A short message in a glass card beside the menu, for a few seconds
    @objc func showNotice(_ text: String) { state.showNotice(text) }

    /// From the controller: up, down, left, right, type, delete, close, enter, shift, symbols, dictateBegin, dictateEnd
    @objc func keyboardAction(_ action: String) { state.keyboardAction(action) }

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
    /// Rubylight's Quick Suspend: visible (Bool), enabled (Bool), title (String), detail (String, optional)
    @objc func setQuickSuspend(_ info: [String: Any]) {
        state.setQuickSuspend(info)
    }

    @objc var onGuestAction: ((String, String, String) -> Void)? {
        didSet { state.onGuestAction = onGuestAction }
    }
}

final class StreamMenuState: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let symbol: String
        var prominent = false
        var destructive = false
        /// Shown greyed and can't be pressed, with `detail` below saying why
        var disabled = false
        var detail: String? = nil
    }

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
    }

    /// These apply right away
    struct ControlValues: Equatable {
        var onscreenControls = 1
        var absoluteTouch = false
        var swapABXY = false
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
    /// The video settings as saved: the edits are only saved by Apply & Reconnect
    var savedVideo = VideoValues()
    var resolutions: [Resolution] = []
    var maxFramerate = 60
    /// Settings this menu doesn't show (Host), passed back unchanged
    private var others: [String: Any] = [:]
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

    func setQuickSuspend(_ info: [String: Any]) {
        guard info["visible"] as? Bool == true else {
            if quickSuspend != nil { quickSuspend = nil }
            return
        }
        let enabled = info["enabled"] as? Bool ?? false
        let item = Item(id: "quickSuspend", title: info["title"] as? String ?? "Quick Suspend",
                        symbol: enabled ? "pause.circle" : "pause.circle.fill",
                        disabled: !enabled, detail: info["detail"] as? String)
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
    /// How far the button is being pulled (points: by a long press, holding Start, or dragging the button)
    @Published private(set) var drag: CGFloat = 0
    private var hideWork: DispatchWorkItem?
    private var passedThreshold = false
    var onOpenChanged: ((Bool) -> Void)?
    /// Pull this far (or flick) to open
    static let openDistance: CGFloat = 70
    private static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)

    // MARK: Keyboard (glass, for touch and controller alike)

    enum KeyKind: Equatable {
        case char(String)
        case dead(String)      // accent waiting for a letter (combining mark)
        case shift, symbols, globe, mic, space, backspace, enter, close
    }

    struct Key: Identifiable, Equatable {
        let id: String
        let kind: KeyKind
        var width: CGFloat = 1
    }

    /// A text field's kind, from Rubylight's input type (-1: opened by hand)
    enum FieldKind { case text, number, decimal, phone, email, url, search, multiline }

    @Published private(set) var keyboardOpen = false
    @Published private(set) var keyboardBallVisible = false
    @Published private(set) var keyboardDrag: CGFloat = 0
    @Published private(set) var keyboardSymbols = false
    @Published private(set) var keyboardShift = false
    @Published private(set) var keyboardRow = 1
    @Published private(set) var keyboardCol = 0
    @Published private(set) var keyboardControllerMode = false
    @Published private(set) var keyboardField: FieldKind = .text
    @Published private(set) var keyboardGoLabel: String?
    @Published private(set) var keyboardLanguage = KeyboardLanguage.current(index: 0)
    @Published private(set) var pendingAccent: String?
    @Published private(set) var dictating = false
    @Published private(set) var dictationText = ""
    /// Short message in a glass card beside the menu (e.g. why the game wasn't suspended)
    @Published private(set) var notice: String?
    var onKeyboard: ((String, String) -> Void)?
    /// The keyboard panel in window coordinates (touches there go to it, elsewhere to the game)
    var keyboardFrame: CGRect = .zero
    private let dictation = KeyboardDictation()
    private var keyboardHideWork: DispatchWorkItem?
    private var noticeWork: DispatchWorkItem?
    private var languageIndex = 0

    var keyboardRows: [[Key]] {
        switch keyboardField {
        case .number, .decimal, .phone:
            return KeyboardLayouts.numberRows(field: keyboardField)
        default:
            let rows = keyboardSymbols ? KeyboardLayouts.symbolRows : keyboardLanguage.letterRows
            return rows + [KeyboardLayouts.bottomRow(field: keyboardField, globe: KeyboardLanguage.available.count > 1)]
        }
    }

    func showNotice(_ text: String) {
        noticeWork?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { notice = text }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.3)) { self?.notice = nil }
        }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    func keyboardHoldProgress(_ progress: CGFloat) {
        guard !keyboardOpen else { return }
        let p = min(max(progress, 0), 1)
        let eased = 1 - pow(1 - p, 2)
        keyboardHideWork?.cancel()
        if !keyboardBallVisible {
            withAnimation(.easeOut(duration: 0.15)) { keyboardBallVisible = true }
        }
        keyboardDrag = eased * (Self.openDistance - 1)
    }

    func keyboardHoldCancelled() {
        guard !keyboardOpen else { return }
        withAnimation(Self.spring) { keyboardDrag = 0 }
        scheduleKeyboardBallHide(after: 0.6)
    }

    private func scheduleKeyboardBallHide(after seconds: Double) {
        keyboardHideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.keyboardOpen else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.keyboardBallVisible = false }
        }
        keyboardHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// inputType / flags: Rubylight's (input_type, flags), or -1 / 0 for a keyboard opened by hand
    func openKeyboard(inputType: Int, flags: Int, controller: Bool) {
        keyboardHideWork?.cancel()
        configureField(inputType: inputType, flags: flags)
        keyboardSymbols = false
        keyboardShift = false
        pendingAccent = nil
        keyboardControllerMode = controller
        languageIndex = min(languageIndex, max(KeyboardLanguage.available.count - 1, 0))
        keyboardLanguage = KeyboardLanguage.current(index: languageIndex)
        keyboardRow = keyboardRows.count > 2 && keyboardField != .number && keyboardField != .decimal && keyboardField != .phone ? 1 : 0
        keyboardCol = 0
        if !keyboardBallVisible {
            keyboardBallVisible = true
        }
        withAnimation(Self.spring) {
            keyboardOpen = true
            keyboardDrag = 0
        }
    }

    /// The field changed while the keyboard is open (another text box got the focus)
    func updateKeyboardField(inputType: Int, flags: Int) {
        guard keyboardOpen else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            configureField(inputType: inputType, flags: flags)
            keyboardRow = min(keyboardRow, keyboardRows.count - 1)
            keyboardCol = min(keyboardCol, keyboardRows[keyboardRow].count - 1)
        }
    }

    private func configureField(inputType: Int, flags: Int) {
        switch inputType {
        case 1: keyboardField = .number
        case 2: keyboardField = .decimal
        case 3: keyboardField = .phone
        case 4: keyboardField = .email
        case 5: keyboardField = .url
        case 7: keyboardField = .search
        case 8: keyboardField = .multiline
        default: keyboardField = .text
        }
        if keyboardField == .search {
            keyboardGoLabel = "Search"
        } else if flags & 0x08 != 0 && keyboardField != .multiline {
            keyboardGoLabel = "Go"
        } else {
            keyboardGoLabel = nil
        }
    }

    /// reason: "user" (○ or the close key), or nil (closed by the app)
    func closeKeyboard(reason: String?) {
        guard keyboardOpen else { return }
        if dictating {
            dictation.cancel()
            dictating = false
            dictationText = ""
        }
        withAnimation(Self.spring) {
            keyboardOpen = false
            keyboardBallVisible = true
        }
        keyboardFrame = .zero
        scheduleKeyboardBallHide(after: 0.6)
        if let reason {
            onKeyboard?("closed", reason)
        }
    }

    private func moveKeyboardFocus(rowDelta: Int, colDelta: Int) {
        let rows = keyboardRows
        if rowDelta != 0 {
            // Keep the same place across rows of different widths
            let x = keyCenter(rows[keyboardRow], keyboardCol)
            keyboardRow = (keyboardRow + rowDelta + rows.count) % rows.count
            keyboardCol = nearestKey(rows[keyboardRow], to: x)
        }
        if colDelta != 0 {
            let count = rows[keyboardRow].count
            keyboardCol = (keyboardCol + colDelta + count) % count
        }
    }

    private func keyCenter(_ row: [Key], _ index: Int) -> CGFloat {
        let total = row.reduce(0) { $0 + $1.width }
        var x: CGFloat = 0
        for (i, key) in row.enumerated() {
            if i == index { return (x + key.width / 2) / total }
            x += key.width
        }
        return 0.5
    }

    private func nearestKey(_ row: [Key], to x: CGFloat) -> Int {
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for i in row.indices {
            let d = abs(keyCenter(row, i) - x)
            if d < bestDistance { best = i; bestDistance = d }
        }
        return best
    }

    func keyboardTouched() {
        guard keyboardOpen, keyboardControllerMode else { return }
        withAnimation(.easeOut(duration: 0.2)) { keyboardControllerMode = false }
    }

    /// A key tapped on the screen
    func tap(_ key: Key) {
        if keyboardControllerMode {
            keyboardControllerMode = false
        }
        press(key)
    }

    private func type(_ text: String) {
        var out = keyboardShift ? text.uppercased() : text
        if let accent = pendingAccent {
            pendingAccent = nil
            let composed = (out + accent).precomposedStringWithCanonicalMapping
            // Composed into one letter (á, ã, ê…), or the accent on its own then the text
            out = composed.unicodeScalars.count == 1 ? composed : (KeyboardLayouts.spacingAccent(accent) + out)
        }
        onKeyboard?("text", out)
    }

    private func press(_ key: Key) {
        switch key.kind {
        case .char(let c):
            type(c)
        case .dead(let combining):
            if pendingAccent == combining {
                pendingAccent = nil
                onKeyboard?("text", KeyboardLayouts.spacingAccent(combining))
            } else {
                pendingAccent = combining
                keyboardSymbols = false
            }
        case .shift:
            keyboardShift.toggle()
        case .symbols:
            toggleSymbols()
        case .globe:
            nextLanguage()
        case .mic:
            dictating ? endDictation() : beginDictation()
        case .space:
            if let accent = pendingAccent {
                pendingAccent = nil
                onKeyboard?("text", KeyboardLayouts.spacingAccent(accent))
            } else {
                onKeyboard?("text", " ")
            }
        case .backspace:
            if pendingAccent != nil {
                pendingAccent = nil
            } else {
                onKeyboard?("key", "backspace")
            }
        case .enter:
            onKeyboard?("key", "enter")
        case .close:
            closeKeyboard(reason: "user")
        }
    }

    private func toggleSymbols() {
        guard keyboardField != .number, keyboardField != .decimal, keyboardField != .phone else { return }
        let x = keyCenter(keyboardRows[keyboardRow], keyboardCol)
        keyboardSymbols.toggle()
        keyboardRow = min(keyboardRow, keyboardRows.count - 1)
        keyboardCol = nearestKey(keyboardRows[keyboardRow], to: x)
    }

    private func nextLanguage() {
        let count = KeyboardLanguage.available.count
        guard count > 1 else { return }
        languageIndex = (languageIndex + 1) % count
        keyboardLanguage = KeyboardLanguage.current(index: languageIndex)
        keyboardSymbols = false
        keyboardRow = min(keyboardRow, keyboardRows.count - 1)
        keyboardCol = min(keyboardCol, keyboardRows[keyboardRow].count - 1)
    }

    func keyboardAction(_ action: String) {
        guard keyboardOpen else { return }
        if !keyboardControllerMode {
            keyboardControllerMode = true
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            switch action {
            case "up": moveKeyboardFocus(rowDelta: -1, colDelta: 0)
            case "down": moveKeyboardFocus(rowDelta: 1, colDelta: 0)
            case "left": moveKeyboardFocus(rowDelta: 0, colDelta: -1)
            case "right": moveKeyboardFocus(rowDelta: 0, colDelta: 1)
            case "type":
                let row = keyboardRows[keyboardRow]
                if row.indices.contains(keyboardCol) { press(row[keyboardCol]) }
            case "delete": press(Key(id: "backspace", kind: .backspace))
            case "enter": onKeyboard?("key", "enter")
            case "shift": keyboardShift.toggle()
            case "symbols": toggleSymbols()
            case "close": closeKeyboard(reason: "user")
            case "dictateBegin": beginDictation()
            case "dictateEnd": endDictation()
            default: break
            }
        }
    }

    private func beginDictation() {
        guard !dictating else { return }
        dictating = true
        dictationText = ""
        dictation.start(locale: keyboardLanguage.locale, onText: { [weak self] text in
            self?.dictationText = text
        }, onFailure: { [weak self] message in
            guard let self else { return }
            self.dictating = false
            self.dictationText = message
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                if self?.dictating == false { self?.dictationText = "" }
            }
        })
    }

    /// Letting go of △ (or 🎤 again): what was heard goes to the PC's field
    private func endDictation() {
        guard dictating else { return }
        dictating = false
        dictation.finish { [weak self] text in
            guard let self else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                self.onKeyboard?("text", trimmed)
            }
            self.dictationText = ""
        }
    }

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
        if !isOpen && drag == 0 {
            withAnimation(.easeOut(duration: 0.25)) { buttonVisible = false }
        }
    }

    private func scheduleHide(after seconds: Double) {
        hideWork?.cancel()
        // Pinned on the on-screen controller: it stays
        guard pinnedCenter == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isOpen, self.drag == 0, self.pinnedCenter == nil else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.buttonVisible = false }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    init(gameName: String, statsVisible: Bool) {
        self.gameName = gameName
        self.statsVisible = statsVisible
    }

    var items: [Item] {
        if confirmQuit {
            return [
                Item(id: "quit", title: "Quit Game", symbol: "xmark.circle.fill", destructive: true),
                Item(id: "cancelQuit", title: "Cancel", symbol: "arrow.uturn.backward")
            ]
        }
        var list = [
            Item(id: "resume", title: "Back to Game", symbol: "play.fill", prominent: true),
            Item(id: "keyboard", title: "Keyboard", symbol: "keyboard")
        ]
        if !resolutions.isEmpty {
            list.append(Item(id: "settings", title: "Stream Settings", symbol: "slider.horizontal.3"))
        }
        if settingsLoaded {
            list.append(Item(id: "controls", title: "Controls", symbol: "gamecontroller"))
        }
        if guestsAvailable {
            let waiting = guestRequests.count
            let title = waiting > 0 ? "Guests · \(waiting) waiting" : (guests.isEmpty ? "Guests" : "Guests · \(guests.count)")
            list.append(Item(id: "guests", title: title, symbol: "person.2.fill", prominent: waiting > 0))
        }
        if let quickSuspend {
            list.append(quickSuspend)
        }
        if pipAvailable {
            list.append(Item(id: "pip", title: "Picture in Picture", symbol: "pip.enter"))
        }
        if displayOption == 1 {
            list.append(Item(id: "display", title: "External Display", symbol: "tv"))
        } else if displayOption == 2 {
            list.append(Item(id: "display", title: "Mirror Display", symbol: "rectangle.on.rectangle"))
        }
        list += [
            Item(id: "stats", title: statsVisible ? "Hide Statistics" : "Show Statistics", symbol: "chart.bar.xaxis"),
            Item(id: "disconnect", title: "Stop Streaming", symbol: "stop.fill"),
            Item(id: "askQuit", title: "Quit Game", symbol: "xmark.circle.fill", destructive: true)
        ]
        return list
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
    }

    var videoChanged: Bool { video != savedVideo }

    private var framerates: [Int] { maxFramerate >= 120 ? [30, 60, 120] : [30, 60] }
    private static let bitrates = [5000, 10000, 15000, 20000, 30000, 40000, 50000, 60000, 80000, 100000, 120000, 150000]
    private var bitrateOptions: [Int] {
        Self.bitrates.contains(video.bitrate) ? Self.bitrates : (Self.bitrates + [video.bitrate]).sorted()
    }
    private var resolutionOptions: [Resolution] {
        if resolutions.contains(where: { $0.width == video.width && $0.height == video.height }) { return resolutions }
        return resolutions + [Resolution(label: "Custom", width: video.width, height: video.height)]
    }
    private static let codecNames = ["Automatic", "H.264", "HEVC", "AV1"]
    static let oscNames = ["Off", "Xbox", "DualSense", "Nintendo Switch"]

    var videoRows: [SettingRow] {
        let res = resolutionOptions.first { $0.width == video.width && $0.height == video.height }
        return [
            SettingRow(id: "res", title: "Resolution", value: "\(res?.label ?? "Custom") · \(video.width)×\(video.height)"),
            SettingRow(id: "fps", title: "Frame Rate", value: "\(video.framerate) FPS"),
            SettingRow(id: "bitrate", title: "Bitrate", value: String(format: "%g Mbps", Double(video.bitrate) / 1000)),
            SettingRow(id: "codec", title: "Video Codec", value: Self.codecNames[min(max(video.codec, 0), 3)]),
            SettingRow(id: "hdr", title: "HDR", value: "", isToggle: true, isOn: video.hdr),
            SettingRow(id: "pacing", title: "Smoothest Video", value: "", isToggle: true, isOn: video.framePacing),
            SettingRow(id: "multi", title: "Multi-Controller Mode", value: "", isToggle: true, isOn: video.multiController)
        ]
    }

    var controlRows: [SettingRow] {
        [
            SettingRow(id: "touch", title: "Touch Mode", value: controls.absoluteTouch ? "Touchscreen" : "Touchpad"),
            SettingRow(id: "osc", title: "On-Screen Controls", value: Self.oscNames[min(max(controls.onscreenControls, 0), 3)]),
            SettingRow(id: "swap", title: "Swap A/B and X/Y", value: "", isToggle: true, isOn: controls.swapABXY)
        ]
    }

    /// Focus order on the page: the rows, then Apply & Reconnect (when there's something to apply)
    var settingsFocusIDs: [String] {
        videoRows.map(\.id) + (videoChanged ? ["apply"] : [])
    }

    func loadSettings(_ settings: [String: Any]) {
        func int(_ key: String, _ fallback: Int) -> Int { (settings[key] as? NSNumber)?.intValue ?? fallback }
        func bool(_ key: String, _ fallback: Bool) -> Bool { (settings[key] as? NSNumber)?.boolValue ?? fallback }
        resolutions = (settings["resolutions"] as? [[String: Any]] ?? []).compactMap { dict in
            guard let label = dict["label"] as? String,
                  let w = (dict["width"] as? NSNumber)?.intValue,
                  let h = (dict["height"] as? NSNumber)?.intValue else { return nil }
            return Resolution(label: label, width: w, height: h)
        }
        maxFramerate = int("maxFramerate", 60)
        savedVideo = VideoValues(width: int("width", 1920), height: int("height", 1080),
                                 framerate: int("framerate", 60), bitrate: int("bitrate", 20000),
                                 codec: int("codec", 0), hdr: bool("hdr", false),
                                 framePacing: bool("framePacing", false),
                                 multiController: bool("multiController", true))
        video = savedVideo
        controls = ControlValues(onscreenControls: int("onscreenControls", 1),
                                 absoluteTouch: bool("absoluteTouch", false),
                                 swapABXY: bool("swapABXY", false))
        settingsLoaded = true
        others = ["optimizeGames": bool("optimizeGames", true), "audioOnPC": bool("audioOnPC", false),
                  "btMouse": bool("btMouse", false), "statsOverlay": bool("statsOverlay", false)]
    }

    private func dictionary(video values: VideoValues) -> [String: Any] {
        var dict = others
        dict["width"] = values.width
        dict["height"] = values.height
        dict["framerate"] = values.framerate
        dict["bitrate"] = values.bitrate
        dict["codec"] = values.codec
        dict["hdr"] = values.hdr
        dict["framePacing"] = values.framePacing
        dict["multiController"] = values.multiController
        dict["onscreenControls"] = controls.onscreenControls
        dict["absoluteTouch"] = controls.absoluteTouch
        dict["swapABXY"] = controls.swapABXY
        return dict
    }

    /// Controls: saved and applied now (with the video settings as saved)
    private func controlsChanged() {
        onSettings?(dictionary(video: savedVideo), false)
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
        switch id {
        case "res":
            let next = cycle(resolutionOptions.first { $0.width == video.width && $0.height == video.height }
                             ?? resolutionOptions[0], in: resolutionOptions, by: delta)
            video.width = next.width
            video.height = next.height
        case "fps": video.framerate = cycle(video.framerate, in: framerates, by: delta)
        case "bitrate": video.bitrate = cycle(video.bitrate, in: bitrateOptions, by: delta)
        case "codec": video.codec = cycle(video.codec, in: [0, 1, 2, 3], by: delta)
        case "hdr": video.hdr = delta > 0
        case "pacing": video.framePacing = delta > 0
        case "multi": video.multiController = delta > 0
        case "touch":
            controls.absoluteTouch.toggle()
            controlsChanged()
        case "osc":
            controls.onscreenControls = cycle(controls.onscreenControls, in: [0, 1, 2, 3], by: delta)
            controlsChanged()
        case "swap":
            controls.swapABXY = delta > 0
            controlsChanged()
        default: break
        }
    }

    /// ✕ (or a tap on the row): toggles flip, choices go to the next value, Apply applies
    func select(_ id: String) {
        switch id {
        case "apply": applyAndReconnect()
        case "hdr": adjust(id, by: video.hdr ? -1 : 1)
        case "pacing": adjust(id, by: video.framePacing ? -1 : 1)
        case "multi": adjust(id, by: video.multiController ? -1 : 1)
        case "swap": adjust(id, by: controls.swapABXY ? -1 : 1)
        default: adjust(id, by: 1)
        }
    }

    func leaveControls() {
        go(to: .main, forward: false, focus: mainFocusIDs.firstIndex(of: "controls") ?? 0)
    }

    private func navigateControls(_ action: String) {
        let ids = controlRows.map(\.id)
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
                        .padding(.top, StreamMenuHostController.margin)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) { keyboardLayer }
            .overlay(alignment: .bottom) {
                // A short message (e.g. why the game wasn't suspended), at the bottom while the menu is open
                if let notice = state.notice, state.isOpen {
                    Label(notice, systemImage: "info.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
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

    // MARK: Keyboard (glass)

    @ViewBuilder private var keyboardLayer: some View {
        if state.keyboardOpen {
            GeometryReader { proxy in
                keyboardPanel(screen: proxy.size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.bottom, StreamMenuHostController.margin)
            .transition(Self.keyboardTransition)
        } else if state.keyboardBallVisible {
            keyboardBall
                .padding(.bottom, StreamMenuHostController.margin)
                .transition(.opacity)
        }
    }

    private static var keyboardTransition: AnyTransition {
        if #available(iOS 26.0, *) {
            return .opacity
        }
        return .move(edge: .bottom).combined(with: .opacity)
    }

    private var keyboardBall: some View {
        let stretch = min(state.keyboardDrag * 0.6, 70)
        return Image(systemName: "keyboard")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: StreamMenuHostController.buttonSize + stretch, height: StreamMenuHostController.buttonSize)
            .modifier(StreamMenuGlass(namespace: glassSpace, capsule: true, glassID: "streamKeyboard"))
            .accessibilityHidden(true)
    }

    /// Sized to the screen: wide and low on iPhone, bigger keys on iPad
    private func keyboardMetrics(_ screen: CGSize) -> (width: CGFloat, keyHeight: CGFloat, font: CGFloat) {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let numeric = [StreamMenuState.FieldKind.number, .decimal, .phone].contains(state.keyboardField)
        var width = pad ? min(screen.width - 32, 900) : min(screen.width - 24, 780)
        if numeric {
            width = min(width, pad ? 460 : 340)
        }
        let keyHeight = pad ? min(max(screen.height * 0.065, 48), 62) : min(max(screen.height * 0.085, 32), 42)
        return (width, keyHeight, pad ? 22 : 17)
    }

    private func keyboardPanel(screen: CGSize) -> some View {
        let metrics = keyboardMetrics(screen)
        return VStack(spacing: 7) {
            if state.dictating || !state.dictationText.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: state.dictating ? "waveform" : "mic.slash")
                    Text(state.dictationText.isEmpty ? "Listening…" : state.dictationText)
                        .lineLimit(2)
                }
                .font(.system(size: metrics.font - 2, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
            }
            ForEach(Array(state.keyboardRows.enumerated()), id: \.offset) { rowIndex, row in
                keyboardRowView(row, rowIndex: rowIndex, width: metrics.width - 24, keyHeight: metrics.keyHeight, font: metrics.font)
            }
            if state.keyboardControllerMode {
                Text("✕ Type   □ Delete   △ Hold to Dictate   R2 Shift   L2 Symbols   Options Enter   ○ Close")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 2)
            }
        }
        .padding(12)
        .frame(width: metrics.width)
        .modifier(StreamMenuGlass(namespace: glassSpace, glassID: "streamKeyboard", dark: true))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { state.keyboardFrame = geo.frame(in: .global) }
                    .onChange(of: geo.frame(in: .global)) { state.keyboardFrame = $0 }
            }
        )
    }

    private func keyboardRowView(_ row: [StreamMenuState.Key], rowIndex: Int, width: CGFloat, keyHeight: CGFloat, font: CGFloat) -> some View {
        let total = row.reduce(0) { $0 + $1.width }
        let spacing: CGFloat = 6
        let unit = (width - spacing * CGFloat(row.count - 1)) / total
        return HStack(spacing: spacing) {
            ForEach(Array(row.enumerated()), id: \.element.id) { index, key in
                let focused = state.keyboardControllerMode && rowIndex == state.keyboardRow && index == state.keyboardCol
                Button { state.tap(key) } label: {
                    keyLabel(key, font: font)
                        .foregroundStyle(.white)
                        .frame(width: unit * key.width, height: keyHeight)
                        .background(
                            RoundedRectangle(cornerRadius: keyHeight * 0.24, style: .continuous)
                                .fill(.white.opacity(focused ? 0.42 : (isActive(key) ? 0.3 : 0.16)))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: keyHeight * 0.24, style: .continuous)
                                .strokeBorder(.white.opacity(focused ? 0.9 : 0), lineWidth: 1.5)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeyboardKeyStyle())
                .scaleEffect(focused ? 1.08 : 1)
                .zIndex(focused ? 1 : 0)
                .accessibilityLabel(accessibilityName(key))
            }
        }
    }

    private func isActive(_ key: StreamMenuState.Key) -> Bool {
        switch key.kind {
        case .shift: return state.keyboardShift
        case .symbols: return state.keyboardSymbols
        case .mic: return state.dictating
        case .dead(let accent): return state.pendingAccent == accent
        default: return false
        }
    }

    private func accessibilityName(_ key: StreamMenuState.Key) -> String {
        switch key.kind {
        case .char(let c): return c
        case .dead(let a): return KeyboardLayouts.spacingAccent(a)
        case .shift: return "Shift"
        case .symbols: return state.keyboardSymbols ? "Letters" : "Symbols"
        case .globe: return "Next keyboard"
        case .mic: return "Dictate"
        case .space: return "Space"
        case .backspace: return "Delete"
        case .enter: return state.keyboardGoLabel ?? "Return"
        case .close: return "Hide keyboard"
        }
    }

    @ViewBuilder private func keyLabel(_ key: StreamMenuState.Key, font: CGFloat) -> some View {
        switch key.kind {
        case .char(let c):
            Text(state.keyboardShift ? c.uppercased() : c).font(.system(size: font, weight: .medium))
        case .dead(let a):
            Text(KeyboardLayouts.spacingAccent(a)).font(.system(size: font, weight: .medium))
        case .shift:
            Image(systemName: state.keyboardShift ? "shift.fill" : "shift").font(.system(size: font - 2, weight: .semibold))
        case .symbols:
            Text(state.keyboardSymbols ? "ABC" : "?123").font(.system(size: font - 4, weight: .bold))
        case .globe:
            HStack(spacing: 3) {
                Image(systemName: "globe")
                Text(state.keyboardLanguage.shortName).font(.system(size: font - 7, weight: .bold))
            }
            .font(.system(size: font - 3, weight: .semibold))
        case .mic:
            Image(systemName: state.dictating ? "mic.fill" : "mic").font(.system(size: font - 2, weight: .semibold))
        case .space:
            Text(state.keyboardLanguage.displayName).font(.system(size: font - 5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
        case .backspace:
            Image(systemName: "delete.left").font(.system(size: font - 2, weight: .semibold))
        case .enter:
            if let label = state.keyboardGoLabel {
                Text(label).font(.system(size: font - 4, weight: .bold))
            } else {
                Image(systemName: "return").font(.system(size: font - 2, weight: .semibold))
            }
        case .close:
            Image(systemName: "keyboard.chevron.compact.down").font(.system(size: font - 3, weight: .semibold))
        }
    }

    // MARK: ••• button

    private var moreButton: some View {
        // Stretches as it's pulled, with resistance
        let stretch = min(state.drag * 0.6, 70)
        return Image(systemName: "ellipsis")
            .font(.system(size: 17, weight: .bold))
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
                    .font(.system(size: 20, weight: .bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle("Video")
                        ForEach(state.videoRows) { settingRow($0, focused: focusedID == $0.id) }
                        Text("Changes here reconnect the stream. The game keeps running on your PC.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 6)
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: focusedID) { id in
                    guard let id, id != "apply" else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }

            if state.videoChanged {
                Button { state.applyAndReconnect() } label: {
                    Label("Apply and Reconnect", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                }
                .modifier(StreamMenuButtonStyle(prominent: true, destructive: false))
                .overlay(focusRing(Capsule(), lineWidth: 3, visible: focusedID == "apply"))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(StreamMenuState.pageSpring, value: state.videoChanged)
    }

    // MARK: Controls page

    private var controlsPanel: some View {
        let ids = state.controlRows.map(\.id)
        let focusedID: String? = device.controllerConnected && ids.indices.contains(state.focus) ? ids[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Button { state.leaveControls() } label: {
                Label("Controls", systemImage: "chevron.left")
                    .font(.system(size: 20, weight: .bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(state.controlRows) { settingRow($0, focused: focusedID == $0.id) }
                    Text("These apply right away.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Guests page (Rubylight)

    private var guestsPanel: some View {
        let ids = state.guestFocusIDs
        let focusedID: String? = device.controllerConnected && ids.indices.contains(state.focus) ? ids[state.focus] : nil
        return VStack(alignment: .leading, spacing: 10) {
            Button { state.leaveGuests() } label: {
                Label("Guests", systemImage: "chevron.left")
                    .font(.system(size: 20, weight: .bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the menu")

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    if !state.guestRequests.isEmpty {
                        sectionTitle("Asking to join")
                        ForEach(state.guestRequests) { guest in
                            VStack(alignment: .leading, spacing: 8) {
                                Label(guest.name, systemImage: "person.crop.circle.badge.questionmark")
                                    .font(.system(size: 15, weight: .semibold))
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
                                    .font(.system(size: 15, weight: .semibold))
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func guestButton(_ title: String, id: String, prominent: Bool, destructive: Bool, focusedID: String?) -> some View {
        Button { state.guestAction(id) } label: {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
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
            Text(row.title)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if row.isToggle {
                Toggle(row.title, isOn: Binding(get: { row.isOn },
                                                set: { state.adjust(row.id, by: $0 ? 1 : -1) }))
                    .labelsHidden()
                    .tint(starlightGold)
            } else {
                Button { change(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Previous \(row.title)")
                Text(row.value)
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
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

    /// One glass panel for every page: its width springs to the page's, and the page content
    /// slides inside it like a navigation push (forward) or pop (back)
    private var panel: some View {
        ZStack(alignment: .topLeading) {
            pageContent
                .id(state.page)
                .transition(pageTransition)
        }
        .frame(width: state.page == .main ? 300 : 340)
        .frame(maxHeight: .infinity, alignment: .top)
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
                .font(.system(size: 20, weight: .bold))
                .lineLimit(2)
            if state.confirmQuit {
                Text("The game closes on your PC. Unsaved progress may be lost.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Scrolls with a finger when the menu doesn't fit (iPhone in landscape)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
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
                .onChange(of: focusedID) { id in
                    guard let id else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func menuButton(_ item: StreamMenuState.Item, focused: Bool) -> some View {
        Button(role: item.destructive ? .destructive : nil) {
            state.activate(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(item.title, systemImage: item.symbol)
                    .font(.system(size: 16, weight: .semibold))
                if let detail = item.detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 30)
                }
            }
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
                .stroke(starlightGold, lineWidth: lineWidth)
                .matchedGeometryEffect(id: "focusRing", in: focusSpace)
        }
    }
}

/// Clear (most transparent) Liquid Glass. Button and panels share one glass id so they morph.
private struct StreamMenuGlass: ViewModifier {
    var namespace: Namespace.ID? = nil
    var capsule = false
    /// The shape the morph follows: the menu's ball and panel, or the keyboard's
    var glassID = "streamMenu"
    /// Frosted and darker, so white text reads on any picture (the keyboard)
    var dark = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if capsule {
                content
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .streamGlassID(namespace, id: glassID)
            } else if dark {
                content
                    .glassEffect(.regular.tint(Color.black.opacity(0.45)), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .streamGlassID(namespace, id: glassID)
            } else {
                content
                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .streamGlassID(namespace, id: glassID)
            }
        } else if capsule {
            content.background(.ultraThinMaterial, in: Capsule())
        } else if dark {
            content.background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.black.opacity(0.4))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            )
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

@available(iOS 26.0, *)
private extension View {
    @ViewBuilder
    func streamGlassID(_ namespace: Namespace.ID?, id: String = "streamMenu") -> some View {
        if let namespace {
            glassEffectID(id, in: namespace)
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
        // The keyboard takes the touches on it; the rest of the screen still reaches the game
        if state.keyboardOpen {
            let inWindow = convert(point, to: nil)
            if state.keyboardFrame.insetBy(dx: -6, dy: -6).contains(inWindow) {
                return super.hitTest(point, with: event)
            }
        }
        guard state.buttonVisible else { return nil }
        let size = StreamMenuHostController.buttonSize
        let margin = StreamMenuHostController.margin
        // The button at the top centre (also with the on-screen controller), with room for it to stretch;
        // narrower when pinned so the controller's Share and Start beside it get their own touches
        let width = state.pinnedCenter != nil ? size + 16 : size + 70 + 48
        let area = CGRect(x: bounds.midX - width / 2, y: safeAreaInsets.top,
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
                content.buttonStyle(.glassProminent).tint(starlightGold)
            } else {
                content.buttonStyle(.glass).tint(destructive ? .red : nil)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent).tint(starlightGold)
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


// MARK: - Dictation for the controller keyboard

/// Speech to text with iOS's recogniser, in the language of the iOS keyboard in use. The text goes to the
/// PC only when the dictation ends (letting go of △, or ✕ on 🎤 again).
final class KeyboardDictation {
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var finishHandler: ((String) -> Void)?
    private var savedCategory: AVAudioSession.Category?
    private var savedMode: AVAudioSession.Mode?
    private var savedOptions: AVAudioSession.CategoryOptions = []

    /// The language of the keyboard in use
    private var dictationLocale = Locale.current

    func start(locale: Locale, onText: @escaping (String) -> Void, onFailure: @escaping (String) -> Void) {
        dictationLocale = locale
        latest = ""
        finishHandler = nil
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    onFailure("Allow Speech Recognition for Starlight in Settings to dictate")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            onFailure("Allow the microphone for Starlight in Settings to dictate")
                            return
                        }
                        self.begin(onText: onText, onFailure: onFailure)
                    }
                }
            }
        }
    }

    private func begin(onText: @escaping (String) -> Void, onFailure: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: dictationLocale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            onFailure("Dictation isn't available right now")
            return
        }
        let session = AVAudioSession.sharedInstance()
        savedCategory = session.category
        savedMode = session.mode
        savedOptions = session.categoryOptions
        do {
            // Keeps the game's sound playing while listening
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            onFailure("Couldn't start the microphone")
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopAudio()
            onFailure("Couldn't start the microphone")
            return
        }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result {
                    self.latest = result.bestTranscription.formattedString
                    onText(self.latest)
                    if result.isFinal {
                        self.complete()
                    }
                }
                if error != nil {
                    self.complete()
                }
            }
        }
    }

    /// Stops listening; `done` gets what was heard
    func finish(_ done: @escaping (String) -> Void) {
        guard task != nil else {
            done(latest)
            return
        }
        finishHandler = done
        stopAudio()
        request?.endAudio()
        // The last words can take a moment; don't wait forever
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.complete()
        }
    }

    func cancel() {
        finishHandler = nil
        task?.cancel()
        task = nil
        request = nil
        stopAudio()
    }

    private func complete() {
        guard let handler = finishHandler else { return }
        finishHandler = nil
        task?.cancel()
        task = nil
        request = nil
        stopAudio()
        handler(latest)
    }

    private func stopAudio() {
        if engine.isRunning {
            engine.stop()
        }
        engine.inputNode.removeTap(onBus: 0)
        if let category = savedCategory {
            try? AVAudioSession.sharedInstance().setCategory(category, mode: savedMode ?? .default, options: savedOptions)
            savedCategory = nil
        }
    }
}


// MARK: - Keyboard layouts and languages

private struct KeyboardKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.15 : 0)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

/// One of the iOS keyboards installed on this device, drawn with the closest layout Starlight has
struct KeyboardLanguage: Equatable {
    let identifier: String
    let locale: Locale

    /// The keyboards in Settings › General › Keyboard › Keyboards (emoji and dictation left out), in order;
    /// languages with the same layout once
    static var available: [KeyboardLanguage] {
        var seen = Set<String>()
        var list: [KeyboardLanguage] = []
        for mode in UITextInputMode.activeInputModes {
            guard let language = mode.primaryLanguage, language != "emoji", language != "dictation" else { continue }
            let entry = KeyboardLanguage(identifier: language, locale: Locale(identifier: language))
            if seen.insert(entry.layoutKey).inserted {
                list.append(entry)
            }
        }
        if list.isEmpty {
            let id = Locale.preferredLanguages.first ?? "en-US"
            list = [KeyboardLanguage(identifier: id, locale: Locale(identifier: id))]
        }
        return list
    }

    static func current(index: Int) -> KeyboardLanguage {
        let list = available
        return list[min(max(index, 0), list.count - 1)]
    }

    private var base: String {
        String(identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "en").lowercased()
    }

    /// Languages Starlight has a layout for; others use English QWERTY (dictation still in their language)
    private var layoutKey: String {
        switch base {
        case "pt", "es", "fr", "de", "it", "sv", "fi", "da", "nb", "no", "nn", "nl", "cs", "sk", "hu", "sl", "hr", "pl", "ca", "ro", "tr":
            return base
        default:
            return "en"
        }
    }

    var shortName: String { base.uppercased() }

    var displayName: String {
        Locale(identifier: "en").localizedString(forIdentifier: identifier) ?? identifier
    }

    private static func keys(_ chars: String) -> [StreamMenuState.Key] {
        chars.map { StreamMenuState.Key(id: "c-\($0)", kind: .char(String($0))) }
    }

    private static let shift = StreamMenuState.Key(id: "shift", kind: .shift, width: 1.4)

    /// Rows above the bottom row: digits, then three rows of letters
    var letterRows: [[StreamMenuState.Key]] {
        let digits = Self.keys("1234567890")
        switch layoutKey {
        case "fr":
            return [digits, Self.keys("azertyuiop"), Self.keys("qsdfghjklm"), [Self.shift] + Self.keys("wxcvbnéèç'")]
        case "de", "cs", "sk", "hu", "sl", "hr":
            let extra: (String, String, String) = {
                switch layoutKey {
                case "de": return ("ü", "öä", "ß")
                case "cs": return ("ú", "ůě", "č")
                case "sk": return ("ú", "ôä", "č")
                case "hu": return ("ő", "éá", "ű")
                default: return ("š", "čć", "ž")
                }
            }()
            return [digits, Self.keys("qwertzuiop" + extra.0), Self.keys("asdfghjkl" + extra.1), [Self.shift] + Self.keys("yxcvbnm" + extra.2 + ",.")]
        default:
            let extra: (String, String) = {
                switch layoutKey {
                case "pt": return ("", "ç")
                case "es", "ca": return ("", "ñ")
                case "sv", "fi": return ("å", "öä")
                case "da", "nb", "no", "nn": return ("å", "æø")
                case "pl": return ("", "ł")
                case "ro": return ("", "ș")
                case "tr": return ("ğü", "şi")
                case "it": return ("", "ò")
                case "nl": return ("", "ĳ")
                default: return ("", "'")
                }
            }()
            return [digits, Self.keys("qwertyuiop" + extra.0), Self.keys("asdfghjkl" + extra.1), [Self.shift] + Self.keys("zxcvbnm,.")]
        }
    }
}

enum KeyboardLayouts {
    private static func keys(_ chars: String) -> [StreamMenuState.Key] {
        chars.map { StreamMenuState.Key(id: "c-\($0)", kind: .char(String($0))) }
    }

    /// Accents typed before the letter, as on a PC: ´ ` ^ ~ ¨
    static let symbolRows: [[StreamMenuState.Key]] = [
        keys("1234567890"),
        keys("!@#$%^&*()"),
        keys("-_=+[]{};:"),
        [
            StreamMenuState.Key(id: "dead-acute", kind: .dead("\u{0301}")),
            StreamMenuState.Key(id: "dead-grave", kind: .dead("\u{0300}")),
            StreamMenuState.Key(id: "dead-circumflex", kind: .dead("\u{0302}")),
            StreamMenuState.Key(id: "dead-tilde", kind: .dead("\u{0303}")),
            StreamMenuState.Key(id: "dead-diaeresis", kind: .dead("\u{0308}")),
        ] + keys("\"/\\|?€"),
    ]

    static func spacingAccent(_ combining: String) -> String {
        switch combining {
        case "\u{0301}": return "´"
        case "\u{0300}": return "`"
        case "\u{0302}": return "^"
        case "\u{0303}": return "~"
        case "\u{0308}": return "¨"
        default: return combining
        }
    }

    static func bottomRow(field: StreamMenuState.FieldKind, globe: Bool) -> [StreamMenuState.Key] {
        var row: [StreamMenuState.Key] = []
        if globe {
            row.append(StreamMenuState.Key(id: "globe", kind: .globe, width: 1.5))
        }
        row.append(StreamMenuState.Key(id: "mic", kind: .mic, width: 1.2))
        row.append(StreamMenuState.Key(id: "symbols", kind: .symbols, width: 1.4))
        switch field {
        case .email:
            row.append(StreamMenuState.Key(id: "c-@", kind: .char("@")))
        case .url:
            row.append(StreamMenuState.Key(id: "c-/", kind: .char("/")))
        default:
            break
        }
        row.append(StreamMenuState.Key(id: "space", kind: .space, width: globe ? 3.4 : 4))
        if field == .email || field == .url {
            row.append(StreamMenuState.Key(id: "c-dot", kind: .char(".")))
        }
        row.append(StreamMenuState.Key(id: "backspace", kind: .backspace, width: 1.4))
        row.append(StreamMenuState.Key(id: "enter", kind: .enter, width: 1.6))
        row.append(StreamMenuState.Key(id: "close", kind: .close, width: 1.2))
        return row
    }

    /// Number, decimal and phone fields: a number pad
    static func numberRows(field: StreamMenuState.FieldKind) -> [[StreamMenuState.Key]] {
        let extra: StreamMenuState.Key = {
            switch field {
            case .decimal: return StreamMenuState.Key(id: "c-dot", kind: .char(Locale.current.decimalSeparator ?? "."))
            case .phone: return StreamMenuState.Key(id: "c-+", kind: .char("+"))
            default: return StreamMenuState.Key(id: "c--", kind: .char("-"))
            }
        }()
        return [
            keys("123"),
            keys("456"),
            keys("789"),
            [extra, StreamMenuState.Key(id: "c-0", kind: .char("0")), StreamMenuState.Key(id: "backspace", kind: .backspace)],
            [StreamMenuState.Key(id: "close", kind: .close), StreamMenuState.Key(id: "enter", kind: .enter, width: 2)],
        ]
    }
}
