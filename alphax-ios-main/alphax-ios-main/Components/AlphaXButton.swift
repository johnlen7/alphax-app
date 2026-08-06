// AlphaX — Primary button (gold gradient)
// SwiftUI, dark mode only

import SwiftUI

struct AlphaXButton: View {
    let title: String
    let action: () -> Void
    var isEnabled: Bool = true

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.alphaXBodyBold)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AlphaXSpacing.lg + 2)
                .background(
                    LinearGradient(
                        colors: [Color.alphaXGold, Color.alphaXGoldGlow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.26), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(color: Color.alphaXGold.opacity(0.45), radius: 10, x: 0, y: 5)
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.6)
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
