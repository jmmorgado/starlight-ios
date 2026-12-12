//
//  RubylightSession.swift
//  Starlight (iPhone, iPad and Apple TV)
//
//  Rubylight's features during a stream, in one place for every device:
//  - the launch curtain: the game's art over the stream until the game's window is in front;
//  - the launcher notice: Steam (or another launcher) updating, asking to sign in or waiting;
//  - guests: devices asking to join this game, and who plays with you;
//  - Quick Suspend: the game paused on the PC while the stream menu is open.
//
//  The stream screen (StreamFrameViewController) only hosts it: it says when the stream starts and ends,
//  sends the requests to the PC and gives the menu and the view to draw in (RubylightHost).
//

import UIKit

/// What the stream menu (iPhone and iPad: StarlightStreamMenu, Apple TV: StarlightTVStreamMenu) takes from Rubylight
@objc(StarlightRubyMenu)
protocol RubylightMenu: AnyObject {
    func setGuests(_ info: [String: Any])
    func setQuickSuspend(_ info: [String: Any])
    func showNotice(_ text: String)
    var viewController: UIViewController { get }
}

/// The stream screen, as Rubylight sees it
@objc(StarlightRubylightHost)
protocol RubylightHost: AnyObject {
    /// A request to the PC, sent in the background; the answer (JSON, HTTP status, error message) on the main queue
    func rubyRequest(_ method: String, path: String, body: [String: Any]?, timeout: Int32,
                     completion: @escaping ([String: Any]?, Int, String?) -> Void)
    /// Where the curtain and the notice go: the device, or the TV in Second Screen
    var rubyContainerView: UIView { get }
    var rubyMenu: RubylightMenu? { get }
    var rubyMenuVisible: Bool { get }
    var rubyConnectionReady: Bool { get }
    var rubyLeavingStream: Bool { get }
    /// Guests arrived: make sure the menu is ready (and, with someone waiting, on the screen you're looking at)
    func rubyPrepareMenu(forGuests waiting: Bool)
    /// While connecting: the text goes on the start screen (true), or there's no start screen (false)
    func rubyShowStageText(_ text: String) -> Bool
    func rubyPresentAlert(_ alert: UIAlertController)
    /// Show PC Screen appeared or went away (Apple TV moves the focus to it)
    func rubyCurtainButtonChanged()
    func rubyLog(_ text: String, warning: Bool)
}

@objc(StarlightRubylightSession)
final class RubylightSession: NSObject {
    /// Sizes for the TV's distance on Apple TV
    #if os(tvOS)
    private static let scale: CGFloat = 1.9
    #else
    private static let scale: CGFloat = 1.0
    #endif

    private weak var host: RubylightHost?
    private let appName: String?
    private let curtainOn: Bool
    private let guestsOn: Bool
    private let launcherOn: Bool
    private let quickSuspendOn: Bool

    @objc init(host: RubylightHost, appName: String?, curtain: Bool, guests: Bool, launcher: Bool, quickSuspend: Bool) {
        self.host = host
        self.appName = appName
        curtainOn = curtain
        guestsOn = guests
        launcherOn = launcher
        quickSuspendOn = quickSuspend
    }

    private func log(_ text: String, warning: Bool = false) { host?.rubyLog(text, warning: warning) }

    // MARK: - Launch curtain

    private var curtainView: UIView?
    private var curtainStatus: UILabel?
    private var curtainButtonView: UIButton?
    private var curtainTimer: Timer?
    private var curtainSeenActive = false
    private var curtainRequestInFlight = false
    private var curtainStart = Date()
    private var curtainFirstFrame: Date?
    private var curtainLastAnswer: Date?
    private var curtainAttentionSince: Date?

    /// Show PC Screen, while it shows (the Apple TV gives it the focus)
    @objc var curtainButton: UIButton? {
        guard curtainView != nil, let button = curtainButtonView, !button.isHidden else { return nil }
        return button
    }

