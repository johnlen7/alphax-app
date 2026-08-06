import SwiftUI

struct AlphaXCard<Content: View>: View {
    let action: (() -> Void)?
    let content: Content
    var isSelected: Bool = false
    var cornerRadius: CGFloat = 18
    var contentPadding: CGFloat = AlphaXSpacing.xl
    var accessibilityLabel: String?
    var shadowColor: Color = .black.opacity(0.4)
    var shadowRadius: CGFloat = 8
    var shadowX: CGFloat = 0
    var shadowY: CGFloat = 4

    init(
        action: (() -> Void)? = nil,
        isSelected: Bool = false,
        cornerRadius: CGFloat = 18,
        contentPadding: CGFloat = AlphaXSpacing.xl,
        accessibilityLabel: String? = nil,
        shadowColor: Color = .black.opacity(0.4),
        shadowRadius: CGFloat = 8,
        shadowX: CGFloat = 0,
        shadowY: CGFloat = 4,
        @ViewBuilder content: () -> Content
    ) {
        self.action = action
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
        self.contentPadding = contentPadding
        self.accessibilityLabel = accessibilityLabel
        self.shadowColor = shadowColor
        self.shadowRadius = shadowRadius
        self.shadowX = shadowX
        self.shadowY = shadowY
        self.content = content()
    }

    var body: some View {
        let cardBody = content
            .padding(contentPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    Color.alphaXCard
                    LinearGradient(
                        colors: [Color.white.opacity(0.08), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(isSelected ? Color.alphaXAccent : Color.alphaXCardBorder, lineWidth: isSelected ? 2.5 : 1.5)
            )
            .shadow(color: shadowColor, radius: shadowRadius, x: shadowX, y: shadowY)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
            .alphaXFocusableCard()

        Group {
            if let action {
                Button(action: action) { cardBody }
                    .buttonStyle(.plain)
                    #if os(tvOS)
                    .focusable()
                    #endif
            } else {
                cardBody
            }
        }
        .ifLet(accessibilityLabel) { view, label in
            view.accessibilityLabel(label)
        }
    }
}

private extension View {
    @ViewBuilder
    func ifLet<T, Content: View>(_ value: T?, transform: (Self, T) -> Content) -> some View {
        if let value {
            transform(self, value)
        } else {
            self
        }
    }
}
