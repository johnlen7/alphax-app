// AlphaX — First-launch disclaimer screen
// Shows once before login. Uses @AppStorage to track acceptance.
// Responsive for iPhone portrait/landscape + iPad.

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct DisclaimerView: View {
    let onAccept: () -> Void

    @Environment(\.horizontalSizeClass) private var hSizeClass

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            #if canImport(UIKit)
            let screenBounds = UIScreen.main.bounds
            #else
            let screenBounds = CGRect(x: 0, y: 0, width: w, height: h)
            #endif
            let isPortrait = h > w
            let isCompact = hSizeClass == .compact
            let isLandscapePhone = isCompact && !isPortrait
            let isPad = isPadDevice

            let cardMaxWidth: CGFloat = isLandscapePhone
                ? min(480, w * 0.65)
                : (isPad ? min(560, w * 0.6) : min(440, w - AlphaXSpacing.lg * 2))

            let logoH: CGFloat = {
                if isLandscapePhone { return min(60, h * 0.18) }
                if isPad { return min(80, min(w, h) * 0.10) }
                return min(80, h * 0.10)
            }()

            ZStack {
                disclaimerBackground(
                    width: screenBounds.width,
                    height: screenBounds.height
                )

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: isLandscapePhone ? AlphaXSpacing.md : AlphaXSpacing.xl)

                        // Logo
                        Image("logo_alphax")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: logoH)
                            .padding(.bottom, isLandscapePhone ? AlphaXSpacing.sm : AlphaXSpacing.lg)

                        // Disclaimer card
                        disclaimerCard(cardMaxWidth: cardMaxWidth, isLandscapePhone: isLandscapePhone)

                        Spacer(minLength: isLandscapePhone ? AlphaXSpacing.md : AlphaXSpacing.xl)
                    }
                    .padding(.horizontal, AlphaXSpacing.lg)
                    .frame(maxWidth: .infinity, minHeight: h, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Background

    @ViewBuilder
    private func disclaimerBackground(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            // Base dark gradient
            LinearGradient(
                colors: [
                    Color.alphaXBgDark,
                    Color.alphaXGrad2,
                    Color.alphaXBgMid
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Purple ambient glow
            RadialGradient(
                colors: [
                    Color.alphaXGrad4.opacity(0.3),
                    Color.alphaXGrad3.opacity(0.12),
                    Color.clear
                ],
                center: .center,
                startRadius: min(width, height) * 0.05,
                endRadius: max(width, height) * 0.7
            )

            // Vignette for depth
            LinearGradient(
                colors: [
                    Color.alphaXBgDark.opacity(0.4),
                    Color.clear,
                    Color.alphaXBgDark.opacity(0.6)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: width, height: height)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Disclaimer Card

    private func disclaimerCard(cardMaxWidth: CGFloat, isLandscapePhone: Bool) -> some View {
        VStack(spacing: isLandscapePhone ? AlphaXSpacing.sm : AlphaXSpacing.md) {
            // Shield icon + heading
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: isLandscapePhone ? 28 : 36))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.alphaXLoginGrad1, Color.alphaXLoginGrad2],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(.top, isLandscapePhone ? AlphaXSpacing.xs : AlphaXSpacing.sm)

            Text(String(localized: "disclaimer.heading"))
                .font(.alphaXH3)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            // Body paragraphs
            VStack(alignment: .leading, spacing: isLandscapePhone ? AlphaXSpacing.xs : AlphaXSpacing.sm) {
                Text(String(localized: "disclaimer.body_1"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.88))

                Text(String(localized: "disclaimer.body_2"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.88))

                Text(String(localized: "disclaimer.body_3"))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.88))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, AlphaXSpacing.xs)

            // Agree prefix
            Text(String(localized: "disclaimer.agree_prefix"))
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.top, isLandscapePhone ? 2 : AlphaXSpacing.xs)

            // Accept button
            AlphaXButton(
                title: String(localized: "disclaimer.accept"),
                action: onAccept
            )
            .padding(.top, isLandscapePhone ? 2 : AlphaXSpacing.xs)
        }
        .padding(isLandscapePhone ? AlphaXSpacing.md : AlphaXSpacing.xl)
        .frame(maxWidth: cardMaxWidth)
        .background(disclaimerCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 16, x: 0, y: 8)
    }

    private var disclaimerCardBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.alphaXBgDark.opacity(0.85))

            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.alphaXBgMid.opacity(0.28),
                            Color.black.opacity(0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }
}

private extension DisclaimerView {
    var isPadDevice: Bool {
        #if canImport(UIKit)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }
}

#Preview {
    DisclaimerView(onAccept: {})
}
