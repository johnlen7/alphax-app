import SwiftUI

#if os(tvOS)
struct FocusableCardModifier: ViewModifier {
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .scaleEffect(isFocused ? 1.05 : 1)
            .shadow(color: .black.opacity(isFocused ? 0.55 : 0.3), radius: isFocused ? 14 : 8, x: 0, y: isFocused ? 8 : 4)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.alphaXGold.opacity(isFocused ? 0.9 : 0), lineWidth: 2)
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}

extension View {
    func alphaXFocusableCard() -> some View {
        modifier(FocusableCardModifier())
    }
}
#else
extension View {
    func alphaXFocusableCard() -> some View {
        self
    }
}
#endif
