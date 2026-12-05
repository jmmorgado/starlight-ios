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
    static let accent = Color(red: 1.0, green: 0.773, blue: 0.239)            // #FFC53D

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
    static let onArtSecondary = Color.white.opacity(0.72)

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
