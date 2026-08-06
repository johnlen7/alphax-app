import SwiftUI
#if os(iOS)
import UIKit
#endif

struct HomeView: View {
    @Environment(\.layoutMetrics) private var layout

    @Binding var isLoggedIn: Bool
    var isDemoMode: Bool = false
    let onLogout: () -> Void
    let onReload: () -> Void
    let onNavigate: (HomeDestination) -> Void

    private struct CompactGridMetrics {
        let spacing: CGFloat
        let liveHeight: CGFloat
        let itemHeight: CGFloat
        let utilHeight: CGFloat
        let cardVisualScale: CGFloat
        let utilVisualScale: CGFloat
    }

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            let safeTop = geometry.safeAreaInsets.top
            let safeBottom = geometry.safeAreaInsets.bottom
            let safeLeading = geometry.safeAreaInsets.leading
            let safeTrailing = geometry.safeAreaInsets.trailing
            let shortSide = min(w, h)
            let screenBounds = UIScreen.main.bounds
            let logoHeight = resolvedLogoHeight(forWidth: w, height: h)
            let basePadding = max(AlphaXSpacing.md, min(AlphaXSpacing.xl, shortSide * 0.045))
            let paddingLeading = max(basePadding, safeLeading)
            let paddingTrailing = max(basePadding, safeTrailing)
            let availableWidth = max(260, w - paddingLeading - paddingTrailing)
            let contentWidth = resolvedContentWidth(forWidth: w, height: h, availableWidth: availableWidth)
            let viewportHeight = max(280, h - safeTop - safeBottom)
            let cardSpacing = max(AlphaXSpacing.sm, min(AlphaXSpacing.lg, shortSide * 0.025))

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
                .ignoresSafeArea()

                // Purple ambient glow
                RadialGradient(
                    colors: [
                        Color.alphaXGrad4.opacity(0.3),
                        Color.alphaXGrad3.opacity(0.12),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: min(screenBounds.width, screenBounds.height) * 0.05,
                    endRadius: max(screenBounds.width, screenBounds.height) * 0.7
                )
                .ignoresSafeArea()

                // Top-down vignette for depth
                LinearGradient(
                    colors: [
                        Color.alphaXBgDark.opacity(0.4),
                        Color.clear,
                        Color.alphaXBgDark.opacity(0.5)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        if isDemoMode {
                            demoBanner
                                .padding(.horizontal, paddingLeading)
                                .padding(.top, safeTop + 6)
                        }

                        regularHomeLayout(
                            width: w,
                            height: h,
                            viewportHeight: viewportHeight,
                            logoHeight: logoHeight,
                            contentWidth: contentWidth,
                            cardSpacing: cardSpacing
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.leading, paddingLeading)
                        .padding(.trailing, paddingTrailing)
                        .padding(.top, isDemoMode ? AlphaXSpacing.sm : safeTop + 8)
                        .padding(.bottom, bottomSafeMargin(for: safeBottom, isPortraitLayout: h >= w))
                    }
                }

            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }

