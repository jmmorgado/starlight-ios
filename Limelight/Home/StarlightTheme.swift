//
//  StarlightTheme.swift
//  Starlight
//
//  Design system tokens (the "Starlight" design system): colours, corner radii and
//  type that follows Dynamic Type. Use these instead of literal colours and sizes.
//

import SwiftUI
import UIKit

// MARK: - Colours

enum SL {
    /// The Starlight gold: system tint, selected tab, achievement bars, rare achievements
    static let accent = Color(red: 0.86, green: 0.72, blue: 0.42)             // #DBB86B

    /// PC online, game running, good latency
    static let statusOnline = Color(red: 0.188, green: 0.820, blue: 0.345)    // #30D158
    /// PC not paired, warnings, medium latency
    static let statusWarn = Color(red: 1.0, green: 0.624, blue: 0.039)        // #FF9F0A
    /// Stream errors, bad latency
    static let statusOffline = Color(red: 1.0, green: 0.271, blue: 0.227)     // #FF453A
    /// PC offline, metadata (≥ 4.5:1 on black)
    static let labelSecondary = Color(red: 0.604, green: 0.604, blue: 0.627)  // #9A9AA0

    /// Text and icons over artwork (always on a dark scrim)
    static let onArt = Color.white
    /// Status on cards and posters ("12 hr ago", "310 h played")
    static let onArtSecondary = Color.white.opacity(0.85)
    /// Quieter lines over artwork (the carousel's achievements)
    static let onArtMuted = Color.white.opacity(0.6)
    /// The "off" part of the controller symbols over artwork (not for text)
    static let onArtTertiary = Color.white.opacity(0.38)

    // MARK: Corner radii
    /// Home shelf cards
    static let radiusCard: CGFloat = 18
    /// Library and Search covers
    static let radiusPoster: CGFloat = 14
}

// MARK: - Type that follows Dynamic Type

extension View {
    /// The system font at `size` points for the default text size, scaled with the user's
    /// text size setting like the text style it sits closest to (or `relativeTo`).
    /// Use it in place of `.font(.system(size:weight:design:))`.
    func slFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
                monospacedDigits: Bool = false, relativeTo style: UIFont.TextStyle? = nil) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design,
                                  monospacedDigits: monospacedDigits,
                                  style: style ?? ScaledSystemFont.closestStyle(to: size)))
    }
}

struct ScaledSystemFont: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let monospacedDigits: Bool
    let style: UIFont.TextStyle

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: Self.category(for: dynamicTypeSize))
        let scaled = UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits)
        let base = Font.system(size: scaled, weight: weight, design: design)
        return content.font(monospacedDigits ? base.monospacedDigit() : base)
    }

    /// The text style whose default size is nearest, so each size grows at the system's rate
    static func closestStyle(to size: CGFloat) -> UIFont.TextStyle {
        switch size {
        case 34...: return .largeTitle
        case 28..<34: return .title1
        case 22..<28: return .title2
        case 20..<22: return .title3
        case 17..<20: return .body
        case 16..<17: return .callout
        case 15..<16: return .subheadline
        case 13..<15: return .footnote
        case 12..<13: return .caption1
        default: return .caption2
        }
    }

    private static func category(for size: DynamicTypeSize) -> UIContentSizeCategory {
        switch size {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

// MARK: - Controller support (Steam)

enum SteamControllerSupport: String {
    case full, partial, none

    var label: String {
        switch self {
        case .full: return "Full Controller Support"
        case .partial: return "Partial Controller Support"
        case .none: return "Keyboard Only"
        }
    }
}

/// Steam's scheme: white = supported, grey = not. Full: the controller in white. Partial: the same controller,
/// left half white and right half grey. None: a grey keyboard. Sized like the text beside it.
struct ControllerSupportSymbol: View {
    let support: SteamControllerSupport
    var size: CGFloat = 13
    var on: Color = SL.onArt
    var off: Color = SL.onArtTertiary

    var body: some View {
        Group {
            switch support {
            case .full:
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(on)
            case .partial:
                ZStack {
                    Image(systemName: "gamecontroller.fill")
                        .foregroundStyle(off)
                    Image(systemName: "gamecontroller.fill")
                        .foregroundStyle(on)
                        .mask(
                            GeometryReader { geo in
                                Rectangle()
                                    .frame(width: geo.size.width / 2)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        )
                }
            case .none:
                Image(systemName: "keyboard")
                    .foregroundStyle(off)
            }
        }
        .slFont(size, weight: .semibold)
        .accessibilityElement()
        .accessibilityLabel(support.label)
    }
}

/// Game page: the symbol and its text in a glass capsule
struct ControllerSupportBadge: View {
    let support: SteamControllerSupport

    var body: some View {
        HStack(spacing: 6) {
            ControllerSupportSymbol(support: support, size: 13)
            Text(support.label)
                .slFont(12, weight: .semibold)
                .foregroundStyle(SL.onArt)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassCapsule()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Liquid Glass

extension View {
    /// Starlight's one glass: Liquid Glass on iOS 26, a material before. `interactive` reacts to touches (buttons),
    /// `clear` is the most transparent variant, and `tint` darkens or colours it (also the material before iOS 26).
    @ViewBuilder
    func slGlass<S: Shape>(_ shape: S, interactive: Bool = false, clear: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(SLGlassStyle.make(interactive: interactive, clear: clear, tint: tint), in: shape)
        } else if let tint = tint {
            self.background(shape.fill(tint).background(.ultraThinMaterial, in: shape))
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

@available(iOS 26.0, *)
private enum SLGlassStyle {
    static func make(interactive: Bool, clear: Bool, tint: Color?) -> Glass {
        var glass: Glass = clear ? .clear : .regular
        if let tint = tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}
