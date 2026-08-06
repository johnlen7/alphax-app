import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct AlphaXTextField: View {
    let title: String
    @Binding var text: String
    var isSecure: Bool = false
    var placeholder: String = ""
    var textContentType: UITextContentType?
    var keyboardType: UIKeyboardType = .default
    var submitLabel: SubmitLabel? = nil
    var onSubmitAction: (() -> Void)? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            Text(title)
                .font(.alphaXCaption)
                .fontWeight(.semibold)
                .foregroundColor(.white.opacity(0.8))
                .textCase(.uppercase)

            inputField
        }
    }

    @ViewBuilder
    private var inputField: some View {
        if isSecure {
            SecureField(placeholder, text: $text)
                .textContentType(textContentType)
                #if !os(tvOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)
                .alphaXSubmitLabel(submitLabel)
                .alphaXOnSubmit(onSubmitAction)
                .focused($isFocused)
                .fieldChrome(isFocused: isFocused)
        } else {
            TextField(placeholder, text: $text)
                .textContentType(textContentType)
                #if !os(tvOS)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)
                .alphaXSubmitLabel(submitLabel)
                .alphaXOnSubmit(onSubmitAction)
                .focused($isFocused)
                .fieldChrome(isFocused: isFocused)
        }
    }
}

private extension View {
    @ViewBuilder
    func alphaXSubmitLabel(_ label: SubmitLabel?) -> some View {
        if let label {
            self.submitLabel(label)
        } else {
            self
        }
    }

    @ViewBuilder
    func alphaXOnSubmit(_ action: (() -> Void)?) -> some View {
        if let action {
            self.onSubmit(action)
        } else {
            self
        }
    }

    func fieldChrome(isFocused: Bool) -> some View {
        padding(AlphaXSpacing.lg)
            .background(Color.black.opacity(0.4))
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isFocused ? Color.alphaXGold : Color.white.opacity(0.1), lineWidth: isFocused ? 2 : 1.5)
            )
            .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}
