// AlphaX — Paywall.
//
// Shown when ActivationGate.status == .locked. Three actions:
//
//  1. "Iniciar teste grátis de 7 dias" (only if trial hasn't started yet)
//  2. "Desbloquear AlphaX" — opens the StoreKit purchase sheet
//  3. "Restaurar compra"
//  4. Footer link "Já tem uma conta? Entrar" → SignInView
//
// CRITICAL — Apple compliance: this screen must NEVER show:
//   - external prices ("R$29,90" outside the StoreKit sheet)
//   - external URLs ("compre em alphax.com.br")
//   - the words "código de ativação", "key", "redeem"
//
// The price comes from `product.displayPrice` (StoreKit-provided), which
// is what Apple's reviewer expects to see.

import SwiftUI

struct PaywallView: View {
    @ObservedObject private var gate = ActivationGate.shared
    @ObservedObject private var iap = IAPManager.shared
    @ObservedObject private var store = ActivationStore.shared

    @State private var showSignIn = false
    @State private var inFlight: PendingAction?
    @State private var alertMessage: String?

    private enum PendingAction { case purchase, restore, startTrial }

    var body: some View {
        ZStack {
            background

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: AlphaXSpacing.xl) {
                    Spacer(minLength: AlphaXSpacing.xxl)

                    Image("logo_alphax")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 140)
                        .padding(.bottom, AlphaXSpacing.sm)

                    headline

                    actionStack

                    if let message = alertMessage {
                        Text(message)
                            .font(.alphaXCaption)
                            .foregroundColor(.red.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, AlphaXSpacing.lg)
                    }

                    signInLink

                    Spacer(minLength: AlphaXSpacing.xxl)

                    legalCopy
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, AlphaXSpacing.lg)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            iap.bootstrap()
        }
        .onChange(of: iap.phase) { phase in
            handlePhaseChange(phase)
        }
        .fullScreenCover(isPresented: $showSignIn) {
            SignInView(onPaired: { showSignIn = false })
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

    private var headline: some View {
        VStack(spacing: AlphaXSpacing.sm) {
            Text(String(localized: "paywall.title"))
                .font(.alphaXH2)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text(String(localized: "paywall.subtitle"))
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.72))
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var actionStack: some View {
        VStack(spacing: AlphaXSpacing.md) {
            if store.trialStartDate == nil {
                AlphaXButton(
                    title: String(localized: "paywall.start_trial"),
                    action: startTrial,
                    isEnabled: inFlight == nil
                )
            }

            unlockButton

            Button {
                Task { await restore() }
            } label: {
                Text(String(localized: "paywall.restore"))
                    .font(.alphaXBodyBold)
                    .foregroundColor(.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AlphaXSpacing.md)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.white.opacity(0.22), lineWidth: 1)
                    )
            }
            .disabled(inFlight != nil)
        }
    }

    @ViewBuilder
    private var unlockButton: some View {
        Button {
            Task { await purchase() }
        } label: {
            HStack(spacing: AlphaXSpacing.sm) {
                Text(String(localized: "paywall.unlock"))
                    .font(.alphaXBodyBold)
                    .foregroundColor(.white)
                if let priceText = iap.product?.displayPrice {
                    Text("· \(priceText)")
                        .font(.alphaXBodyBold)
                        .foregroundColor(.white.opacity(0.95))
                }
                if inFlight == .purchase {
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, AlphaXSpacing.lg + 2)
            .background(
                LinearGradient(
                    colors: [Color.alphaXLoginGrad1, Color.alphaXLoginGrad2],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .shadow(color: Color.alphaXAccent.opacity(0.35), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(inFlight != nil || iap.product == nil)
        .opacity((inFlight != nil || iap.product == nil) ? 0.6 : 1)
    }

    private var signInLink: some View {
        Button {
            showSignIn = true
        } label: {
            Text(String(localized: "paywall.sign_in_link"))
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.72))
                .underline()
        }
        .buttonStyle(.plain)
    }

    private var legalCopy: some View {
        Text(String(localized: "paywall.legal"))
            .font(.alphaXCaption)
            .foregroundColor(.white.opacity(0.45))
            .multilineTextAlignment(.center)
            .padding(.horizontal, AlphaXSpacing.md)
    }

    // MARK: - Actions

    private func startTrial() {
        alertMessage = nil
        inFlight = .startTrial
        ActivationStore.shared.startTrialIfNeeded()
        ActivationGate.shared.recompute()
        inFlight = nil
    }

    private func purchase() async {
        alertMessage = nil
        inFlight = .purchase
        await iap.purchase()
        if iap.product == nil {
            await iap.loadProduct()
        }
        inFlight = nil
    }

    private func restore() async {
        alertMessage = nil
        inFlight = .restore
        await iap.restore()
        inFlight = nil
    }

    private func handlePhaseChange(_ phase: IAPManager.PurchasePhase) {
        switch phase {
        case .succeeded:
            ActivationGate.shared.recompute()
            alertMessage = nil
        case .failed(let message):
            alertMessage = message
        case .cancelled, .idle, .loadingProduct, .purchasing, .restoring:
            break
        }
    }
}
