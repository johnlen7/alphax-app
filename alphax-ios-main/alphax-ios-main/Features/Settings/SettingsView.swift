import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct SettingsView: View {
    @Environment(\.layoutMetrics) private var layout
    @Environment(\.openURL) private var openURL

    @AppStorage(AppSettingsStore.Keys.streamFormat) private var streamFormatRaw = StreamFormatPreference.automatic.rawValue
    @AppStorage(AppSettingsStore.Keys.timeFormat) private var timeFormatRaw = TimeFormatPreference.twentyFour.rawValue
    @AppStorage(AppSettingsStore.Keys.contentLayout) private var contentLayoutRaw = ContentLayoutPreference.standard.rawValue
    @AppStorage(AppSettingsStore.Keys.playbackMode) private var playbackModeRaw = PlaybackModePreference.automatic.rawValue
    @AppStorage(AppSettingsStore.Keys.playerType) private var playerTypeRaw = PlayerTypePreference.native.rawValue
    @AppStorage("settings.subtitle_enabled") private var subtitlesEnabled = true
    @AppStorage("settings.subtitle_language") private var subtitleLanguageRaw = ""

    let onBack: () -> Void
    let onChangePlaylist: () -> Void
    let onReloadNow: () async -> Void

    @State private var statusMessage: String?
    @State private var showAbout = false
    @State private var showParental = false
    @State private var showSignIn = false
    @ObservedObject private var activationGate = ActivationGate.shared

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if showParental {
                ParentalControlView(onBack: { showParental = false })
            } else {
                settingsContent
            }

            if let message = statusMessage {
                VStack {
                    Spacer()
                    Text(message)
                        .font(.alphaXBody)
                        .fontWeight(.medium)
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.green.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.4), radius: 8)
                        .padding(.bottom, 40)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: statusMessage)
        .preferredColorScheme(.dark)
    }

    private var settingsContent: some View {
        ScrollView(showsIndicators: false) {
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

                Text(String(localized: "settings.title"))
                    .font(.alphaXH1)
                    .foregroundColor(.white)

                VStack(spacing: AlphaXSpacing.lg) {
                    // MARK: — Reprodução
                    SettingsCardSection(icon: "play.circle.fill", title: "REPRODUÇÃO") {
                        streamFormatRow
                        Divider().background(Color.white.opacity(0.12))
                        playbackModeRow
                        Divider().background(Color.white.opacity(0.12))
                        playerTypeRow
                        Divider().background(Color.white.opacity(0.12))
                        layoutRow
                    }

                    // MARK: — Preferências
                    SettingsCardSection(icon: "slider.horizontal.3", title: "PREFERÊNCIAS") {
                        timeFormatRow
                        Divider().background(Color.white.opacity(0.12))
                        subtitleRow
                        #if os(iOS)
                        Divider().background(Color.white.opacity(0.12))
                        languageRow
                        #endif
                    }

                    // MARK: — Segurança
                    SettingsCardSection(icon: "lock.shield.fill", title: "SEGURANÇA") {
                        settingsRow(
                            icon: "lock.shield",
                            title: String(localized: "settings.parental"),
                            badge: ParentalControl.shared.isEnabled ? "ON" : nil
                        ) {
                            showParental = true
                        }
                    }

                    // MARK: — Conteúdo
                    SettingsCardSection(icon: "square.stack.3d.up.fill", title: "CONTEÚDO") {
                        settingsRow(icon: "list.bullet.rectangle", title: String(localized: "settings.change_playlist")) {
                            onChangePlaylist()
                        }
                        Divider().background(Color.white.opacity(0.12))
                        settingsRow(icon: "arrow.clockwise", title: String(localized: "settings.reload_now")) {
                            Task {
                                await onReloadNow()
                                await MainActor.run {
                                    showTemporaryStatus(String(localized: "settings.catalog_reloaded"))
                                }
                            }
                        }
                        Divider().background(Color.white.opacity(0.12))
                        settingsRow(icon: "clock.arrow.trianglehead.counterclockwise.rotate.90", title: String(localized: "settings.clear_history")) {
                            AppSettingsStore.clearChannelHistory()
                            PlaybackProgressStore.shared.clearMovies()
                            PlaybackProgressStore.shared.clearSeries()
                            showTemporaryStatus(String(localized: "settings.history_cleared"))
                        }
                        Divider().background(Color.white.opacity(0.12))
                        settingsRow(icon: "trash", title: String(localized: "settings.clearcache")) {
                            clearCache()
                        }
                    }

                    // MARK: — Ativação (status + ações contextuais)
                    SettingsCardSection(icon: "key.fill", title: String(localized: "settings.activation_section")) {
                        activationStatusRow
                        Divider().background(Color.white.opacity(0.12))
                        settingsRow(
                            icon: "qrcode",
                            title: String(localized: "settings.show_activation_info")
                        ) {
                            showSignIn = true
                        }
                        if case .unlockedPanel = activationGate.status {
                            Divider().background(Color.white.opacity(0.12))
                            settingsRow(
                                icon: "arrow.clockwise",
                                title: String(localized: "settings.refresh_activation")
                            ) {
                                Task {
                                    // Refresh updates ActivationStore, which
                                    // triggers `.onChange(of: status)` in
                                    // AlphaXApp → applyPanelPreset.
                                    _ = await ActivationGate.shared.refreshPanelEntitlement()
                                    await MainActor.run {
                                        showTemporaryStatus(String(localized: "settings.refreshed"))
                                    }
                                }
                            }
                            Divider().background(Color.white.opacity(0.12))
                            settingsRow(
                                icon: "rectangle.portrait.and.arrow.right",
                                title: String(localized: "settings.signout_panel")
                            ) {
                                ActivationStore.shared.revokePairing()
                                ActivationGate.shared.recompute()
                                showTemporaryStatus(String(localized: "settings.signed_out"))
                            }
                        }
                    }

                    // MARK: — Sobre
                    SettingsCardSection(icon: "info.circle.fill", title: "SOBRE") {
                        settingsRow(icon: "hand.raised.fill", title: String(localized: "settings.privacy")) {
                            guard let url = URL(string: "https://johnlen7.github.io/alphax-privacy/") else { return }
                            openURL(url)
                        }
                        Divider().background(Color.white.opacity(0.12))
                        settingsRow(icon: "info.circle", title: String(localized: "settings.about")) {
                            showAbout = true
                        }
                    }
                }
                .padding(.horizontal, AlphaXSpacing.lg)
                .frame(maxWidth: layout.accountCardWidth)
            }
            .padding(.top, AlphaXSpacing.xl)
            .padding(.bottom, AlphaXSpacing.lg)
            .frame(maxWidth: .infinity)
        }
        .alert(String(localized: "settings.about"), isPresented: $showAbout) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("AlphaX\n\(String(localized: "settings.version")) \(appVersion)")
        }
        .fullScreenCover(isPresented: $showSignIn) {
            SignInView(onPaired: { showSignIn = false })
        }
    }

    /// Single-line status row that summarizes the device's current activation
    /// state. Replaces the old legacy MAC/key footer that showed values not
    /// matching the new pairing system.
    private var activationStatusRow: some View {
        HStack(spacing: AlphaXSpacing.md) {
            Image(systemName: activationStatusIcon)
                .foregroundColor(Color.alphaXAccent)
                .frame(width: layout.deviceClass == .tv ? 40 : 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(activationStatusTitle)
                    .font(.alphaXBody)
                    .foregroundColor(.white)
                Text(activationStatusSubtitle)
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.6))
            }
            Spacer()
        }
        .padding(.vertical, AlphaXSpacing.sm)
        .padding(.horizontal, AlphaXSpacing.md)
        .accessibilityElement(children: .combine)
    }

    private var activationStatusIcon: String {
        switch activationGate.status {
        case .unlockedIAP: return "checkmark.seal.fill"
        case .unlockedPanel: return "link.circle.fill"
        case .trial: return "clock.fill"
        case .locked, .loading: return "lock.fill"
        }
    }

    private var activationStatusTitle: String {
        switch activationGate.status {
        case .unlockedIAP:
            return String(localized: "settings.activation.iap")
        case .unlockedPanel:
            return String(localized: "settings.activation.panel")
        case .trial(let days):
            if days == 1 { return String(localized: "settings.activation.trial_one") }
            return String(format: String(localized: "settings.activation.trial_other_format"), days)
        case .locked, .loading:
            return String(localized: "settings.activation.locked")
        }
    }

    private var activationStatusSubtitle: String {
        // Show the device ID for support/diagnostics on every state. Consistent
        // with what the user sees in the Sign-In screen.
        DeviceMAC.current
    }

    private var layoutRow: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            HStack {
                Image(systemName: "square.grid.2x2")
                    .foregroundColor(Color.alphaXAccent)
                    .frame(width: layout.deviceClass == .tv ? 40 : 28)
                Text(String(localized: "settings.layout"))
                    .font(.alphaXBody)
                    .foregroundColor(.white)
                Spacer()
            }

            Picker("", selection: $contentLayoutRaw) {
                Text(String(localized: "settings.layout.standard"))
                    .tag(ContentLayoutPreference.standard.rawValue)
                Text(String(localized: "settings.layout.compact"))
                    .tag(ContentLayoutPreference.compact.rawValue)
            }
            .pickerStyle(.segmented)
        }
        .padding(.vertical, AlphaXSpacing.sm)
        .frame(minHeight: layout.deviceClass == .tv ? 66 : 44)
    }

    private var streamFormatRow: some View {
        #if os(tvOS)
        selectableValueRow(
            icon: "tv",
            title: String(localized: "settings.stream_format"),
            trailingValue: streamFormatTitle(StreamFormatPreference(rawValue: streamFormatRaw) ?? .automatic),
            action: cycleStreamFormat
        )
        #else
        Menu {
            ForEach(StreamFormatPreference.allCases) { option in
                Button(streamFormatTitle(option)) {
                    streamFormatRaw = option.rawValue
                }
            }
        } label: {
            settingsRowContent(
                icon: "tv",
                title: String(localized: "settings.stream_format"),
                trailingValue: streamFormatTitle(StreamFormatPreference(rawValue: streamFormatRaw) ?? .automatic)
            )
        }
        .buttonStyle(.plain)
        #endif
    }

    private var playerTypeRow: some View {
        #if os(tvOS)
        selectableValueRow(
            icon: "play.display",
            title: String(localized: "settings.player_type"),
            trailingValue: playerTypeTitle(PlayerTypePreference(rawValue: playerTypeRaw) ?? .native),
            action: cyclePlayerType
        )
        #else
        Menu {
            ForEach(PlayerTypePreference.availableCases) { option in
                Button(playerTypeTitle(option)) {
                    playerTypeRaw = option.rawValue
                }
            }
        } label: {
                settingsRowContent(
                    icon: "play.display",
                    title: String(localized: "settings.player_type"),
                    trailingValue: playerTypeTitle(PlayerTypePreference(rawValue: playerTypeRaw) ?? .native)
                )
        }
        .buttonStyle(.plain)
        #endif
    }

    private var timeFormatRow: some View {
        #if os(tvOS)
        selectableValueRow(
            icon: "clock",
            title: String(localized: "settings.time_format"),
            trailingValue: timeFormatTitle(TimeFormatPreference(rawValue: timeFormatRaw) ?? .twentyFour),
            action: cycleTimeFormat
        )
        #else
        Menu {
            ForEach(TimeFormatPreference.allCases) { option in
                Button(timeFormatTitle(option)) {
                    timeFormatRaw = option.rawValue
                }
            }
        } label: {
            settingsRowContent(
                icon: "clock",
                title: String(localized: "settings.time_format"),
                trailingValue: timeFormatTitle(TimeFormatPreference(rawValue: timeFormatRaw) ?? .twentyFour)
            )
        }
        .buttonStyle(.plain)
        #endif
    }

    private var subtitleRow: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.sm) {
            HStack {
                Image(systemName: "captions.bubble")
                    .foregroundColor(Color.alphaXAccent)
                    .frame(width: layout.deviceClass == .tv ? 40 : 28)
                Text(String(localized: "settings.subtitle"))
                    .font(.alphaXBody)
                    .foregroundColor(.white)
                Spacer()
            }

            Toggle(String(localized: "settings.subtitle.enabled"), isOn: $subtitlesEnabled)
                .tint(Color.alphaXAccent)

            if subtitlesEnabled {
                Picker(String(localized: "settings.subtitle.language"), selection: $subtitleLanguageRaw) {
                    Text(String(localized: "settings.subtitle.auto")).tag("")
                    Text("Português").tag("pt")
                    Text("English").tag("en")
                    Text("Español").tag("es")
                    Text("Français").tag("fr")
                    Text("Italiano").tag("it")
                    Text("Deutsch").tag("de")
                }
                #if os(tvOS)
                .pickerStyle(.automatic)
                #else
                .pickerStyle(.menu)
                #endif
                .tint(.white)
            }
        }
        .padding(.vertical, AlphaXSpacing.sm)
        .frame(minHeight: layout.deviceClass == .tv ? 66 : 44)
    }

    #if os(iOS)
    private var languageRow: some View {
        VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
            Button(action: openLanguageSettings) {
                settingsRowContent(
                    icon: "globe",
                    title: String(localized: "settings.language"),
                    trailingValue: currentAppLanguageLabel
                )
            }
            .buttonStyle(.plain)

            Text(
                String(
                    format: String(localized: "settings.language.system_hint"),
                    currentAppLanguageLabel
                )
            )
            .font(.alphaXCaption)
            .foregroundColor(.white.opacity(0.72))
            .padding(.leading, layout.deviceClass == .tv ? 40 : 28)
            .padding(.bottom, AlphaXSpacing.xs)
        }
    }
    #endif

    @ViewBuilder
    private var playbackModeRow: some View {
        if AppSettingsStore.forceAutomaticPlaybackModeForStability {
            VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
                HStack {
                    Image(systemName: "gauge.with.dots.needle.50percent")
                        .foregroundColor(Color.alphaXAccent)
                        .frame(width: layout.deviceClass == .tv ? 40 : 28)
                    Text(String(localized: "settings.playback_mode"))
                        .font(.alphaXBody)
                        .foregroundColor(.white)
                    Spacer()
                    Text(playbackModeTitle(.automatic))
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(.vertical, AlphaXSpacing.sm)
                .frame(minHeight: layout.deviceClass == .tv ? 66 : 44)

                Text(String(localized: "settings.playback_mode.locked_for_stability"))
                    .font(.alphaXCaption)
                    .foregroundColor(.yellow.opacity(0.92))
                    .padding(.leading, layout.deviceClass == .tv ? 40 : 28)
                    .padding(.bottom, AlphaXSpacing.xs)
            }
        } else {
            #if os(tvOS)
            selectableValueRow(
                icon: "gauge.with.dots.needle.50percent",
                title: String(localized: "settings.playback_mode"),
                trailingValue: playbackModeTitle(PlaybackModePreference(rawValue: playbackModeRaw) ?? .automatic),
                action: cyclePlaybackMode
            )
            #else
            Menu {
                ForEach(PlaybackModePreference.allCases) { option in
                    Button(playbackModeTitle(option)) {
                        playbackModeRaw = option.rawValue
                    }
                }
            } label: {
                settingsRowContent(
                    icon: "gauge.with.dots.needle.50percent",
                    title: String(localized: "settings.playback_mode"),
                    trailingValue: playbackModeTitle(PlaybackModePreference(rawValue: playbackModeRaw) ?? .automatic)
                )
            }
            .buttonStyle(.plain)
            #endif
        }
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    private func streamFormatTitle(_ option: StreamFormatPreference) -> String {
        switch option {
        case .automatic: return String(localized: "settings.stream_format.auto")
        case .m3u8: return String(localized: "settings.stream_format.m3u8")
        case .ts: return String(localized: "settings.stream_format.ts")
        case .mp4: return String(localized: "settings.stream_format.mp4")
        }
    }

    private func timeFormatTitle(_ option: TimeFormatPreference) -> String {
        switch option {
        case .twentyFour: return String(localized: "settings.time_format.24")
        case .twelve: return String(localized: "settings.time_format.12")
        }
    }

    private func playbackModeTitle(_ option: PlaybackModePreference) -> String {
        switch option {
        case .automatic: return String(localized: "settings.playback_mode.auto")
        case .manual: return String(localized: "settings.playback_mode.manual")
        }
    }

    private func clearCache() {
        AlphaXImageCacheController.clearAll()
        showTemporaryStatus(String(localized: "settings.cache_cleared"))
    }

    private func openLanguageSettings() {
        #if os(iOS)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
        #endif
    }

    private var currentAppLanguageLabel: String {
        let resolved = Bundle.main.preferredLocalizations.first
            ?? Locale.preferredLanguages.first
            ?? "en"
        return languageDisplayName(for: resolved)
    }

    private func languageDisplayName(for identifier: String) -> String {
        let normalized = identifier.replacingOccurrences(of: "_", with: "-")
        let locale = Locale(identifier: normalized)
        let current = Locale.current
        let languageCode = locale.language.languageCode?.identifier ?? String(normalized.prefix(2))

        if let languageName = current.localizedString(forLanguageCode: languageCode) {
            let baseName = languageName.capitalized(with: current)
            let regionCode = locale.region?.identifier
            if let regionCode,
               let regionName = current.localizedString(forRegionCode: regionCode) {
                return "\(baseName) (\(regionName))"
            }
            return baseName
        }

        return normalized
    }

    private func showTemporaryStatus(_ message: String) {
        withAnimation { statusMessage = message }
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            withAnimation { statusMessage = nil }
        }
    }

    private func playerTypeTitle(_ option: PlayerTypePreference) -> String {
        switch option {
        case .alphaX: return "AlphaX"
        case .native: return String(localized: "settings.player_type.native")
        case .vlc: return String(localized: "settings.player_type.vlc")
        }
    }

    private func cyclePlayerType() {
        let current = PlayerTypePreference(rawValue: playerTypeRaw) ?? .native
        let all = PlayerTypePreference.availableCases
        guard let index = all.firstIndex(of: current) else { return }
        playerTypeRaw = all[(index + 1) % all.count].rawValue
    }

    private func cycleStreamFormat() {
        let current = StreamFormatPreference(rawValue: streamFormatRaw) ?? .automatic
        let all = StreamFormatPreference.allCases
        guard let index = all.firstIndex(of: current) else { return }
        streamFormatRaw = all[(index + 1) % all.count].rawValue
    }

    private func cycleTimeFormat() {
        let current = TimeFormatPreference(rawValue: timeFormatRaw) ?? .twentyFour
        let all = TimeFormatPreference.allCases
        guard let index = all.firstIndex(of: current) else { return }
        timeFormatRaw = all[(index + 1) % all.count].rawValue
    }

    private func cyclePlaybackMode() {
        if AppSettingsStore.forceAutomaticPlaybackModeForStability {
            playbackModeRaw = PlaybackModePreference.automatic.rawValue
            return
        }
        let current = PlaybackModePreference(rawValue: playbackModeRaw) ?? .automatic
        let all = PlaybackModePreference.allCases
        guard let index = all.firstIndex(of: current) else { return }
        playbackModeRaw = all[(index + 1) % all.count].rawValue
    }

    private func selectableValueRow(
        icon: String,
        title: String,
        trailingValue: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            settingsRowContent(icon: icon, title: title, trailingValue: trailingValue)
        }
        .buttonStyle(.plain)
        #if os(tvOS)
        .focusable()
        #endif
    }

    private func settingsRow(icon: String, title: String, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            settingsRowContent(icon: icon, title: title, badge: badge)
        }
        .buttonStyle(.plain)
        #if os(tvOS)
        .focusable()
        #endif
    }

    private func settingsRowContent(
        icon: String,
        title: String,
        badge: String? = nil,
        trailingValue: String? = nil
    ) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(Color.alphaXAccent)
                .frame(width: layout.deviceClass == .tv ? 40 : 28)
            Text(title)
                .font(.alphaXBody)
                .foregroundColor(.white)
            Spacer()
            if let trailingValue {
                Text(trailingValue)
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }
            if let badge {
                Text(badge)
                    .font(.alphaXCaption)
                    .foregroundColor(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.white.opacity(0.5))
        }
        .padding(.vertical, AlphaXSpacing.sm)
        .frame(minHeight: layout.deviceClass == .tv ? 66 : 44)
    }
}

// MARK: — Card Section

private struct SettingsCardSection<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.alphaXAccent)
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.2)
                    .foregroundColor(Color.alphaXAccent.opacity(0.9))
                Spacer()
            }
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(Color.alphaXAccent.opacity(0.08))

            // Content
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, AlphaXSpacing.lg)
        }
        .background(Color.alphaXBgMid.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}
