import SwiftUI

struct ParentalControlView: View {
    @ObservedObject private var parental = ParentalControl.shared
    @State private var pin: String = ""
    @State private var confirmPin: String = ""
    @State private var message: String?
    @State private var isError: Bool = false
    @State private var showingDisable = false
    let onBack: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: AlphaXSpacing.xl) {
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.title2)
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "accessibility.back"))
                    Spacer()
                }
                .padding(.horizontal)

                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundColor(Color.alphaXAccent)

                Text(String(localized: "settings.parental"))
                    .font(.alphaXH1)
                    .foregroundColor(.white)

                if let msg = message {
                    Text(msg)
                        .font(.alphaXCaption)
                        .foregroundColor(isError ? .red : .green)
                        .multilineTextAlignment(.center)
                }

                if parental.isEnabled {
                    enabledView
                } else {
                    setupView
                }

                Spacer()
            }
            .padding(.top, AlphaXSpacing.xl)
        }
        .preferredColorScheme(.dark)
    }

    private var enabledView: some View {
        VStack(spacing: AlphaXSpacing.md) {
            HStack(spacing: AlphaXSpacing.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("Controle parental ativo")
                    .font(.alphaXBody)
                    .foregroundColor(.white)
            }

            if parental.isActive {
                Text("Conteúdo adulto está bloqueado")
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.7))
            } else {
                Text("Desbloqueado temporariamente")
                    .font(.alphaXCaption)
                    .foregroundColor(.yellow)
            }

            pinField

            AlphaXButton(title: "Desbloquear 1 hora") {
                let result = parental.unlockTemporarily(pin: pin)
                showResult(result)
            }

            Button("Desativar controle parental") {
                let result = parental.disable(pin: pin)
                showResult(result)
                if result.success { pin = "" }
            }
            .font(.alphaXBody)
            .foregroundColor(.red.opacity(0.8))
        }
        .padding(AlphaXSpacing.xl)
        .frame(maxWidth: 400)
        .background(Color.alphaXBgMid.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var setupView: some View {
        VStack(spacing: AlphaXSpacing.md) {
            Text("Defina um PIN de 4 dígitos para bloquear conteúdo adulto.")
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)

            pinField

            SecureField("Confirmar PIN", text: $confirmPin)
                .textFieldStyle(.plain)
                .padding(12)
                .background(Color.white.opacity(0.15))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: 200)
                .multilineTextAlignment(.center)
                #if !os(tvOS)
                .keyboardType(.numberPad)
                #endif

            AlphaXButton(title: "Ativar") {
                guard pin == confirmPin else {
                    message = "Os PINs não coincidem."
                    isError = true
                    return
                }
                let result = parental.enable(pin: pin)
                showResult(result)
                if result.success { pin = ""; confirmPin = "" }
            }
        }
        .padding(AlphaXSpacing.xl)
        .frame(maxWidth: 400)
        .background(Color.alphaXBgMid.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var pinField: some View {
        SecureField("PIN (4 dígitos)", text: $pin)
            .textFieldStyle(.plain)
            .padding(12)
            .background(Color.white.opacity(0.15))
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 200)
            .multilineTextAlignment(.center)
            #if !os(tvOS)
            .keyboardType(.numberPad)
            #endif
    }

    private func showResult(_ result: ParentalControl.PinResult) {
        if result.success {
            message = "Sucesso!"
            isError = false
        } else {
            message = result.error
            isError = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            message = nil
        }
    }
}
