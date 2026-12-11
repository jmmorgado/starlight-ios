//
//  TrailerPlayer.swift
//  Starlight (shared)
//
//  A trailer behind a game (Apple TV: the carousel and the game page): Steam's first featured trailer, with
//  sound, and its video layer. Also whether the app is in front, which trailers wait for.
//

import AVFoundation
import Combine
import SwiftUI
import UIKit

/// The app is in front (scenePhase stays inactive under UIKit's life cycle, so it can't tell)
final class AppActivity: ObservableObject {
    static let shared = AppActivity()
    @Published private(set) var active = true

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.active = true
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.active = false
        }
    }
}

final class TrailerPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var playing = false
    private var endObserver: Any?
    private var statusObserver: NSKeyValueObservation?

    init() {
        player.isMuted = false
        player.actionAtItemEnd = .pause
        statusObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async { self?.playing = player.timeControlStatus == .playing }
        }
    }

    func play(_ url: URL, onEnd: @escaping () -> Void) {
        let item = AVPlayerItem(url: url)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item,
                                                             queue: .main) { _ in onEnd() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        player.replaceCurrentItem(with: item)
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        playing = false
    }
}

/// The trailer's video layer (fills its frame)
struct TrailerPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.playerLayer.player = player
    }
}
