//
//  StarlightStreamHUD.swift
//  Starlight
//
//  The stream's statistics as a Liquid Glass capsule at the top centre (design system: StreamHUD):
//  status dot + latency · fps · network drops · resolution · codec, and a small ✕ that hides it
//  (like Hide Statistics in the stream menu). Only the ✕ takes touches; the rest reach the game.
//

import SwiftUI
import UIKit

@objc(StarlightStreamHUD)
final class StarlightStreamHUD: NSObject {
    /// Room the HUD takes at the top, below the safe area: 12 pt margin + 32 pt capsule … the ••• and the
    /// on-screen controller's top rows move down by `reservedHeight` (capsule + 8 pt) while it shows
    @objc static let topMargin: CGFloat = 12
    @objc static let capsuleHeight: CGFloat = 32
    @objc static let reservedHeight: CGFloat = 40

    private let model = StreamHUDModel()
    private lazy var container: StreamHUDContainerView = {
        let host = UIHostingController(rootView: StreamHUDView(model: model))
        host.view.backgroundColor = .clear
        let view = StreamHUDContainerView(model: model, content: host.view)
        hostingController = host
        return view
    }()
    private var hostingController: UIHostingController<StreamHUDView>?

    /// Full-size and transparent: add it over the stream (the TV's window in Second Screen)
    @objc var view: UIView { container }

    /// The ✕ was tapped
    @objc var onClose: (() -> Void)? {
        get { model.onClose }
        set { model.onClose = newValue }
    }

    /// No ✕ where it can't be touched (the HUD on the TV in Second Screen)
    @objc var showsClose: Bool {
        get { model.showsClose }
        set { model.showsClose = newValue }
    }

    /// New values from StreamManager.getStatsValues (nil keeps the last ones)
    @objc func update(_ values: [String: Any]?) {
        guard let values = values else { return }
        model.rtt = (values["rtt"] as? NSNumber)?.intValue
        model.fps = (values["fps"] as? NSNumber)?.doubleValue ?? 0
        model.drop = (values["drop"] as? NSNumber)?.doubleValue ?? 0
        model.width = (values["width"] as? NSNumber)?.intValue ?? 0
        model.height = (values["height"] as? NSNumber)?.intValue ?? 0
        model.codec = values["codec"] as? String ?? ""
        model.hasValues = true
    }
}

final class StreamHUDModel: ObservableObject {
    @Published var rtt: Int?
    @Published var fps: Double = 0
    @Published var drop: Double = 0
    @Published var width = 0
    @Published var height = 0
    @Published var codec = ""
    @Published var hasValues = false
    @Published var showsClose = true
    /// The ✕ was tapped: the capsule compacts and goes (then `onClose`)
    @Published var collapsed = false
    @Published var visible = true
    /// Widest each changing number has been this session: the capsule never shrinks and grows again as
    /// they change (only when a number needs more room). Fixed parts (resolution, codec) take what they need.
    private var widths: [String: Int] = [:]
    /// Where the ✕ is, in window coordinates (the only place that takes touches)
    var closeFrame: CGRect = .null
    var onClose: (() -> Void)?

    var text: String {
        var parts: [String] = []
        parts.append(padded("rtt", rtt.map { "\($0)" } ?? "–") + " ms")
        parts.append(padded("fps", String(format: "%.0f", fps)) + " fps")
        parts.append(padded("drop", String(format: drop < 10 ? "%.1f" : "%.0f", drop)) + "% drop")
        if width > 0 && height > 0 { parts.append("\(width)×\(height)") }
        if !codec.isEmpty { parts.append(codec) }
        return parts.joined(separator: " · ")
    }

    /// Right-aligned in the widest it has been (monospaced, so a space is as wide as a digit).
    /// Called while the view body is computed, so it only records widths (no published change).
    private func padded(_ key: String, _ value: String) -> String {
        let width = max(widths[key] ?? 0, value.count)
        widths[key] = width
        return String(repeating: " ", count: width - value.count) + value
    }

    /// Latency colour: < 20 ms good, 20–40 ms medium, > 40 ms bad
    var dotColor: Color {
        guard let rtt = rtt else { return SL.labelSecondary }
        if rtt < 20 { return SL.statusOnline }
        if rtt <= 40 { return SL.statusWarn }
        return SL.statusOffline
    }
}

/// Passes every touch through except those on the ✕
final class StreamHUDContainerView: UIView {
    private let model: StreamHUDModel

    init(model: StreamHUDModel, content: UIView) {
        self.model = model
        super.init(frame: .zero)
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.frame = bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard model.showsClose, !isHidden, !model.closeFrame.isNull,
              model.closeFrame.insetBy(dx: -10, dy: -8).contains(convert(point, to: nil)) else { return nil }
        return super.hitTest(point, with: event)
    }
}

struct StreamHUDView: View {
    @ObservedObject var model: StreamHUDModel

    var body: some View {
        StreamHUDGlassContainer {
            VStack {
                if model.hasValues && model.visible {
                    capsule
                        .padding(.top, StarlightStreamHUD.topMargin)
                        .modifier(StreamHUDTransition())
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.collapsed)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: model.visible)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: model.hasValues)
    }

    private var capsule: some View {
        HStack(spacing: 8) {
            if !model.collapsed {
                Circle()
                    .fill(model.dotColor)
                    .frame(width: 8, height: 8)
                    .transition(.opacity)
                Text(model.text)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 2)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity)
                if model.showsClose {
                    Rectangle()
                        .fill(.white.opacity(0.22))
                        .frame(width: 1, height: 16)
                        .transition(.opacity)
                }
            }
            if model.showsClose {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide statistics")
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { model.closeFrame = geo.frame(in: .global) }
                            .onChange(of: geo.frame(in: .global)) { model.closeFrame = $0 }
                    }
                )
            }
        }
        .padding(.leading, model.collapsed ? 4 : 14)
        .padding(.trailing, model.showsClose ? 4 : 14)
        .frame(height: StarlightStreamHUD.capsuleHeight)
        .modifier(StreamHUDGlass())
        .accessibilityElement(children: .contain)
    }

    /// Compacts into the ✕ (the glass shape follows natively), then dematerializes; Hide Statistics after that
    private func close() {
        model.closeFrame = .null
        model.collapsed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            model.visible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            model.onClose?()
        }
    }
}

/// iOS 26: the Liquid Glass group, so the capsule morphs as it compacts and materializes in and out
private struct StreamHUDGlassContainer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer { content }
        } else {
            content
        }
    }
}

/// Appears and goes with the system's glass materialize; earlier versions fade and scale
private struct StreamHUDTransition: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffectTransition(.materialize)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
        } else {
            content.transition(.opacity.combined(with: .scale(scale: 0.6)))
        }
    }
}

/// The same Liquid Glass as the stream menu's ••• (iOS 26); a material before
private struct StreamHUDGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
    }
}
