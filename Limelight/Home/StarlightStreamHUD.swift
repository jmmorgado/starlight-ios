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
    /// Where the ✕ is, in window coordinates (the only place that takes touches)
    var closeFrame: CGRect = .null
    var onClose: (() -> Void)?

    var text: String {
        var parts: [String] = []
        parts.append(rtt.map { "\($0) ms" } ?? "– ms")
        parts.append(String(format: "%.0f fps", fps))
        parts.append(String(format: drop < 10 ? "%.1f%% drop" : "%.0f%% drop", drop))
        if width > 0 && height > 0 { parts.append("\(width)×\(height)") }
        if !codec.isEmpty { parts.append(codec) }
        return parts.joined(separator: " · ")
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
        VStack {
            if model.hasValues {
                capsule
                    .padding(.top, StarlightStreamHUD.topMargin)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var capsule: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.dotColor)
                .frame(width: 8, height: 8)
            Text(model.text)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if model.showsClose {
                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 1, height: 16)
                Button {
                    model.onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SL.labelSecondary)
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
        .padding(.leading, 14)
        .padding(.trailing, model.showsClose ? 4 : 14)
        .frame(height: StarlightStreamHUD.capsuleHeight)
        .modifier(StreamHUDGlass())
        .accessibilityElement(children: .contain)
    }
}

/// Dark Liquid Glass (iOS 26), material before: the game behind it can be anything
private struct StreamHUDGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(.black.opacity(0.45)), in: Capsule())
        } else {
            content.background(Capsule().fill(.ultraThinMaterial))
                .background(Capsule().fill(Color.black.opacity(0.35)))
        }
    }
}
