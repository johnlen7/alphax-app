// AlphaX — Login screen
// Fundo 100% local (gradiente próprio). Formulário sempre visível, responsivo para iPhone/iPad/tvOS.
// iPhone landscape: compacto; iPhone portrait: natural; iPad/tvOS: centralizado.

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum LoginMode: Int, CaseIterable {
    case mediaServer = 0
    case playlist = 1

    var label: String {
        switch self {
        case .mediaServer: return String(localized: "login.mode.media_server")
        case .playlist: return "M3U"
        }
    }

    var icon: String {
        switch self {
        case .mediaServer: return "server.rack"
        case .playlist: return "list.bullet.rectangle"
        }
    }

    /// Whether this mode is currently allowed by the activation gate. IAP /
    /// trial users see all modes; panel-paired users only see what the admin
    /// allowed for them.
    func isAllowed(by features: PanelFeatures) -> Bool {
        switch self {
        case .mediaServer: return features.allowXtreamLogin
        case .playlist: return features.allowM3UURL || features.allowM3UUpload
        }
    }
}

struct LoginView: View {
    /// Optional back action — present only when LoginView is pushed on top of
    /// another screen (e.g. Settings → "Change playlist"). At first launch
    /// the view is the root and there is nothing to go back to, so we hide
    /// the chevron entirely.
    var onBack: (() -> Void)? = nil

    @EnvironmentObject var viewModel: AuthViewModel
    @ObservedObject private var activationGate = ActivationGate.shared
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var deviceHInset: CGFloat = 0
    @State private var loginMode: LoginMode = .mediaServer

    private var allowedModes: [LoginMode] {
        let features = activationGate.effectiveFeatures
        let modes = LoginMode.allCases.filter { $0.isAllowed(by: features) }
        return modes.isEmpty ? LoginMode.allCases : modes
    }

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
            let notchInsetPadding = max(0, deviceHInset - 8)

            // ── Adaptive metrics ──
            let paddingH: CGFloat = isLandscapePhone
                ? max(12, w * 0.04) + notchInsetPadding
                : max(AlphaXSpacing.lg, min(AlphaXSpacing.xl, w * 0.06)) + notchInsetPadding

            let cardMaxWidth: CGFloat = isLandscapePhone
                ? min(340, w * 0.5)
                : (isPortrait
                    ? min(420, max(280, w - paddingH * 2))
                    : min(520, max(360, w * 0.46)))

            let formMinHeight: CGFloat = {
                if isLandscapePhone { return max(220, h * 0.62) }
                if isPad { return 0 }
                if isPortrait { return max(300, h * 0.44) }
                return max(360, h * 0.56)
            }()

            let logoH: CGFloat = {
                if isLandscapePhone { return min(260, h * 0.58) }
                if isPad { return min(220, min(w, h) * 0.28) }
                if isPortrait { return min(280, h * 0.34) }
                return min(220, min(w, h) * 0.32)
            }()

            let logoMaxW: CGFloat = {
                if isLandscapePhone { return min(500, w * 0.55) }
                if isPad { return min(w * 0.78, 600) }
                return min(w * 0.92, 680)
            }()

            let formSpacing: CGFloat = isLandscapePhone ? AlphaXSpacing.sm : (isPad ? AlphaXSpacing.md : AlphaXSpacing.lg)
            let stackSpacing: CGFloat = isLandscapePhone
                ? AlphaXSpacing.md
                : (isPad ? AlphaXSpacing.xs : AlphaXSpacing.xl)
            let cardPad: CGFloat = isLandscapePhone ? AlphaXSpacing.md : (isPad ? AlphaXSpacing.lg : AlphaXSpacing.xl)
            let topPadding: CGFloat = isLandscapePhone
                ? AlphaXSpacing.md
                : (isPad ? AlphaXSpacing.xs : max(AlphaXSpacing.lg, min(AlphaXSpacing.xl, h * 0.06)))
            let cornerR: CGFloat = 20

