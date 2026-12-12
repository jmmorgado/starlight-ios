//
//  TVStreamHUD.swift
//  Starlight (Apple TV)
//
//  The stream's statistics on Apple TV: the same capsule as on iPhone and iPad (StarlightStreamHUD.swift),
//  sized for the TV and at the top centre, inside the TV's safe area: status dot + latency · fps · network
//  drops · resolution · codec. Same Objective-C interface, so the stream code shows it the same way; it
//  never takes focus (hidden with Hide Statistics in the stream menu).
//

import SwiftUI
import UIKit

@objc(StarlightStreamHUD)
final class TVStreamHUD: NSObject {
    /// Same names as on iPhone; nothing moves to make room for it on the TV
    /// From the top of the screen, outside the TV's safe area (closer to the top, as asked; TVs that crop the
    /// picture's edges would cut it, which is why the Rubylight notice goes under it)
    @objc static let topMargin: CGFloat = 28
    @objc static let capsuleHeight: CGFloat = 52
    @objc static let reservedHeight: CGFloat = 0

    private let model = TVStreamHUDModel()
    private lazy var host: UIHostingController<TVStreamHUDView> = {
        let host = UIHostingController(rootView: TVStreamHUDView(model: model))
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return host
    }()

    /// Full-size and transparent, over the stream
    @objc var view: UIView { host.view }

    /// Not used on the TV (there's no ✕ to press): Hide Statistics is in the stream menu
    @objc var onClose: (() -> Void)?
    @objc var showsClose = false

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

final class TVStreamHUDModel: ObservableObject {
    @Published var rtt: Int?
    @Published var fps: Double = 0
    @Published var drop: Double = 0
    @Published var width = 0
    @Published var height = 0
    @Published var codec = ""
    @Published var hasValues = false

    var parts: [String] {
        var list = [rtt.map { "\($0) ms" } ?? "– ms",
                    String(format: "%.0f fps", fps),
                    String(format: drop < 10 ? "%.1f%% drop" : "%.0f%% drop", drop)]
        if width > 0 && height > 0 { list.append(Self.resolution(width, height)) }
        if !codec.isEmpty { list.append(codec) }
        return list
    }

    /// 4K, 1440p, 1080p… (as people say them on a TV), or the size when it's another shape
    static func resolution(_ width: Int, _ height: Int) -> String {
        switch (width, height) {
        case (3840, 2160): return "4K"
        case (2560, 1440): return "1440p"
        case (1920, 1080): return "1080p"
        case (1280, 720): return "720p"
        default: return "\(width)×\(height)"
        }
    }

    /// Latency colour: < 20 ms good, 20–40 ms medium, > 40 ms bad (as on iPhone)
    var dotColor: Color {
        guard let rtt = rtt else { return .gray }
        if rtt < 20 { return .green }
        if rtt <= 40 { return .yellow }
        return .red
    }
}

struct TVStreamHUDView: View {
    @ObservedObject var model: TVStreamHUDModel

    var body: some View {
        VStack {
            if model.hasValues {
                capsule
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }
            Spacer(minLength: 0)
        }
        .padding(.top, TVStreamHUD.topMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 0.35), value: model.hasValues)
    }

    private var capsule: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(model.dotColor)
                .frame(width: 12, height: 12)
            ForEach(Array(model.parts.enumerated()), id: \.offset) { index, part in
                if index > 0 {
                    Text("·").foregroundStyle(.secondary)
                }
                Text(part)
                    .monospacedDigit()
            }
        }
        .font(.system(size: 22, weight: .medium))
        .foregroundStyle(.white)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 24)
        .frame(height: TVStreamHUD.capsuleHeight)
        .modifier(TVHUDGlass())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Stream statistics")
    }
}

/// Liquid Glass on tvOS 26, a dark material before
private struct TVHUDGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(tvOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
    }
}
