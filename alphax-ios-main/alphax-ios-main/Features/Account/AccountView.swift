import SwiftUI

/// Conta — cross-references the device's activation state with the connected
/// media server account, so the user always sees a meaningful summary even
/// when there's no Xtream/M3U session yet (trial, just-paired panel, etc).
struct AccountView: View {
    @Environment(\.layoutMetrics) private var layout
    @ObservedObject private var activationGate = ActivationGate.shared
    @ObservedObject private var activationStore = ActivationStore.shared

    let userInfo: UserInfo?
    let onBack: () -> Void

    private static let accountDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = .current
        formatter.timeZone = .current
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter
    }()

    private static let fallbackDateParsers: [DateFormatter] = {
        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd"
        ]
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = format
            return formatter
        }
    }()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.alphaXBgMid, Color.alphaXBgDark],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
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

                    Text(String(localized: "account.title"))
                        .font(.alphaXH1)
                        .foregroundColor(.white)

                    activationCard

                    if let info = userInfo {
                        serverCard(info)
                    }
                }
                .padding(.top, AlphaXSpacing.xl)
                .padding(.bottom, AlphaXSpacing.xxl)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Activation card (always visible, shape depends on status)

    private var activationCard: some View {
        sectionCard(
            iconName: activationIconName,
            iconColor: Color.alphaXAccent,
            title: String(localized: "account.section.activation")
        ) {
            row(String(localized: "account.activation_status"), activationStatusText)
            divider
            row(String(localized: "account.device_id"), DeviceMAC.current, monospaced: true)

            if case .unlockedPanel = activationGate.status {
                if let name = activationStore.panelDisplayName, !name.isEmpty {
                    divider
                    row(String(localized: "account.linked_account"), name)
                }
                if let expires = activationStore.panelExpiresAt, !expires.isEmpty {
                    divider
                    row(String(localized: "account.access_expires"), formatAccountDate(expires, allowUnlimited: true))
                }
                divider
                row(String(localized: "account.allowed_inputs"), allowedInputsSummary)
            }
        }
    }

    // MARK: - Server card (only when Xtream session exists)

    private func serverCard(_ info: UserInfo) -> some View {
        sectionCard(
            iconName: "server.rack",
            iconColor: Color.alphaXAccent,
            title: String(localized: "account.section.server")
        ) {
            row(String(localized: "account.user"), info.username ?? "-")
            divider
            row(String(localized: "account.status"), info.status ?? info.message ?? "-")
            divider
            row(String(localized: "account.expires"), formatAccountDate(info.expDate, allowUnlimited: true))
            divider
            row(String(localized: "account.active"), info.activeCons ?? "-")
            divider
            row(String(localized: "account.max"), info.maxConnections ?? "-")
            divider
            row(String(localized: "account.created"), formatAccountDate(info.createdAt, allowUnlimited: false))
        }
    }

    // MARK: - Layout primitives

    private func sectionCard<Content: View>(
        iconName: String,
        iconColor: Color,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: AlphaXSpacing.sm) {
                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(iconColor)
                Text(title)
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.6))
                    .textCase(.uppercase)
                Spacer()
            }
            .padding(.bottom, AlphaXSpacing.md)

            VStack(alignment: .leading, spacing: AlphaXSpacing.xs) {
                content()
            }
        }
        .padding(AlphaXSpacing.xl)
        .frame(maxWidth: layout.accountCardWidth)
        .background(Color.alphaXBgMid.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, AlphaXSpacing.lg)
    }

    private var divider: some View {
        Divider()
            .background(Color.white.opacity(0.10))
            .padding(.vertical, AlphaXSpacing.xs)
    }

    private func row(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.alphaXBodyBold)
                .foregroundColor(.white.opacity(0.8))
            Spacer()
            Text(value)
                .font(monospaced ? .system(.body, design: .monospaced) : .alphaXBody)
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, AlphaXSpacing.xs)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Activation summaries

    private var activationIconName: String {
        switch activationGate.status {
        case .unlockedIAP:   return "checkmark.seal.fill"
        case .unlockedPanel: return "link.circle.fill"
        case .trial:         return "clock.fill"
        case .locked, .loading: return "lock.fill"
        }
    }

    private var activationStatusText: String {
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

    private var allowedInputsSummary: String {
        let f = activationGate.effectiveFeatures
        var items: [String] = []
        if f.allowM3UURL    { items.append(String(localized: "account.input.m3u_url")) }
        if f.allowM3UUpload { items.append(String(localized: "account.input.m3u_upload")) }
        if f.allowXtreamLogin { items.append(String(localized: "account.input.xtream")) }
        return items.isEmpty ? "-" : items.joined(separator: " · ")
    }

    // MARK: - Date formatting (shared with both cards)

    private func formatAccountDate(_ rawValue: String?, allowUnlimited: Bool) -> String {
        guard let rawValue = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines), !rawValue.isEmpty else {
            return "-"
        }

        let normalized = rawValue.lowercased()
        if allowUnlimited && isUnlimitedToken(normalized) {
            return "∞"
        }

        if let timestamp = TimeInterval(rawValue) {
            if allowUnlimited && timestamp <= 0 {
                return "∞"
            }
            return formatUnixDate(timestamp)
        }

        for parser in Self.fallbackDateParsers {
            if let parsedDate = parser.date(from: rawValue) {
                return Self.accountDateFormatter.string(from: parsedDate)
            }
        }

        return rawValue
    }

    private func isUnlimitedToken(_ token: String) -> Bool {
        token == "0" || token == "-1" || token == "null" || token == "none" || token == "unlimited"
    }

    private func formatUnixDate(_ rawTimestamp: TimeInterval) -> String {
        let timestamp = rawTimestamp > 9_999_999_999 ? rawTimestamp / 1000 : rawTimestamp
        let date = Date(timeIntervalSince1970: timestamp)
        return Self.accountDateFormatter.string(from: date)
    }
}