    /// While a game starts, its art covers the stream (instead of the desktop, store windows and splash
    /// screens); the PC says when the game's window is in front, needs attention, or gives up (45 s)
    @objc func showLaunchCurtain() {
        guard curtainOn, curtainView == nil else { return }
        curtainStart = Date()
        curtainSeenActive = false
        let appName = self.appName ?? ""
        let scale = Self.scale

        let curtain = UIView()
        curtain.backgroundColor = .black
        curtain.translatesAutoresizingMaskIntoConstraints = false
        curtain.accessibilityLabel = "Starting \(appName)"

        let sgdb = SteamGridDBManager.shared()
        let heroPath = sgdb.cachedPath(appName: appName, kind: SteamGridDBKindHero)
            ?? sgdb.cachedPath(appName: appName, kind: SteamGridDBKindGrid)
        if let heroPath, let hero = UIImage(contentsOfFile: heroPath) {
            let art = UIImageView(image: hero)
            art.contentMode = .scaleAspectFill
            art.clipsToBounds = true
            art.translatesAutoresizingMaskIntoConstraints = false
            curtain.addSubview(art)
            NSLayoutConstraint.activate([
                art.leadingAnchor.constraint(equalTo: curtain.leadingAnchor),
                art.trailingAnchor.constraint(equalTo: curtain.trailingAnchor),
                art.topAnchor.constraint(equalTo: curtain.topAnchor),
                art.bottomAnchor.constraint(equalTo: curtain.bottomAnchor),
            ])
            // Darker towards the bottom, where the status sits
            let shade = CAGradientLayer()
            shade.colors = [UIColor(white: 0, alpha: 0.15).cgColor, UIColor(white: 0, alpha: 0.75).cgColor]
            let shadeView = UIView()
            shadeView.translatesAutoresizingMaskIntoConstraints = false
            shadeView.isUserInteractionEnabled = false
            shadeView.layer.addSublayer(shade)
            curtain.addSubview(shadeView)
            NSLayoutConstraint.activate([
                shadeView.leadingAnchor.constraint(equalTo: curtain.leadingAnchor),
                shadeView.trailingAnchor.constraint(equalTo: curtain.trailingAnchor),
                shadeView.topAnchor.constraint(equalTo: curtain.topAnchor),
                shadeView.bottomAnchor.constraint(equalTo: curtain.bottomAnchor),
            ])
            shade.frame = CGRect(x: 0, y: 0, width: 4000, height: 4000)
        }

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        curtain.addSubview(stack)

        if let logoPath = sgdb.cachedPath(appName: appName, kind: SteamGridDBKindLogo),
           let logo = UIImage(contentsOfFile: logoPath) {
            let logoView = UIImageView(image: logo)
            logoView.contentMode = .scaleAspectFit
            logoView.translatesAutoresizingMaskIntoConstraints = false
            logoView.widthAnchor.constraint(lessThanOrEqualToConstant: 360 * scale).isActive = true
            logoView.heightAnchor.constraint(lessThanOrEqualToConstant: 120 * scale).isActive = true
            stack.addArrangedSubview(logoView)
        } else {
            let title = UILabel()
            title.text = appName
            title.font = .systemFont(ofSize: 28 * scale, weight: .bold)
            title.textColor = .white
            title.numberOfLines = 2
            title.textAlignment = .center
            stack.addArrangedSubview(title)
        }

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = .white
        spinner.startAnimating()
        stack.addArrangedSubview(spinner)

        let status = UILabel()
        status.font = .systemFont(ofSize: 15 * scale, weight: .semibold)
        status.textColor = UIColor(white: 1, alpha: 0.85)
        status.numberOfLines = 3
        status.textAlignment = .center
        status.text = "Starting \(appName)..."
        stack.addArrangedSubview(status)
        curtainStatus = status

        // Shows the PC's screen (lifts the curtain); offered when the PC needs you, or any time by tapping
        #if os(tvOS)
        // The system's capsule button, as Play on the game page and the carousel (SwiftUI's bordered capsule):
        // glass until focused, then white and lifted
        var config = UIButton.Configuration.bordered()
        config.cornerStyle = .capsule
        config.title = "Show PC Screen"
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 40, bottom: 14, trailing: 40)
        let button = UIButton(configuration: config)
        // Capsule in every state (focused, highlighted) and at every size
        button.configurationUpdateHandler = { button in
            guard var updated = button.configuration else { return }
            updated.cornerStyle = .capsule
            button.configuration = updated
        }
        #else
        let button = UIButton(type: .system)
        button.setTitle("Show PC Screen", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15 * scale, weight: .semibold)
        button.setTitleColor(.black, for: .normal)
        button.backgroundColor = .white
        button.contentEdgeInsets = UIEdgeInsets(top: 10, left: 22, bottom: 10, right: 22)
        button.layer.cornerRadius = 20
        #endif
        button.isHidden = true
        #if os(tvOS)
        // Chosen with the remote (it takes the focus when it shows)
        button.addTarget(self, action: #selector(curtainShowPCTapped), for: .primaryActionTriggered)
        #else
        button.addTarget(self, action: #selector(curtainShowPCTapped), for: .touchUpInside)
        #endif
        stack.addArrangedSubview(button)
        curtainButtonView = button

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: curtain.centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: curtain.safeAreaLayoutGuide.bottomAnchor, constant: -36),
            stack.widthAnchor.constraint(lessThanOrEqualTo: curtain.widthAnchor, multiplier: 0.85),
        ])
        curtainView = curtain
        moveCurtainToStreamScreen()

        curtainTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refreshLaunchCurtain()
        }
    }

    /// The picture arrived (the 10 s of silence count from here)
    @objc func streamStarted() {
        curtainFirstFrame = Date()
    }

    /// Over the stream wherever it shows: the device, or the TV (below the stream menu)
    @objc func moveCurtainToStreamScreen() {
        guard let curtainView, let host else { return }
        let container = host.rubyContainerView
        let menu = host.rubyMenu?.viewController.view
        if curtainView.superview === container {
            // Stay above the stream (it can be added again, e.g. on the TV) but below the stream menu
            container.bringSubviewToFront(curtainView)
            if let menu, menu.superview === container {
                container.bringSubviewToFront(menu)
            }
            if let banner = launcherBanner, banner.superview === container {
                container.bringSubviewToFront(banner)
            }
            return
        }
        curtainView.removeFromSuperview()
        if let menu, menu.superview === container {
            container.insertSubview(curtainView, belowSubview: menu)
        } else {
            container.addSubview(curtainView)
        }
        NSLayoutConstraint.activate([
            curtainView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            curtainView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            curtainView.topAnchor.constraint(equalTo: container.topAnchor),
            curtainView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    private func refreshLaunchCurtain() {
        guard curtainView != nil else {
            curtainTimer?.invalidate()
            curtainTimer = nil
            return
        }
        moveCurtainToStreamScreen()
        // Never longer than the PC's own 45 s limit (plus a little), nor 10 s of silence once the picture is there
        if -curtainStart.timeIntervalSinceNow > 50 ||
            (curtainFirstFrame != nil && -(curtainLastAnswer ?? curtainFirstFrame!).timeIntervalSinceNow > 10) {
            liftLaunchCurtain(true)
            return
        }
        // When the PC needs you (sign in, update, Windows' prompt), say so, then show its screen
        if let since = curtainAttentionSince, -since.timeIntervalSinceNow > 4 {
            liftLaunchCurtain(true)
            return
        }
        if curtainRequestInFlight { return }
        curtainRequestInFlight = true
        host?.rubyRequest("GET", path: "/session/curtain", body: nil, timeout: 3) { [weak self] state, code, _ in
            guard let self else { return }
            self.curtainRequestInFlight = false
            if self.curtainView == nil { return }
            if code == 404 {
                // The PC turned the curtain off
                self.liftLaunchCurtain(true)
                return
            }
            guard code == 200, let state else { return }
            self.curtainLastAnswer = Date()
            self.applyCurtainState(state)
        }
    }

    private static let launcherNames = ["steam": "Steam", "epic": "Epic Games", "ea": "EA app", "ubisoft": "Ubisoft Connect",
                                        "xbox": "Xbox app", "battlenet": "Battle.net", "gog": "GOG Galaxy",
                                        "riot": "Riot Client", "windows": "Windows"]

    private func applyCurtainState(_ state: [String: Any]) {
        let active = (state["active"] as? NSNumber)?.boolValue ?? false
        let phase = state["phase"] as? String ?? "ready"
        if active { curtainSeenActive = true }
        let known: Set<String> = ["preparing", "starting_app", "waiting_window", "focusing_window", "attention_needed"]
        let up = active && known.contains(phase)
        if !up {
            // Before the launch reaches the PC, an answer can still say "nothing to wait for": only
            // believe it after the curtain was up, or once the picture has been there a moment
            if curtainSeenActive || (curtainFirstFrame.map { -$0.timeIntervalSinceNow > 2 } ?? false) {
                if let reason = state["reason"] as? String, (phase == "timed_out" || phase == "failed"), !reason.isEmpty {
                    showLauncherNote(reason)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                        guard let self else { return }
                        if self.launcherTimer == nil { self.showLauncherNote(nil) }
                    }
                }
                log("Launch curtain: \(phase), lifting")
                liftLaunchCurtain(true)
            }
            return
        }
        let appName = self.appName ?? "the game"
        var text: String
        switch phase {
        case "preparing": text = "Getting your PC ready..."
        case "starting_app": text = "Starting \(appName)..."
        case "waiting_window": text = "Waiting for \(appName) to open..."
        case "focusing_window": text = "Bringing \(appName) to the front..."
        default:
            let prompt = state["prompt"] as? [String: Any] ?? [:]
            let key = prompt["launcher"] as? String ?? ""
            let launcher = Self.launcherNames[key] ?? "The launcher"
            let kind = prompt["kind"] as? String ?? "prompt"
            let title = prompt["window_title"] as? String ?? ""
            switch kind {
            case "update": text = "\(launcher) is updating before the game starts"
            case "sign_in": text = "\(launcher) is asking you to sign in"
            case "uac": text = "Windows is asking for permission on the PC"
            default: text = "\(launcher) is waiting for you"
            }
            if !title.isEmpty { text = "\(text)\n\(title)" }
            if curtainAttentionSince == nil {
                curtainAttentionSince = Date()
                log("Launch curtain: the PC needs attention (\(key) \(kind))")
            }
        }
        if phase != "attention_needed" {
            curtainAttentionSince = nil
        }
        curtainStatus?.text = text
        let showButton = phase == "attention_needed" || ((state["dismissible"] as? NSNumber)?.boolValue ?? false)
        if let button = curtainButtonView, button.isHidden == showButton {
            button.isHidden = !showButton
            if showButton {
                // Laid out now, at its real size, so the capsule is round from the first frame (hidden in the
                // stack it had no size, and its first frame came out with square corners)
                button.superview?.layoutIfNeeded()
                button.setNeedsUpdateConfiguration()
            }
        }
        host?.rubyCurtainButtonChanged()
    }

    @objc private func curtainShowPCTapped() {
        // Tell the PC too, so it stops waiting for the game's window
        host?.rubyRequest("POST", path: "/session/curtain/dismiss", body: [:], timeout: 4) { _, _, _ in }
        liftLaunchCurtain(true)
    }

    @objc func liftLaunchCurtain(_ animated: Bool) {
        curtainTimer?.invalidate()
        curtainTimer = nil
        curtainAttentionSince = nil
        guard let curtain = curtainView else { return }
        curtainView = nil
        if !animated {
            curtain.removeFromSuperview()
            return
        }
        UIView.animate(withDuration: 0.45, animations: { curtain.alpha = 0 }, completion: { _ in
            curtain.removeFromSuperview()
        })
    }

    // MARK: - Launcher notice

    private var launcherTimer: Timer?
    private var launcherWatchUntil = Date()
    private var launcherNoteShown = false
    private var launcherRequestInFlight = false
    private var launcherBanner: UIVisualEffectView?
    private weak var launcherLabel: UILabel?

    /// While the game hasn't shown up (up to 10 minutes after the launch), the PC may say a launcher
    /// is in the way: Steam updating, asking to sign in, or another window waiting
    @objc func startLauncherWatch() {
        guard launcherOn, launcherTimer == nil else { return }
        launcherWatchUntil = Date(timeIntervalSinceNow: 600)
        launcherTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.refreshLauncherNote()
        }
    }

    @objc func stopLauncherWatch() {
        launcherTimer?.invalidate()
        launcherTimer = nil
        showLauncherNote(nil)
    }

    private func refreshLauncherNote() {
        if launcherRequestInFlight { return }
        if launcherWatchUntil.timeIntervalSinceNow < 0 {
            stopLauncherWatch()
            return
        }
        launcherRequestInFlight = true
        host?.rubyRequest("GET", path: "/session", body: nil, timeout: 4) { [weak self] session, code, _ in
            guard let self else { return }
            self.launcherRequestInFlight = false
            guard self.launcherTimer != nil, code == 200, let session else {
                if code == 404 { self.stopLauncherWatch() }
                return
            }
            if let note = session["launcher"] as? [String: Any] {
                self.launcherNoteShown = true
                self.showLauncherNote(Self.launcherNoteText(note))
            } else if self.launcherNoteShown {
                // The game showed up (or the launcher window closed): done watching
                self.stopLauncherWatch()
            }
        }
    }

    private static func launcherNoteText(_ note: [String: Any]) -> String {
        let names = ["steam": "Steam", "epic": "Epic Games", "ea": "EA app", "ubisoft": "Ubisoft Connect"]
        let key = note["launcher"] as? String ?? ""
        let launcher = names[key] ?? (key.isEmpty ? "The launcher" : key)
        let kind = note["kind"] as? String ?? "prompt"
        let title = note["window_title"] as? String ?? ""
        let line: String
        switch kind {
        case "update": line = "\(launcher) is updating or installing before the game starts"
        case "sign_in": line = "\(launcher) is asking you to sign in"
        default: line = "\(launcher) is waiting for you"
        }
        return title.isEmpty ? line : "\(line)\n\(title)"
    }

    /// The note: on the start screen while connecting, as a banner at the top once the stream shows
    private func showLauncherNote(_ text: String?) {
        guard let text else {
            if let banner = launcherBanner {
                launcherBanner = nil
                UIView.animate(withDuration: 0.3, animations: { banner.alpha = 0 }, completion: { _ in
                    banner.removeFromSuperview()
                })
            }
            return
        }
        guard let host else { return }
        if !host.rubyConnectionReady && host.rubyShowStageText(text) {
            return
        }
        let container = host.rubyContainerView
        if launcherBanner == nil || launcherBanner?.superview !== container {
            launcherBanner?.removeFromSuperview()
            #if os(tvOS)
            let banner = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
            #else
            let banner = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
            #endif
            banner.layer.cornerRadius = 18
            banner.clipsToBounds = true
            banner.isUserInteractionEnabled = false
            let label = UILabel()
            label.tag = 1
            label.numberOfLines = 2
            label.textAlignment = .center
            label.textColor = .white
            label.font = .systemFont(ofSize: 14 * Self.scale, weight: .semibold)
            label.translatesAutoresizingMaskIntoConstraints = false
            banner.contentView.addSubview(label)
            banner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(banner)
            #if os(tvOS)
            // Under the statistics capsule, which sits close to the top of the TV
            let bannerTop: CGFloat = 40
            #else
            let bannerTop: CGFloat = 12
            #endif
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: banner.contentView.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: banner.contentView.trailingAnchor, constant: -16),
                label.topAnchor.constraint(equalTo: banner.contentView.topAnchor, constant: 10),
                label.bottomAnchor.constraint(equalTo: banner.contentView.bottomAnchor, constant: -10),
                banner.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                banner.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: bannerTop),
                banner.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor, multiplier: 0.8),
            ])
            banner.alpha = 0
            launcherBanner = banner
            launcherLabel = label
            UIView.animate(withDuration: 0.3) { banner.alpha = 1 }
        }
        launcherLabel?.text = text
    }

    // MARK: - Guests

    private var guestsTimer: Timer?
    private var guestsRequestInFlight = false

    /// Every 2 s while this device streams a game on a Rubylight PC that offers guests
    @objc func startGuestsPolling() {
        guard guestsOn, guestsTimer == nil else { return }
        guestsTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshGuests()
        }
        refreshGuests()
    }

    @objc func stopGuestsPolling() {
        guestsTimer?.invalidate()
        guestsTimer = nil
    }

    private func refreshGuests() {
        guard let host, !guestsRequestInFlight, host.rubyConnectionReady else { return }
        guestsRequestInFlight = true
        host.rubyRequest("GET", path: "/session/guests", body: nil, timeout: 4) { [weak self] info, code, _ in
            guard let self else { return }
            self.guestsRequestInFlight = false
            guard code == 200, let info, self.guestsTimer != nil else {
                if code == 404 { self.stopGuestsPolling() }
                return
            }
            let waiting = (info["waiting"] as? [Any])?.isEmpty == false
            self.host?.rubyPrepareMenu(forGuests: waiting)
            self.host?.rubyMenu?.setGuests(info)
        }
    }

    /// ("approve" | "deny" | "kick" | "revoke" | "permission", guest id, permission or "")
    @objc func guestAction(_ action: String, guest guestId: String, permission: String) {
        let path = "/session/guests/\(action)"
        var body: [String: Any] = [:]
        // Guest ids are numbers on the wire when they look like numbers
        let scanner = Scanner(string: guestId)
        var numeric: Int64 = 0
        if scanner.scanInt64(&numeric) && scanner.isAtEnd {
            body["id"] = NSNumber(value: numeric)
        } else {
            body["id"] = guestId
        }
        if !permission.isEmpty { body["permission"] = permission }
        log("Guests: \(action) \(guestId) \(permission)")
        host?.rubyRequest("POST", path: path, body: body, timeout: 6) { [weak self] info, code, message in
            guard let self else { return }
            if code >= 200 && code < 300, let info {
                self.host?.rubyMenu?.setGuests(info)
            } else {
                self.log("Guest action \(action) failed (\(code)): \(message ?? "no answer")", warning: true)
                let alert = UIAlertController(title: "Couldn't Do That",
                                              message: (message?.isEmpty == false) ? message : "The PC didn't answer. Try again.",
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                self.host?.rubyPresentAlert(alert)
            }
        }
    }

    // MARK: - Quick Suspend

    private var quickSuspended = false
    private var quickSuspendBusy = false
    private var quickSuspendMenuSession = 0

    /// Plain English for why the PC won't suspend (Rubylight's message when it sends one)
    private static func quickSuspendReasonText(_ info: [String: Any]) -> String {
        if let message = info["message"] as? String, !message.isEmpty { return message }
        let reason = info["reason"] as? String ?? ""
        let texts = [
            "anti_cheat_detected": "Not with anti-cheat running",
            "guests_active": "Not while guests are playing",
            "coop_session": "Not in a co-op session",
            "disabled_for_app": "Turned off for this game on the PC",
            "no_owned_process": "The PC didn't start this game, so it can't suspend it",
            "protected_process": "The game runs as a protected process",
            "denylisted_process": "The PC never suspends this game",
            "not_owner": "Only the device that started the game can suspend it",
            "session_busy": "The PC is busy, try again in a moment",
            "no_session": "No game to suspend",
        ]
        return texts[reason] ?? "The PC can't suspend this game right now"
    }

    /// The button in ••• follows what the PC says: Quick Suspend, Suspended, or greyed with the reason
    private func applyQuickSuspendStatus(_ info: [String: Any]) {
        let state = info["state"] as? String ?? ""
        let menu = host?.rubyMenu
        if state == "suspended" || state == "resuming" {
            quickSuspended = state == "suspended"
            // Suspended: pressing it resumes the game without leaving the menu
            menu?.setQuickSuspend(["visible": true, "enabled": quickSuspended, "suspended": quickSuspended,
                                   "title": quickSuspended ? "Suspended" : "Resuming…"])
        } else if state == "ready" {
            quickSuspended = false
            menu?.setQuickSuspend(["visible": true, "enabled": true, "title": "Quick Suspend"])
        } else {
            // unavailable, or refused (the state is unchanged, so not suspended by this request): no button
            if state != "refused" { quickSuspended = false }
            menu?.setQuickSuspend(["visible": false])
        }
    }

    private func quickSuspendRequest(_ method: String, _ path: String,
                                     completion: @escaping ([String: Any]?, Int) -> Void) {
        host?.rubyRequest(method, path: path, body: method == "POST" ? [:] : nil, timeout: 6) { info, code, _ in
            completion(info, code)
        }
    }

    /// Opening ••• asks the PC how the game stands; with Quick Suspend on in Settings, it suspends it
    @objc func menuOpened() {
        guard let host else { return }
        guard quickSuspendOn, host.rubyMenu != nil else {
            host.rubyMenu?.setQuickSuspend(["visible": false])
            return
        }
        quickSuspendMenuSession += 1
        let session = quickSuspendMenuSession
        let automatic = UserDefaults.standard.bool(forKey: "StarlightQuickSuspendAuto")
        quickSuspendRequest("GET", "/session/suspend") { [weak self] info, code in
            guard let self, let host = self.host else { return }
            guard session == self.quickSuspendMenuSession, host.rubyMenuVisible else { return }
            guard code == 200, let info else {
                host.rubyMenu?.setQuickSuspend(["visible": false])
                return
            }
            self.applyQuickSuspendStatus(info)
            let state = info["state"] as? String
            if automatic && state == "ready" {
                self.log("Quick Suspend: suspending as the menu opens")
                self.quickSuspendNow()
            } else if automatic && state != "suspended" && state != "resuming" {
                // The menu opens as usual; a card says why the game keeps running
                self.log("Quick Suspend: not suspending (\(info["reason"].map { "\($0)" } ?? "(null)"))")
                host.rubyMenu?.showNotice("Game not suspended: \(Self.quickSuspendReasonText(info))")
            }
        }
    }

    @objc func quickSuspendNow() {
        if quickSuspendBusy { return }
        if quickSuspended {
            resumeFromMenu()
            return
        }
        quickSuspendBusy = true
        host?.rubyMenu?.setQuickSuspend(["visible": true, "enabled": false, "title": "Suspending…"])
        let session = quickSuspendMenuSession
        quickSuspendRequest("POST", "/session/suspend") { [weak self] answer, code in
            guard let self else { return }
            self.quickSuspendBusy = false
            let info = answer ?? ["state": "refused", "reason": code == 403 ? "not_owner" : ""]
            self.log("Quick Suspend: suspend answered \(code) \(info["state"].map { "\($0)" } ?? "(null)") \(info["reason"].map { "\($0)" } ?? "(null)")")
            let suspended = (info["state"] as? String) == "suspended"
            if suspended { self.quickSuspended = true }
            guard let host = self.host, session == self.quickSuspendMenuSession, host.rubyMenuVisible else {
                // The menu closed meanwhile: back to the game
                if suspended { self.quickResume() }
                return
            }
            self.applyQuickSuspendStatus(info)
            if !suspended {
                host.rubyMenu?.showNotice("Game not suspended: \(Self.quickSuspendReasonText(info))")
            }
        }
    }

    /// Back from the menu to the game: a game suspended from here (or already suspended) carries on.
    /// Stop Streaming, Quit and the stream ending otherwise leave it as it is.
    @objc func menuClosed() {
        quickSuspendMenuSession += 1
        guard quickSuspendOn, quickSuspended, !(host?.rubyLeavingStream ?? false) else { return }
        quickResume()
    }

    /// Suspended pressed in the menu: the game resumes and the menu stays open (Quick Suspend again after)
    private func resumeFromMenu() {
        quickSuspendBusy = true
        quickSuspended = false
        host?.rubyMenu?.setQuickSuspend(["visible": true, "enabled": false, "title": "Resuming…"])
        let session = quickSuspendMenuSession
        log("Quick Suspend: resuming from the menu")
        quickSuspendRequest("POST", "/session/resume") { [weak self] answer, code in
            guard let self else { return }
            self.quickSuspendBusy = false
            self.log("Quick Suspend: resume answered \(code) \(answer?["state"].map { "\($0)" } ?? "(null)")")
            guard let host = self.host, session == self.quickSuspendMenuSession, host.rubyMenuVisible else { return }
            // What the PC says now (ready again, or still suspended if the resume failed)
            self.quickSuspendRequest("GET", "/session/suspend") { [weak self] info, code in
                guard let self, let host = self.host, session == self.quickSuspendMenuSession, host.rubyMenuVisible else { return }
                if code == 200, let info { self.applyQuickSuspendStatus(info) }
                else { host.rubyMenu?.setQuickSuspend(["visible": false]) }
            }
        }
    }

    private func quickResume() {
        quickSuspended = false
        log("Quick Suspend: resuming the game")
        quickSuspendRequest("POST", "/session/resume") { [weak self] info, code in
            self?.log("Quick Suspend: resume answered \(code) \(info?["state"].map { "\($0)" } ?? "(null)")")
        }
    }
}
