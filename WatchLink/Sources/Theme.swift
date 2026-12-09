import SwiftUI
import UIKit
import CoreText

// Colors, type and shapes follow the design-system tokens (ink neutrals,
// single violet accent, functional colors for status). Dark surfaces only:
// this app is read at a glance in a car.

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum Palette {
    static let bg            = Color(hex: 0x111313) // ink-950
    static let surface       = Color(hex: 0x1C1F1F) // ink-900
    static let surfaceRaised = Color(hex: 0x2A2E2E) // ink-800
    static let border        = Color(hex: 0x3C4141) // ink-700
    static let textPrimary   = Color.white
    static let textSecondary = Color(hex: 0xAEB3B3) // ink-300
    static let textMuted     = Color(hex: 0x8A9090) // ink-400
    static let accent        = Color(hex: 0x8C14FC) // violet-500
    static let accentBright  = Color(hex: 0xA435FF) // violet-bright
    static let positive      = Color(hex: 0x12A150)
    static let caution       = Color(hex: 0xE8950C)
    static let lowYellow     = Color(hex: 0xE3C93B) // terminal's LOW yellow
    static let negative      = Color(hex: 0xE1453F)
    static let info          = Color(hex: 0x2A6CF0)
}

enum Radius {
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
}

enum Fonts {
    /// Registers any .ttf/.otf shipped in the bundle. The build downloads
    /// Space Grotesk, Hanken Grotesk and Space Mono; if that step failed the
    /// app falls back to the system font, so it never breaks.
    static func registerBundled() {
        for ext in ["ttf", "otf"] {
            for sub in [nil, "Fonts"] as [String?] {
                for url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: sub) ?? [] {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
            }
        }
    }

    private static func has(_ family: String) -> Bool {
        UIFont.familyNames.contains(family)
    }

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        has("Space Grotesk") ? Font.custom("Space Grotesk", size: size).weight(weight)
                             : Font.system(size: size, weight: weight)
    }

    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        has("Hanken Grotesk") ? Font.custom("Hanken Grotesk", size: size).weight(weight)
                              : Font.system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        has("Space Mono") ? Font.custom("Space Mono", size: size).weight(weight)
                          : Font.system(size: size, weight: weight, design: .monospaced)
    }
}

/// Uppercase eyebrow label (12pt bold, wide tracking, muted).
struct Eyebrow: View {
    let text: String
    var color: Color = Palette.textMuted
    var body: some View {
        Text(text.uppercased())
            .font(Fonts.body(12, .bold))
            .tracking(1.9)
            .foregroundColor(color)
    }
}

/// Card surface: ink-900, 1px ink-700 border, 16pt radius, 20pt padding.
struct CardStyle: ViewModifier {
    var tint: Color? = nil
    func body(content: Content) -> some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .fill(Palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .stroke(tint ?? Palette.border, lineWidth: tint == nil ? 1 : 2)
            )
    }
}

extension View {
    func card(tint: Color? = nil) -> some View { modifier(CardStyle(tint: tint)) }
}

/// Pill badge with a leading dot, tinted by a functional color.
struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(Fonts.body(12, .bold))
                .foregroundColor(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.16)))
    }
}