            ZStack {
                // ── Background ──
                loginBackground(
                    width: screenBounds.width,
                    height: screenBounds.height
                )
                    .zIndex(0)

                if isLandscapePhone {
                    // ── iPhone landscape: logo left + form right ──
                    ScrollView(.vertical, showsIndicators: false) {
                        HStack(alignment: .center, spacing: AlphaXSpacing.md) {
                            header(logoHeight: logoH, maxLogoWidth: logoMaxW)
                                .frame(maxWidth: w * 0.34)
                            formCard(cardPadding: cardPad, cornerRadius: cornerR, spacing: formSpacing)
                                .frame(maxWidth: cardMaxWidth, minHeight: formMinHeight)
                        }
                        .padding(.horizontal, paddingH)
                        .padding(.vertical, topPadding)
                        .frame(maxWidth: .infinity, minHeight: h, alignment: .center)
                    }
                    .alphaXScrollDismissesKeyboardInteractivelyIfAvailable()
                    .zIndex(1)
                } else {
                    // ── iPad landscape / tvOS ──
                    // ScrollView permite que o layout suba quando o teclado aparece.
                    // Sem .ignoresSafeArea(.keyboard) → o GeometryReader encolhe e
                    // o frame(minHeight:alignment:) recentra o conteúdo automaticamente.
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            Spacer(minLength: topPadding)
                            header(logoHeight: logoH, maxLogoWidth: logoMaxW)
                            Spacer()
                                .frame(height: stackSpacing)
                            formCard(cardPadding: cardPad, cornerRadius: cornerR, spacing: formSpacing)
                                .frame(maxWidth: cardMaxWidth)
                            Spacer(minLength: topPadding)
                        }
                        .padding(.horizontal, paddingH)
                        .frame(maxWidth: .infinity, minHeight: h, alignment: .center)
                    }
                    .alphaXScrollDismissesKeyboardInteractivelyIfAvailable()
                    .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if let onBack {
                    Button(action: onBack) {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                            Text(String(localized: "common.back"))
                                .font(.alphaXBodyBold)
                        }
                        .foregroundColor(.white)
                        .padding(.vertical, 10)
                        .padding(.horizontal, AlphaXSpacing.md)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.35))
                                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, AlphaXSpacing.md)
                    .padding(.top, AlphaXSpacing.sm)
                    .accessibilityLabel(String(localized: "common.back"))
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(
                            key: HInsetKey.self,
                            value: max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing)
                        )
                }
                .ignoresSafeArea()
            )
            .onPreferenceChange(HInsetKey.self) { deviceHInset = $0 }
            .hideKeyboardOnTapOutside()
            .onAppear { reconcileLoginMode() }
            .onChange(of: activationGate.effectiveFeatures) { _ in
                reconcileLoginMode()
            }
        }
        // SEM .ignoresSafeArea(.keyboard) → layout sobe com o teclado
        .preferredColorScheme(.dark)
    }

    private func reconcileLoginMode() {
        let allowed = allowedModes
        if !allowed.contains(loginMode), let first = allowed.first {
            loginMode = first
        }
    }

    // MARK: - Background (pinned, never blocks interaction)

    @ViewBuilder
    private func loginBackground(
        width: CGFloat,
        height: CGFloat
    ) -> some View {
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

            // Purple ambient glow (centered, like logo diffusion)
            RadialGradient(
                colors: [
                    Color.alphaXGrad4.opacity(0.35),
                    Color.alphaXGrad3.opacity(0.15),
                    Color.clear
                ],
                center: .center,
                startRadius: min(width, height) * 0.05,
                endRadius: max(width, height) * 0.7
            )

            // Subtle top-down vignette for depth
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
        .allowsHitTesting(false) // CRITICAL: background never blocks touches
    }

    // MARK: - Header (logo + helper text)

    private func header(logoHeight: CGFloat, maxLogoWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            Image("logo_alphax")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: maxLogoWidth, maxHeight: logoHeight)
            Text(String(localized: "login.mode.media_server"))
                .font(.alphaXCaption)
                .foregroundColor(.white.opacity(0.55))
        }
    }

    // MARK: - Form Card (glassmorphism)

    private func formCard(
        cardPadding: CGFloat,
        cornerRadius: CGFloat,
        spacing: CGFloat
    ) -> some View {
        VStack(spacing: spacing) {
            // ── Mode picker ──
            loginModePicker

            // ── Fields per mode ──
            switch loginMode {
            case .mediaServer:
                mediaServerFields(spacing: spacing)
            case .playlist:
                playlistFields(spacing: spacing)
            }

            if let err = viewModel.errorMessage {
                Text(err)
                    .font(.alphaXCaption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            AlphaXButton(
                title: String(localized: "login.enter"),
                action: submitCurrentMode,
                isEnabled: canSubmitCurrentMode
            )
            .padding(.top, spacing > AlphaXSpacing.sm ? AlphaXSpacing.sm : 2)

            if viewModel.isLoading {
                ProgressView()
                    .tint(.white)
                    .padding(.vertical, 4)
            }
        }
        .padding(cardPadding)
        .background(formCardBackground(cornerRadius: cornerRadius))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: cornerRadius * 0.8, x: 0, y: 8)
    }

    // MARK: - Login Mode Picker

    @ViewBuilder
    private var loginModePicker: some View {
        // If only one mode is allowed (e.g. panel-paired user with M3U-only),
        // skip the picker entirely — there's nothing to choose.
        if allowedModes.count <= 1 {
            EmptyView()
        } else {
            modePickerContent
        }
    }

    private var modePickerContent: some View {
        HStack(spacing: 0) {
            ForEach(allowedModes, id: \.rawValue) { mode in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        loginMode = mode
                        viewModel.errorMessage = nil
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(mode.label)
                            .font(.system(size: 12, weight: loginMode == mode ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .foregroundColor(loginMode == mode ? .white : .white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AlphaXSpacing.sm + 3)
                    .padding(.horizontal, 3)
                        .background(
                            loginMode == mode
                                ? LinearGradient(
                                    colors: [Color.alphaXLoginGrad1, Color.alphaXLoginGrad2],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                  )
                                : LinearGradient(
                                    colors: [Color.clear, Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                  )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(loginMode == mode ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Playlist M3U Fields

    @ViewBuilder
    private func playlistFields(spacing: CGFloat) -> some View {
        AlphaXTextField(
            title: String(localized: "login.playlist_url"),
            text: $viewModel.m3uPlaylistURL,
            placeholder: "http://server.com:8080/get.php?username=X&password=Y&type=m3u_plus",
            textContentType: .URL,
            keyboardType: .URL,
            submitLabel: .go,
            onSubmitAction: submitCurrentMode
        )

        Text(String(localized: "login.playlist_hint"))
            .font(.alphaXCaption)
            .foregroundColor(.white.opacity(0.5))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Media Server Fields

    @ViewBuilder
    private func mediaServerFields(spacing: CGFloat) -> some View {
        AlphaXTextField(
            title: String(localized: "login.server_url"),
            text: $viewModel.xtreamServerURL,
            placeholder: "http://server.com:8080",
            textContentType: .URL,
            keyboardType: .URL
        )
        AlphaXTextField(
            title: String(localized: "login.user"),
            text: $viewModel.xtreamUsername,
            placeholder: String(localized: "login.user"),
            textContentType: .username,
            keyboardType: .asciiCapable
        )
        AlphaXTextField(
            title: String(localized: "login.pass"),
            text: $viewModel.xtreamPassword,
            isSecure: true,
            placeholder: "••••••••",
            textContentType: .password,
            submitLabel: .go,
            onSubmitAction: submitCurrentMode
        )
    }

    private func formCardBackground(cornerRadius: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.alphaXBgDark.opacity(0.82))

            RoundedRectangle(cornerRadius: cornerRadius)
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

    private var canSubmitCurrentMode: Bool {
        guard !viewModel.isLoading else { return false }
        switch loginMode {
        case .mediaServer:
            return !viewModel.xtreamServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !viewModel.xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !viewModel.xtreamPassword.isEmpty
        case .playlist:
            return !viewModel.m3uPlaylistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func submitCurrentMode() {
        guard canSubmitCurrentMode else { return }
        switch loginMode {
        case .mediaServer:
            Task { await viewModel.loginMediaServer() }
        case .playlist:
            Task { await viewModel.loginPlaylist() }
        }
    }

}

private extension LoginView {
    var isPadDevice: Bool {
        #if canImport(UIKit)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }
}

private struct HInsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension View {
    @ViewBuilder
    func alphaXScrollDismissesKeyboardInteractivelyIfAvailable() -> some View {
        #if os(iOS)
        if #available(iOS 16.0, *) {
            self.scrollDismissesKeyboard(.interactively)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func hideKeyboardOnTapOutside() -> some View {
        #if os(iOS)
        self.onTapGesture {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        }
        #else
        self
        #endif
    }
}