    private func regularHomeLayout(
        width: CGFloat,
        height: CGFloat,
        viewportHeight: CGFloat,
        logoHeight: CGFloat,
        contentWidth: CGFloat,
        cardSpacing: CGFloat
    ) -> some View {
        let isPortraitLayout = height >= width
        let isIPadPortrait = layout.deviceClass == .iPad && isPortraitLayout
        let isIPhoneLandscape = layout.deviceClass == .iPhone && !isPortraitLayout
        let contentAlignment: Alignment = isIPadPortrait ? .bottom : .top
        let logoWidth = isIPadPortrait
            ? min(contentWidth * 0.84, 560)
            : (layout.deviceClass == .iPhone && isPortraitLayout
                ? min(contentWidth * 0.84, 420)
                : min(contentWidth * 0.7, layout.deviceClass == .tv ? 620 : 480))
        let gridTopSpacing = isIPadPortrait
            ? max(24, viewportHeight * 0.048)
            : (isIPhoneLandscape ? max(10, viewportHeight * 0.035) : max(10, viewportHeight * 0.02))
        let minimumGridHeight: CGFloat = layout.deviceClass == .tv ? 300 : 180
        let gridHeight = max(minimumGridHeight, viewportHeight - logoHeight - gridTopSpacing - 16)

        return VStack(spacing: 0) {
            Image("logo_alphax")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: logoWidth, height: logoHeight)
                .frame(maxWidth: .infinity, alignment: .center)

            homeGrid(
                cardSpacing: cardSpacing,
                availableHeight: gridHeight,
                availableWidth: contentWidth,
                isPortraitLayout: isPortraitLayout
            )
            .padding(.top, gridTopSpacing)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: contentWidth)
        .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: contentAlignment)
    }

    private var demoBanner: some View {
        Button {
            onNavigate(.changelist)
        } label: {
            HStack(spacing: AlphaXSpacing.sm) {
                Image(systemName: "sparkles.tv.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.alphaXGold, Color.alphaXAccent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text(String(localized: "demo.mode.banner"))
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))
            }
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.alphaXBgMid.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.alphaXAccent.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(String(localized: "home.configure_server")))
    }

    private func bottomSafeMargin(for safeBottom: CGFloat, isPortraitLayout: Bool) -> CGFloat {
        switch layout.deviceClass {
        case .iPhone:
            return max(28, safeBottom + 18)
        case .iPad:
            if isPortraitLayout {
                return max(8, safeBottom + 4)
            }
            return max(24, safeBottom + 14)
        case .tv:
            return max(30, safeBottom + 20)
        }
    }

    @ViewBuilder
    private func homeGrid(
        cardSpacing: CGFloat,
        availableHeight: CGFloat,
        availableWidth: CGFloat,
        isPortraitLayout: Bool = false
    ) -> some View {
        let shouldUseCompactGrid: Bool = {
            switch layout.deviceClass {
            case .iPhone:
                // iPhone: portrait always compact, landscape always wide
                return isPortraitLayout
            case .iPad:
                // Avoid compact 5-row stack in short landscape windows.
                if !isPortraitLayout && availableHeight < 360 {
                    return false
                }
                return isPortraitLayout || availableWidth < 980
            case .tv:
                return false
            }
        }()

        if shouldUseCompactGrid {
            compactHomeGrid(
                cardSpacing: cardSpacing,
                availableHeight: availableHeight,
                availableWidth: availableWidth,
                isPortraitLayout: isPortraitLayout
            )
        } else {
            wideHomeGrid(
                cardSpacing: cardSpacing,
                availableHeight: availableHeight,
                availableWidth: availableWidth
            )
        }
    }

    private func compactHomeGrid(
        cardSpacing: CGFloat,
        availableHeight: CGFloat,
        availableWidth: CGFloat,
        isPortraitLayout: Bool
    ) -> some View {
        let isIPadPortrait = layout.deviceClass == .iPad && isPortraitLayout
        let maxGridWidth = layout.deviceClass == .iPad ? min(availableWidth, 920) : availableWidth
        let preferredCompactSpacing = resolvedCompactGridSpacing(
            fallbackSpacing: cardSpacing,
            availableWidth: maxGridWidth,
            availableHeight: availableHeight,
            isPortraitLayout: isPortraitLayout
        )
        var metrics = resolvedCompactGridMetrics(
            availableHeight: availableHeight,
            preferredSpacing: preferredCompactSpacing,
            isPortraitLayout: isPortraitLayout
        )
        if layout.deviceClass == .iPhone && isPortraitLayout {
            metrics = CompactGridMetrics(
                spacing: 14,
                liveHeight: metrics.liveHeight,
                itemHeight: metrics.itemHeight,
                utilHeight: metrics.utilHeight,
                cardVisualScale: metrics.cardVisualScale,
                utilVisualScale: metrics.utilVisualScale
            )
        }
        var verticalPadding = isIPadPortrait
            ? max(8, metrics.spacing * 0.56)
            : (layout.deviceClass == .iPhone && isPortraitLayout
                ? max(6, metrics.spacing * 0.5)
                : max(4, metrics.spacing * 0.35))
        #if os(iOS)
        let screenScale = UIScreen.main.scale
        if screenScale > 0 {
            verticalPadding = (verticalPadding * screenScale).rounded(.down) / screenScale
        }
        #endif

        let uniformSpacing = metrics.spacing

        return VStack(spacing: uniformSpacing) {
            homeCard(
                dest: .live,
                icon: "tv",
                label: String(localized: "home.live"),
                isLarge: true,
                visualScale: metrics.cardVisualScale
            )
            .frame(height: metrics.liveHeight)

            HStack(spacing: uniformSpacing) {
                homeCard(
                    dest: .movies,
                    icon: "film",
                    label: String(localized: "home.movies"),
                    visualScale: metrics.cardVisualScale
                )
                .frame(height: metrics.itemHeight)
                homeCard(
                    dest: .series,
                    icon: "play.rectangle",
                    label: String(localized: "home.series"),
                    visualScale: metrics.cardVisualScale
                )
                .frame(height: metrics.itemHeight)
            }

            HStack(spacing: uniformSpacing) {
                homeCard(
                    dest: .account,
                    icon: "person.crop.rectangle",
                    label: String(localized: "home.account"),
                    visualScale: metrics.cardVisualScale
                )
                .frame(height: metrics.itemHeight)
                homeCard(
                    dest: .changelist,
                    icon: "square.grid.2x2",
                    label: String(localized: "home.changelist"),
                    visualScale: metrics.cardVisualScale
                )
                .frame(height: metrics.itemHeight)
            }

            HStack(spacing: uniformSpacing) {
                homeUtilCard(
                    dest: .settings,
                    icon: "gearshape",
                    label: String(localized: "home.settings"),
                    visualScale: metrics.utilVisualScale
                )
                .frame(height: metrics.utilHeight)
                homeUtilCard(
                    dest: .reload,
                    icon: "arrow.clockwise",
                    label: String(localized: "home.reload"),
                    visualScale: metrics.utilVisualScale
                )
                .frame(height: metrics.utilHeight)
            }

            homeUtilCard(
                dest: .logout,
                icon: "rectangle.portrait.and.arrow.right",
                label: String(localized: "home.logout"),
                visualScale: metrics.utilVisualScale
            )
            .frame(height: metrics.utilHeight)
        }
        .frame(maxWidth: maxGridWidth)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, verticalPadding)
    }

    private func resolvedCompactGridSpacing(
        fallbackSpacing: CGFloat,
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        isPortraitLayout: Bool
    ) -> CGFloat {
        if layout.deviceClass == .iPad && isPortraitLayout {
            // Adapt spacing to both width and height so portrait iPads of different sizes keep a
            // consistent visual rhythm and avoid cards feeling cramped.
            let widthDriven = availableWidth * 0.021
            let heightDriven = availableHeight * 0.015
            let blended = (widthDriven * 0.55) + (heightDriven * 0.45)
            return min(22, max(12, blended))
        }
        return fallbackSpacing
    }

    private func wideHomeGrid(
        cardSpacing: CGFloat,
        availableHeight: CGFloat,
        availableWidth: CGFloat
    ) -> some View {
        let totalHeight = max(240, min(420, availableHeight))
        let mainRowHeight = max(86, (totalHeight - cardSpacing) / 2)
        let utilityItemHeight = max(52, (totalHeight - cardSpacing * 2) / 3)
        let usableWidth = max(320, availableWidth - cardSpacing * 2)
        let leftColumnWidth = usableWidth * 0.28
        let middleWidth = usableWidth * 0.44
        let utilityColumnWidth = usableWidth * 0.28
        let middleCardWidth = max(120, (middleWidth - cardSpacing) / 2)

        return HStack(alignment: .top, spacing: cardSpacing) {
            homeCard(dest: .live, icon: "tv", label: String(localized: "home.live"), isLarge: true)
                .frame(width: leftColumnWidth, height: totalHeight)

            VStack(spacing: cardSpacing) {
                HStack(spacing: cardSpacing) {
                    homeCard(dest: .movies, icon: "film", label: String(localized: "home.movies"))
                        .frame(width: middleCardWidth, height: mainRowHeight)
                    homeCard(dest: .series, icon: "play.rectangle", label: String(localized: "home.series"))
                        .frame(width: middleCardWidth, height: mainRowHeight)
                }

                HStack(spacing: cardSpacing) {
                    homeCard(dest: .account, icon: "person.crop.rectangle", label: String(localized: "home.account"))
                        .frame(width: middleCardWidth, height: mainRowHeight)
                    homeCard(dest: .changelist, icon: "square.grid.2x2", label: String(localized: "home.changelist"))
                        .frame(width: middleCardWidth, height: mainRowHeight)
                }
            }
            .frame(width: middleWidth, height: totalHeight)

            VStack(spacing: cardSpacing) {
                homeUtilCard(dest: .settings, icon: "gearshape", label: String(localized: "home.settings"))
                    .frame(height: utilityItemHeight)
                homeUtilCard(dest: .reload, icon: "arrow.clockwise", label: String(localized: "home.reload"))
                    .frame(height: utilityItemHeight)
                homeUtilCard(dest: .logout, icon: "rectangle.portrait.and.arrow.right", label: String(localized: "home.logout"))
                    .frame(height: utilityItemHeight)
            }
            .frame(width: utilityColumnWidth, height: totalHeight)
        }
        .frame(maxWidth: availableWidth)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, max(2, cardSpacing * 0.4))
    }

    private func homeCard(
        dest: HomeDestination,
        icon: String,
        label: String,
        isLarge: Bool = false,
        visualScale: CGFloat = 1
    ) -> some View {
        let scale = max(0.62, min(1.05, visualScale))
        let iconSize: CGFloat = {
            let baseSize: CGFloat
            if isLarge {
                baseSize = layout.deviceClass == .iPad ? layout.iconSize(.large) + 2 : layout.iconSize(.large) + 2
            } else {
                baseSize = layout.deviceClass == .iPad ? layout.iconSize(.medium) + 3 : layout.iconSize(.medium) + 1
            }
            return baseSize * scale
        }()
        let textBaseSize: CGFloat = {
            if isLarge {
                return layout.deviceClass == .iPad ? 24 : 20
            }
            return layout.deviceClass == .iPad ? 19 : 17
        }()
        let textFont: Font = .system(size: textBaseSize * scale, weight: .semibold)
        let cornerRadius = max(12, 18 * scale)
        let contentPadding = max(10, AlphaXSpacing.xl * scale)
        let verticalSpacing = max(4, (isLarge ? AlphaXSpacing.lg : AlphaXSpacing.md) * scale)

        return AlphaXCard(
            action: { trigger(dest) },
            cornerRadius: cornerRadius,
            contentPadding: contentPadding,
            accessibilityLabel: label,
            shadowColor: compactHomeCardShadowColor,
            shadowRadius: compactHomeCardShadowRadius,
            shadowY: compactHomeCardShadowY
        ) {
            VStack(spacing: verticalSpacing) {
                Image(systemName: icon)
                    .font(.system(size: iconSize))
                    .foregroundColor(.white)

                Text(label)
                    .font(textFont)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
            }
        }
    }

    private func homeUtilCard(
        dest: HomeDestination,
        icon: String,
        label: String,
        visualScale: CGFloat = 1
    ) -> some View {
        let scale = max(0.7, min(1.05, visualScale))
        let baseIconSize: CGFloat = layout.deviceClass == .iPad ? layout.iconSize(.small) : layout.iconSize(.small) + 1
        let utilIconSize: CGFloat = baseIconSize * scale
        let baseFontSize: CGFloat = layout.deviceClass == .iPad ? 17 : 15
        let utilTextFont: Font = .system(size: baseFontSize * scale, weight: .semibold)
        let cornerRadius = max(12, 18 * scale)
        let horizontalPadding = max(10, AlphaXSpacing.md * scale)
        let contentSpacing = max(6, AlphaXSpacing.sm * scale)

        return AlphaXCard(
            action: { trigger(dest) },
            cornerRadius: cornerRadius,
            contentPadding: horizontalPadding,
            accessibilityLabel: label,
            shadowColor: compactHomeCardShadowColor,
            shadowRadius: compactHomeCardShadowRadius,
            shadowY: compactHomeCardShadowY
        ) {
            HStack(spacing: contentSpacing) {
                Image(systemName: icon)
                    .font(.system(size: utilIconSize, weight: .semibold))
                    .foregroundColor(.white)

                Text(label)
                    .font(utilTextFont)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resolvedCompactGridMetrics(
        availableHeight: CGFloat,
        preferredSpacing: CGFloat,
        isPortraitLayout: Bool
    ) -> CompactGridMetrics {
        let isPhone = layout.deviceClass == .iPhone
        let isIPhonePortrait = isPhone && isPortraitLayout
        let isIPadPortrait = layout.deviceClass == .iPad && isPortraitLayout
        let maxGridHeight: CGFloat = {
            switch layout.deviceClass {
            case .iPhone: return 500
            case .iPad: return isIPadPortrait ? 590 : 620
            case .tv: return 700
            }
        }()
        let effectiveHeight = min(availableHeight, maxGridHeight)
        let baseMinSpacing: CGFloat = {
            if isIPhonePortrait { return 14 }
            return isPhone ? 8 : (isIPadPortrait ? 12 : 10)
        }()
        let baseMaxSpacing: CGFloat = {
            if isIPhonePortrait { return 14 }
            return isPhone ? 14 : (isIPadPortrait ? 22 : 18)
        }()
        var spacing: CGFloat = {
            if isIPhonePortrait { return 14 }
            return min(baseMaxSpacing, max(baseMinSpacing, preferredSpacing + (isPhone ? 0.8 : 1.2)))
        }()
        let liveToItemRatio: CGFloat = isPhone ? 1.30 : 1.40
        // Util cards use horizontal layout (icon beside text) needing less vertical space
        // than main cards (icon above text). A shorter util row equalizes perceived gaps.
        let utilToItemRatio: CGFloat = 0.72
        let minimumItemHeight: CGFloat = isPhone ? 50 : (isIPadPortrait ? 60 : 58)
        let minimumUtilHeight: CGFloat = 44
        let maximumItemHeight: CGFloat = isPhone ? 96 : (isIPadPortrait ? 106 : 122)
        let maximumLiveHeight: CGFloat = isPhone ? 148 : (isIPadPortrait ? 168 : 190)

        if isIPadPortrait {
            spacing = min(baseMaxSpacing, max(baseMinSpacing, spacing + 2.4))
        }

        // Distribute height: 1×live + 2×item + 2×util = rowContentHeight
        var rowContentHeight = max(120, effectiveHeight - spacing * 4)
        let denominator = liveToItemRatio + 2 + 2 * utilToItemRatio
        var itemHeight = rowContentHeight / denominator
        var liveHeight = itemHeight * liveToItemRatio
        var utilHeight = itemHeight * utilToItemRatio
        itemHeight = min(maximumItemHeight, itemHeight)
        liveHeight = min(maximumLiveHeight, liveHeight)

        let usedRows = liveHeight + itemHeight * 2 + utilHeight * 2
        if usedRows > rowContentHeight {
            let compression = rowContentHeight / usedRows
            liveHeight *= compression
            itemHeight *= compression
            utilHeight *= compression
        }

        if itemHeight < minimumItemHeight {
            if isIPhonePortrait {
                rowContentHeight = max(120, effectiveHeight - spacing * 4)
                itemHeight = max(44, rowContentHeight / denominator)
                liveHeight = itemHeight * liveToItemRatio
                utilHeight = itemHeight * utilToItemRatio
            } else {
            let minimumRowTotal = minimumItemHeight * 2 + max(minimumUtilHeight, minimumItemHeight * utilToItemRatio) * 2 + (minimumItemHeight * liveToItemRatio)
            let minAdaptiveSpacing: CGFloat = isIPhonePortrait ? 8 : 6
            let maxSpacingThatStillFits = max(minAdaptiveSpacing, (effectiveHeight - minimumRowTotal) / 4)
            spacing = max(minAdaptiveSpacing, min(spacing, maxSpacingThatStillFits))
            rowContentHeight = max(120, effectiveHeight - spacing * 4)
            itemHeight = rowContentHeight / denominator
            liveHeight = itemHeight * liveToItemRatio
            utilHeight = itemHeight * utilToItemRatio

            let recomputedRows = liveHeight + itemHeight * 2 + utilHeight * 2
            if recomputedRows > rowContentHeight {
                let compression = rowContentHeight / recomputedRows
                liveHeight *= compression
                itemHeight *= compression
                utilHeight *= compression
            }
            }
        }

        utilHeight = max(minimumUtilHeight, utilHeight)

        #if os(iOS)
        let screenScale = UIScreen.main.scale
        if screenScale > 0 {
            spacing = (spacing * screenScale).rounded(.down) / screenScale
            itemHeight = (itemHeight * screenScale).rounded(.down) / screenScale
            liveHeight = (liveHeight * screenScale).rounded(.down) / screenScale
            utilHeight = (utilHeight * screenScale).rounded(.down) / screenScale
        }
        #endif

        let cardVisualScale = max(0.6, min(1, itemHeight / (isPhone ? 84 : 96)))
        let utilVisualScale = max(0.68, min(1, utilHeight / (isPhone ? 60 : 72)))

        return CompactGridMetrics(
            spacing: spacing,
            liveHeight: liveHeight,
            itemHeight: itemHeight,
            utilHeight: utilHeight,
            cardVisualScale: cardVisualScale,
            utilVisualScale: utilVisualScale
        )
    }

    private var compactHomeCardShadowColor: Color {
        if layout.deviceClass == .iPhone {
            return .black.opacity(0.18)
        }
        return .black.opacity(0.4)
    }

    private var compactHomeCardShadowRadius: CGFloat {
        layout.deviceClass == .iPhone ? 3 : 8
    }

    private var compactHomeCardShadowY: CGFloat {
        layout.deviceClass == .iPhone ? 1 : 4
    }

    private func trigger(_ destination: HomeDestination) {
        #if os(iOS)
        switch destination {
        case .live, .movies, .series, .search, .favorites, .continueWatching, .account, .changelist:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        default:
            break
        }
        #endif

        switch destination {
        case .logout:
            onLogout()
        case .reload:
            onReload()
        default:
            onNavigate(destination)
        }
    }

    private func resolvedContentWidth(forWidth width: CGFloat, height: CGFloat, availableWidth: CGFloat) -> CGFloat {
        let isPortrait = height >= width
        switch layout.deviceClass {
        case .iPhone:
            // Landscape: use full available width for the 3-column grid
            return min(availableWidth, isPortrait ? 460 : availableWidth)
        case .iPad:
            return min(availableWidth, isPortrait ? 920 : 1180)
        case .tv:
            return min(availableWidth, 1500)
        }
    }

    private func resolvedLogoHeight(forWidth width: CGFloat, height: CGFloat) -> CGFloat {
        let isPortrait = height >= width
        switch layout.deviceClass {
        case .tv:
            return min(max(118, height * 0.26), 320)
        case .iPad:
            if isPortrait {
                return max(138, min(210, height * 0.18))
            }
            return max(140, min(220, height * 0.26))
        case .iPhone:
            if !isPortrait {
                // Landscape: slightly larger logo for brand visibility while
                // keeping the 3-column grid comfortably above minimum heights.
                return max(58, min(80, height * 0.22))
            }
            return max(130, min(190, height * 0.23))
        }
    }
}

enum HomeDestination: Hashable {
    case live
    case movies
    case series
    case search
    case favorites
    case continueWatching
    case account
    case changelist
    case settings
    case reload
    case logout
}
