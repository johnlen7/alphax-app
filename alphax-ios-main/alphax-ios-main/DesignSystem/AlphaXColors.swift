// AlphaX — Design System: Colors
// iOS 15+, iPadOS 15+, tvOS 15+

import SwiftUI

extension Color {
    // Accent — rich metallic purple from logo
    static let alphaXAccent = Color(red: 123 / 255, green: 47 / 255, blue: 212 / 255)  // #7B2FD4

    // Gold — from the "X" in logo — CTAs, highlights
    static let alphaXGold = Color(red: 255 / 255, green: 215 / 255, blue: 0 / 255)      // #FFD700
    static let alphaXGoldGlow = Color(red: 232 / 255, green: 149 / 255, blue: 0 / 255)  // #E89500

    // Backgrounds
    static let alphaXBgDark = Color(red: 10 / 255, green: 7 / 255, blue: 20 / 255)      // #0A0714
    static let alphaXBgMid  = Color(red: 21 / 255, green: 15 / 255, blue: 40 / 255)     // #150F28

    // Cards — purple translucent
    static let alphaXCard = Color(red: 123 / 255, green: 47 / 255, blue: 212 / 255).opacity(0.65)
    static let alphaXCardHover = Color(red: 155 / 255, green: 64 / 255, blue: 255 / 255).opacity(0.80)
    static let alphaXCardBorder = Color(red: 168 / 255, green: 85 / 255, blue: 247 / 255).opacity(0.25)

    // Login CTA gradient
    static let alphaXLoginGrad1 = Color(red: 123 / 255, green: 47 / 255, blue: 212 / 255)  // #7B2FD4
    static let alphaXLoginGrad2 = Color(red: 90 / 255, green: 30 / 255, blue: 158 / 255)    // #5A1E9E

    // Selection gradient (categories, channels)
    static let alphaXSelectGrad = Color(red: 90 / 255, green: 30 / 255, blue: 158 / 255)    // #5A1E9E

    // List item background
    static let alphaXListItemBg = Color(red: 24 / 255, green: 19 / 255, blue: 42 / 255)     // #18132A

    // Background gradient
    static let alphaXGrad1 = Color(red: 13 / 255, green: 8 / 255, blue: 24 / 255)    // #0D0818
    static let alphaXGrad2 = Color(red: 45 / 255, green: 20 / 255, blue: 80 / 255)    // #2D1450
    static let alphaXGrad3 = Color(red: 74 / 255, green: 32 / 255, blue: 128 / 255)   // #4A2080
    static let alphaXGrad4 = Color(red: 107 / 255, green: 63 / 255, blue: 160 / 255)  // #6B3FA0

    // Purple ambient glow — logo-inspired radial effects
    static let alphaXPurpleGlow = Color(red: 107 / 255, green: 63 / 255, blue: 160 / 255).opacity(0.40)

    // Badge — replaces hardcoded Color.blue for "new" badges
    static let alphaXBadge = Color(red: 123 / 255, green: 47 / 255, blue: 212 / 255)  // #7B2FD4

    // Rating badge — replaces hardcoded Color.yellow
    static let alphaXRatingBadge = Color(red: 255 / 255, green: 215 / 255, blue: 0 / 255)  // #FFD700

    // Splash/Activation gradient bottom
    static let alphaXSplashGradBottom = Color(red: 28 / 255, green: 18 / 255, blue: 52 / 255)  // #1C1234
}
