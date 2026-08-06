// AlphaX — Trial countdown banner.
//
// Slim strip pinned to the top of the main content during the 7-day free
// trial. Tap → reopens the Paywall so the user can purchase early.
//
// Hidden when the user is unlocked (IAP or paired) or when the trial has
// expired (in which case ActivationGate locks the whole app and the Paywall
// is shown instead).

import SwiftUI

struct TrialBannerView: View {
    let daysLeft: Int
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AlphaXSpacing.sm) {
                Image(systemName: "clock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.alphaXGold)

                Text(headline)
                    .font(.alphaXCaption)
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer(minLength: AlphaXSpacing.sm)

                Text(String(localized: "trial.banner.cta"))
                    .font(.alphaXCaption)
                    .foregroundColor(.white)
                    .padding(.vertical, 4)
                    .padding(.horizontal, AlphaXSpacing.sm)
                    .background(
                        Capsule()
                            .fill(Color.alphaXAccent.opacity(0.8))
                    )
            }
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(
                Color.black.opacity(0.55)
                    .background(.ultraThinMaterial)
            )
            .overlay(
                Rectangle()
                    .fill(Color.alphaXGold.opacity(0.4))
                    .frame(height: 1),
                alignment: .bottom
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(headline)
        .accessibilityHint(String(localized: "trial.banner.cta"))
    }

    private var headline: String {
        if daysLeft == 1 {
            return String(localized: "trial.banner.last_day")
        }
        return String(format: String(localized: "trial.banner.days_left_format"), daysLeft)
    }
}
