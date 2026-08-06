// AlphaX — Sign-In screen (panel device pairing).
//
// Shows the device's stable synthetic MAC and waits for the admin to register
// it on the panel. While the screen is open, polls the panel every few
// seconds; when the admin claims the MAC, fetches the entitlement (features +
// optional preset credentials), persists it, and dismisses.
//
// Apple compliance:
//   - Title: "Entrar" (Sign In) — never "Activate", "Code", "Redeem".
//   - No prices, no external URLs, no purchase prompts.
//   - User pre-purchased their account on the operator's website (which is
//     allowed under 3.1.3(b) — multiplatform sign-in).

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct SignInView: View {
    var onPaired: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    @State private var mac: String = DeviceMAC.current
    @State private var activationKey: String = DeviceActivationKey.current
    @State private var statusMessage: String = ""
    @State private var showCopiedFeedback: Bool = false
    @State private var pollTask: Task<Void, Never>?
    @State private var isPairing: Bool = false
    @State private var initError: String?

    var body: some View {
        ZStack {
            background

            ScrollView(.vertical, showsIndicators: false) {
              VStack(spacing: AlphaXSpacing.xl) {
                header
                activationURLCard
                macCard
                keyCard
                instructions
                if let initError {
                    Text(initError)
                        .font(.alphaXCaption)
                        .foregroundColor(.red.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AlphaXSpacing.lg)
                }
                cancelButton
              }
              .padding(.horizontal, AlphaXSpacing.lg)
              .padding(.vertical, AlphaXSpacing.xl)
              .frame(maxWidth: 520)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await beginPairing()
        }
        .onDisappear {
            pollTask?.cancel()
        }
    }

    // MARK: - Sections

    private var background: some View {
        LinearGradient(
            colors: [Color.alphaXBgDark, Color.alphaXGrad2, Color.alphaXBgMid],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(spacing: AlphaXSpacing.sm) {
            Text(String(localized: "signin.title"))
                .font(.alphaXH2)
                .foregroundColor(.white)
            Text(String(localized: "signin.subtitle"))
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.72))
                .multilineTextAlignment(.center)
        }
    }

    /// "Copiar endereço" button. Copies the activation URL to the clipboard
    /// without ever displaying it on-screen, and without opening Safari from
    /// inside the app. The customer pastes the URL into their browser
    /// manually, which keeps this flow comfortably inside 3.1.3(b)
    /// (sign-in to a multiplatform account) and avoids any 3.1.1 risk
    /// associated with redirecting users out of the app.
    @ViewBuilder
    private var activationURLCard: some View {
        if let url = activationURL {
            Button {
                copy(url)
                withAnimation(.easeInOut(duration: 0.15)) {
                    showCopiedFeedback = true
                }
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    await MainActor.run {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showCopiedFeedback = false
                        }
                    }
                }
            } label: {
                HStack(spacing: AlphaXSpacing.sm) {
                    Image(systemName: showCopiedFeedback ? "checkmark.circle.fill" : "doc.on.doc.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text(showCopiedFeedback
                         ? String(localized: "signin.activation_url_copied")
                         : String(localized: "signin.activation_url_copy"))
                        .font(.alphaXBodyBold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AlphaXSpacing.md + 2)
                .padding(.horizontal, AlphaXSpacing.lg)
                .background(
                    LinearGradient(
                        colors: [Color.alphaXLoginGrad1, Color.alphaXLoginGrad2],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: Color.alphaXAccent.opacity(0.30), radius: 10, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "signin.activation_url_copy"))
            .accessibilityHint(String(localized: "signin.activation_url_hint"))
        }
    }

    /// Reads `AlphaXPanelBaseURL` from Info.plist and returns the full
    /// `https://host/activate.php` URL the customer needs to open. Kept as
    /// a private value — the URL is never rendered as text in the UI.
    private var activationURL: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AlphaXPanelBaseURL") as? String,
              !raw.isEmpty else { return nil }
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(trimmed)/activate.php"
    }

    private var macCard: some View {
        credentialCard(
            label: String(localized: "signin.device_id_label"),
            value: mac,
            valueFontSize: 28,
            onCopy: { copy(mac) },
            footer: AnyView(
                HStack(spacing: AlphaXSpacing.sm) {
                    if isPairing { ProgressView().tint(.white) }
                    Text(statusMessage.isEmpty ? String(localized: "signin.waiting") : statusMessage)
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, AlphaXSpacing.sm)
            )
        )
    }

    private var keyCard: some View {
        credentialCard(
            label: String(localized: "signin.activation_key_label"),
            value: activationKey,
            valueFontSize: 24,
            onCopy: { copy(activationKey) },
            footer: nil
        )
    }

    private func credentialCard(
        label: String,
        value: String,
        valueFontSize: CGFloat,
        onCopy: @escaping () -> Void,
        footer: AnyView?
    ) -> some View {
        VStack(spacing: AlphaXSpacing.md) {
            Text(label)
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.6))
                .textCase(.uppercase)

            Text(value)
                .font(.system(size: valueFontSize, weight: .heavy, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.vertical, AlphaXSpacing.sm)
                .padding(.horizontal, AlphaXSpacing.lg)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            Button(action: onCopy) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc")
                    Text(String(localized: "signin.copy"))
                }
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.85))
            }
            .buttonStyle(.plain)

            if let footer { footer }
        }
        .padding(AlphaXSpacing.lg)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            Text(String(localized: "signin.how_to_title"))
                .font(.alphaXBodyBold)
                .foregroundColor(.white)

            stepRow(number: "1", text: String(localized: "signin.step_1"))
            stepRow(number: "2", text: String(localized: "signin.step_2"))
            stepRow(number: "3", text: String(localized: "signin.step_3"))
        }
        .padding(.horizontal, AlphaXSpacing.sm)
    }

    private func stepRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: AlphaXSpacing.sm) {
            Text(number)
                .font(.alphaXBodyBold)
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.alphaXAccent.opacity(0.6)))
            Text(text)
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.78))
        }
    }

    private var cancelButton: some View {
        Button {
            pollTask?.cancel()
            dismiss()
        } label: {
            Text(String(localized: "common.cancel"))
                .font(.alphaXBodyBold)
                .foregroundColor(.white.opacity(0.85))
                .frame(maxWidth: .infinity)
                .padding(.vertical, AlphaXSpacing.md)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Pairing

    private func beginPairing() async {
        initError = nil
        isPairing = true
        defer { isPairing = false }

        do {
            try await AlphaXPanelClient.shared.pairInit(
                mac: mac,
                key: DeviceActivationKey.compact
            )
            statusMessage = String(localized: "signin.waiting")
            startPolling()
        } catch {
            initError = error.localizedDescription
            AppLogger.auth.error("Pair init failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        let macSnapshot = mac
        pollTask = Task {
            // Poll every 3s for up to 10 minutes (~200 attempts).
            for attempt in 0..<200 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { return }

                do {
                    let response = try await AlphaXPanelClient.shared.pairPoll(mac: macSnapshot)
                    switch response.status {
                    case "claimed":
                        if let token = response.token,
                           let features = response.features {
                            await MainActor.run {
                                ActivationStore.shared.recordPanelPairing(
                                    token: token,
                                    features: features,
                                    preset: response.preset,
                                    displayName: response.userDisplayName,
                                    expiresAt: response.expiresAt
                                )
                                ActivationGate.shared.recompute()
                                onPaired()
                                dismiss()
                            }
                            return
                        } else {
                            await MainActor.run {
                                statusMessage = String(localized: "signin.error_invalid_response")
                            }
                        }
                    case "pending_approval", "pending":
                        // Customer activated but admin requires manual approval.
                        // Keep polling — the moment the admin clicks "Aprovar"
                        // in the panel, status flips to "claimed".
                        await MainActor.run {
                            statusMessage = String(localized: "signin.pending_approval")
                        }
                    case "expired":
                        await MainActor.run {
                            statusMessage = String(localized: "signin.expired")
                        }
                        return
                    default:
                        await MainActor.run {
                            statusMessage = attempt < 4
                                ? String(localized: "signin.waiting")
                                : String(localized: "signin.still_waiting")
                        }
                    }
                } catch {
                    await MainActor.run {
                        statusMessage = error.localizedDescription
                    }
                }
            }
            await MainActor.run {
                statusMessage = String(localized: "signin.timeout")
            }
        }
    }

    private func copy(_ value: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = value
        #endif
    }
}
