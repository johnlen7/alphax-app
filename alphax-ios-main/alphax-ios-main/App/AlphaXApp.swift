// AlphaX — App entry
// iPhone/iPad support portrait + landscape.

import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
private enum AppOrientationPolicy {
    static var mask: UIInterfaceOrientationMask = .all
}

private final class AlphaXAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppOrientationPolicy.mask
    }
}
#endif

@main
struct AlphaXApp: App {
    private static let catalogFetchTimestampKey = "catalog_last_fetched_at"
    private static let catalogTTL: TimeInterval = 24 * 60 * 60

    #if os(iOS)
    @UIApplicationDelegateAdaptor(AlphaXAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    #endif

    init() {
        // Detect fresh install/reinstall and wipe stale Keychain from previous install.
        KeychainHelper.clearKeychainIfFreshInstall()

        // More aggressive cache helps posters appear faster after first load.
        URLCache.shared = URLCache(
            memoryCapacity: 120 * 1024 * 1024,
            diskCapacity: 600 * 1024 * 1024
        )

        // Migration: default to native player.
        // Preserve .vlc if the user already selected it.
        let defaults = UserDefaults.standard
        let currentPlayerType = defaults.string(forKey: AppSettingsStore.Keys.playerType)
        if currentPlayerType == nil || currentPlayerType == PlayerTypePreference.alphaX.rawValue {
            defaults.set(PlayerTypePreference.native.rawValue, forKey: AppSettingsStore.Keys.playerType)
        }

        #if os(iOS)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        #endif
    }

    @StateObject private var auth = AuthViewModel()
    @StateObject private var networkMonitor = NetworkMonitor.shared
    @ObservedObject private var activationGate = ActivationGate.shared
    @ObservedObject private var iapManager = IAPManager.shared
    @State private var currentDestination: HomeDestination?
    @State private var detailContent: DetailView.Content?
    @State private var fullScreenPlayerRequest: PlayerPresentationRequest?
    @State private var activeCoordinator: PlaybackCoordinator?
    @State private var vodLookupCache: [VodStream]?
    @State private var seriesLookupCache: [SeriesInfo]?
    @AppStorage("has_accepted_disclaimer") private var hasAcceptedDisclaimer = false
    @State private var isShowingSplash = true
    @State private var showTrialPaywall = false
    @State private var didPrewarmCatalogCategories = false
    @State private var didHandleLaunchAutomation = false
    @StateObject private var liveTVViewModel = LiveTVViewModel()
    @StateObject private var moviesViewModel = MoviesViewModel()
    @StateObject private var seriesViewModel = SeriesViewModel()
    @State private var isBootstrappingDestination = false
    @State private var bootstrappingDestination: HomeDestination?
    @State private var destinationBootstrapTask: Task<Void, Never>?
    @State private var isReloadingCatalog = false
    @State private var catalogReloadProgress: Double = 0
    @State private var catalogReloadMessage: String = ""
    @State private var changelistBaseLoginCount: Int = 0
    @State private var showOnlineRestoredBanner = false
    @State private var onlineBannerTask: Task<Void, Never>?
    
    var body: some Scene {
        WindowGroup {
            Group {
                if isShowingSplash {
                    SplashView()
                } else if !hasAcceptedDisclaimer {
                    DisclaimerView(onAccept: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            hasAcceptedDisclaimer = true
                        }
                    })
                } else if !activationGate.isAppUsable {
                    // No active trial / IAP / paired entitlement — paywall.
                    PaywallView()
                } else {
                    // App is unlocked (IAP / paired) or trial is running. If
                    // no media server is configured, APIClient serves
                    // DemoCatalog data so the catalog stays browsable.
                    mainContent
                        .overlay(alignment: .top) {
                            if let daysLeft = activationGate.daysLeftInTrial {
                                TrialBannerView(daysLeft: daysLeft) {
                                    showTrialPaywall = true
                                }
                                .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .fullScreenCover(isPresented: $showTrialPaywall) {
                            PaywallView()
                        }
                }
            }
            #if os(iOS)
            .onAppear {
                updateAppOrientationPolicy()
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                updateAppOrientationPolicy()
                // Re-sync panel entitlement so playlist presets configured
                // by the customer in activate.php (Step 2) after pairing are
                // picked up the next time they bring the app to foreground.
                ActivationGate.shared.scheduleRefresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                updateAppOrientationPolicy()
            }
            #endif
            .onChange(of: auth.isLoggedIn) { isNowLoggedIn in
                if isNowLoggedIn {
                    if auth.loginCount > 0 || !isCatalogFresh {
                        if auth.loginCount > 0 {
                            resetCatalogCachesForFullReload()
                        }
                        triggerCatalogReload()
                    } else {
                        prewarmCatalogCategoriesIfNeeded()
                    }
                }
            }
            .onReceive(networkMonitor.$lastTransition) { transition in
                guard case .onlineRestored = transition else { return }
                onlineBannerTask?.cancel()
                onlineBannerTask = Task { @MainActor in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showOnlineRestoredBanner = true
                    }
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showOnlineRestoredBanner = false
                    }
                }
            }
            .task {
                guard isShowingSplash else { return }
                iapManager.bootstrap()
                ActivationStore.shared.reload()
                ActivationGate.shared.recompute()
                if case .unlockedPanel(_, let preset?) = activationGate.status,
                   !preset.isEmpty {
                    auth.applyPanelPreset(preset)
                } else {
                    auth.requireLoginForm()
                }
                // Refresh panel entitlement on cold start so any preset the
                // customer configured between sessions is applied.
                ActivationGate.shared.scheduleRefresh()
                withAnimation(.easeOut(duration: 0.12)) {
                    isShowingSplash = false
                }
            }
            .onChange(of: activationGate.status) { newStatus in
                // When the user pairs from the SignInView, apply preset creds.
                if case .unlockedPanel(_, let preset?) = newStatus, !preset.isEmpty {
                    auth.applyPanelPreset(preset)
                }
            }
            .onDisappear {
                onlineBannerTask?.cancel()
                onlineBannerTask = nil
            }
            .overlay(alignment: .top) {
                VStack(spacing: AlphaXSpacing.xs) {
                    if !networkMonitor.isConnected {
                        offlineBanner
                    }
                    if showOnlineRestoredBanner {
                        onlineRestoredBanner
                    }
                }
            }
            .fullScreenCover(item: Binding(
                get: { fullScreenPlayerRequest },
                set: { newValue in
                    fullScreenPlayerRequest = newValue
                    if newValue == nil {
                        activeCoordinator = nil
                    }
                }
            )) { item in
                if item.url.scheme == "demo" {
                    DemoPlayerView(
                        title: item.title,
                        isLive: item.isLive,
                        onDismiss: { fullScreenPlayerRequest = nil }
                    )
                    .ignoresSafeArea()
                } else {
                    VideoPlayerView(
                        url: item.url,
                        candidateURLs: item.candidateURLs,
                        title: item.title,
                        isFullScreen: true,
                        isLive: item.isLive,
                        initialStartTime: item.initialStartSeconds,
                        apiDurationSeconds: item.apiDurationSeconds,
                        coordinator: activeCoordinator,
                        onDismiss: {
                            fullScreenPlayerRequest = nil
                        },
                        onPlaybackEnded: item.onPlaybackEnded,
                        onProgressChanged: { currentTime, duration in
                            guard let context = activeCoordinator?.progressContext ?? item.progressContext else { return }
                            PlaybackProgressStore.shared.updateProgress(
                                context: context,
                                watchedSeconds: currentTime,
                                durationSeconds: duration
                            )
                        }
                    )
                        .ignoresSafeArea()
                }
            }
            .withAdaptiveLayout()
        }
    }

    #if os(iOS)
    private func updateAppOrientationPolicy() {
        let allowedMask = currentSupportedOrientationMask()
        AppOrientationPolicy.mask = allowedMask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    private func currentSupportedOrientationMask() -> UIInterfaceOrientationMask {
        switch UIDevice.current.userInterfaceIdiom {
        case .pad:
            return .all
        default:
            return .all
        }
    }

    private func playerTitle(for progressContext: PlaybackProgressContext?, isLive: Bool) -> String {
        let primary = progressContext?.episodeTitle ?? progressContext?.contentName ?? ""
        let fallback = progressContext?.contentName ?? ""
        return sanitizedPlayerTitle(primary, fallback: fallback, isLive: isLive)
    }

    private func sanitizedPlayerTitle(_ rawTitle: String, fallback: String, isLive: Bool) -> String {
        let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isLive else { return trimmedTitle }

        if isLiveLabel(trimmedTitle) {
            let fallbackTitle = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !isLiveLabel(fallbackTitle) else { return "" }
            return fallbackTitle
        }

        return trimmedTitle
    }

    private func isLiveLabel(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let normalized = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let candidates = [
            String(localized: "home.live"),
            String(localized: "player.live_badge")
        ]

        return candidates.contains {
            normalized == $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        }
    }

    #endif

    private var mainContent: some View {
        ZStack {
            HomeView(
                isLoggedIn: Binding(
                    get: { auth.isLoggedIn },
                    set: { if !$0 { auth.logout() } }
                ),
                isDemoMode: !auth.canRestoreSession,
                onLogout: { auth.logout() },
                onReload: { triggerCatalogReload() },
                onNavigate: { dest in
                    switch dest {
                    case .logout: auth.logout()
                    case .reload: triggerCatalogReload()
                    default: openDestination(dest)
                    }
                }
            )
            .zIndex(0)
            .allowsHitTesting(!hasOverlayContent)
            
            if let dest = currentDestination {
                overlayDimmer
                    .zIndex(1)
                
                destinationView(dest)
                    .transition(.move(edge: .trailing))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .zIndex(2)
            }

            if isBootstrappingDestination,
               let bootstrappingDestination,
               currentDestination == bootstrappingDestination {
                destinationBootstrapOverlay(for: bootstrappingDestination)
                    .allowsHitTesting(false)
                    .zIndex(3)
            }
            
            if let content = detailContent {
                overlayDimmer
                    .zIndex(4)
                DetailView(
                    content: content,
                    onBack: { detailContent = nil },
                    onWatch: { url, candidateURLs, initialStartSeconds, apiDurationSeconds, progressContext, onPlaybackEnded in
                        let isLive = false
                        let contentTitle = playerTitle(for: progressContext, isLive: isLive)
                        if let coordinator = activeCoordinator, fullScreenPlayerRequest != nil {
                            // Player already showing — seamless in-place transition (no dismiss/recreate).
                            coordinator.transition(
                                url: url,
                                candidateURLs: candidateURLs,
                                title: contentTitle,
                                isLive: isLive,
                                initialStartSeconds: initialStartSeconds,
                                apiDurationSeconds: apiDurationSeconds,
                                progressContext: progressContext,
                                onPlaybackEnded: onPlaybackEnded
                            )
                        } else {
                            // No player showing — create coordinator and present fullScreenCover.
                            let coordinator = PlaybackCoordinator(
                                url: url,
                                candidateURLs: candidateURLs,
                                title: contentTitle,
                                isLive: isLive,
                                initialStartSeconds: initialStartSeconds,
                                apiDurationSeconds: apiDurationSeconds,
                                progressContext: progressContext,
                                onPlaybackEnded: onPlaybackEnded
                            )
                            activeCoordinator = coordinator
                            fullScreenPlayerRequest = PlayerPresentationRequest(
                                url: url,
                                candidateURLs: candidateURLs,
                                title: contentTitle,
                                isLive: isLive,
                                initialStartSeconds: initialStartSeconds,
                                apiDurationSeconds: apiDurationSeconds,
                                progressContext: progressContext,
                                onPlaybackEnded: onPlaybackEnded
                            )
                        }
                        detailContent = nil
                    }
                )
                .transition(.move(edge: .trailing))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .zIndex(5)
            }

            if isReloadingCatalog {
                catalogReloadOverlay
                    .zIndex(6)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: currentDestination)
        .animation(.easeInOut(duration: 0.25), value: detailContent != nil)
        .task(id: auth.isLoggedIn) {
            guard auth.isLoggedIn else { return }
            prewarmCatalogCategoriesIfNeeded()
            handleLaunchAutomationIfNeeded()
        }
        .onChange(of: auth.isLoggedIn) { newValue in
            if newValue {
                currentDestination = nil
                prewarmCatalogCategoriesIfNeeded()
                handleLaunchAutomationIfNeeded()
            } else {
                stopDestinationBootstrap()
                vodLookupCache = nil
                seriesLookupCache = nil
                didPrewarmCatalogCategories = false
                didHandleLaunchAutomation = false
            }
        }
        .onChange(of: currentDestination) { newValue in
            if let newValue {
                if isCatalogDestination(newValue) {
                    startDestinationBootstrap(for: newValue)
                } else {
                    stopDestinationBootstrap()
                }
            } else {
                stopDestinationBootstrap()
            }
        }
    }

    private var hasOverlayContent: Bool {
        currentDestination != nil || detailContent != nil
    }

    private var shouldUseInsetDestinationLayout: Bool {
        #if canImport(UIKit)
        UIDevice.current.userInterfaceIdiom != .phone
        #else
        false
        #endif
    }

    @ViewBuilder
    private var overlayDimmer: some View {
        #if os(iOS)
        Color.black.opacity(shouldUseInsetDestinationLayout ? 0.3 : 0.42)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                // Intercepts touches so Home never receives taps while overlays are visible.
            }
        #else
        Color.black.opacity(shouldUseInsetDestinationLayout ? 0.3 : 0.42)
            .ignoresSafeArea()
            .contentShape(Rectangle())
        #endif
    }

    private func destinationBootstrapOverlay(for dest: HomeDestination) -> some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: AlphaXSpacing.sm) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.05)

                Text(destinationBootstrapTitle(for: dest))
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.95))
            }
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.vertical, AlphaXSpacing.md)
            .background(Color.alphaXBgMid.opacity(0.88))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private func destinationBootstrapTitle(for dest: HomeDestination) -> String {
        switch dest {
        case .live: return "Carregando canais..."
        case .movies: return "Carregando filmes..."
        case .series: return "Carregando séries..."
        default: return "Carregando..."
        }
    }
    
    @ViewBuilder
    private func destinationView(_ dest: HomeDestination) -> some View {
        switch dest {
        case .live:
            LiveTVView(
                viewModel: liveTVViewModel,
                onBack: { currentDestination = nil }
            )
        case .movies:
            MoviesView(
                viewModel: moviesViewModel,
                onBack: { currentDestination = nil },
                onSelectMovie: { movie in
                    detailContent = .vod(movie)
                }
            )
        case .series:
            SeriesView(
                viewModel: seriesViewModel,
                onBack: { currentDestination = nil },
                onSelectSeries: { series in
                    detailContent = .series(series)
                }
            )
        case .search:
            SearchView(
                onBack: { currentDestination = nil },
                onSelectMovie: { movie in
                    detailContent = .vod(movie)
                },
                onSelectSeries: { series in
                    detailContent = .series(series)
                },
                onSelectChannel: { _ in
                    // Navigate to Live TV when channel selected from search
                    openDestination(.live)
                }
            )
        case .favorites:
            FavoritesView(
                onBack: { currentDestination = nil },
                onSelectItem: { item in
                    Task {
                        await openCatalogItem(
                            contentId: item.content_id,
                            contentType: item.content_type,
                            contentName: item.content_name,
                            contentPoster: item.content_poster
                        )
                    }
                }
            )
        case .continueWatching:
            ContinueWatchingView(
                onBack: { currentDestination = nil },
                onSelectItem: { item in
                    Task {
                        await openCatalogItem(
                            contentId: item.content_id,
                            contentType: item.content_type,
                            contentName: item.content_name,
                            contentPoster: item.content_poster
                        )
                    }
                }
            )
        case .account:
            AccountView(userInfo: auth.userInfo, onBack: { currentDestination = nil })
        case .settings:
            SettingsView(
                onBack: { currentDestination = nil },
                onChangePlaylist: { currentDestination = .changelist },
                onReloadNow: { await reloadCatalogFromScratch() }
            )
        case .changelist:
            LoginView(onBack: { currentDestination = nil })
                .environmentObject(auth)
                .onAppear {
                    changelistBaseLoginCount = auth.loginCount
                    auth.clearFormForPlaylistChange()
                }
                .onChange(of: auth.loginCount) { newCount in
                    // Successful login with a new playlist: dismiss and force full catalog refresh.
                    guard newCount > changelistBaseLoginCount else { return }
                    currentDestination = nil
                    resetCatalogCachesForFullReload()
                    Task { await reloadCatalogFromScratch() }
                }
        case .reload, .logout:
            EmptyView()
        }
    }

    @MainActor
    private func openCatalogItem(
        contentId: String?,
        contentType: String?,
        contentName: String?,
        contentPoster: String?
    ) async {
        let type = (contentType ?? "").lowercased()

        if type.contains("live") || type.contains("channel") {
            openDestination(.live)
            return
        }

        if type.contains("vod") || type.contains("movie") || type.contains("filme") {
            await openVodItem(contentId: contentId, contentName: contentName, contentPoster: contentPoster)
            return
        }

        if type.contains("series") {
            await openSeriesItem(contentId: contentId, contentName: contentName, contentPoster: contentPoster)
            return
        }

        // Unknown content type: try VOD first, then series.
        await openVodItem(
            contentId: contentId,
            contentName: contentName,
            contentPoster: contentPoster,
            fallbackDestination: .movies
        )
        if detailContent == nil {
            await openSeriesItem(
                contentId: contentId,
                contentName: contentName,
                contentPoster: contentPoster,
                fallbackDestination: .series
            )
        }
    }

    @MainActor
    private func openVodItem(
        contentId: String?,
        contentName: String?,
        contentPoster: String?,
        fallbackDestination: HomeDestination = .movies
    ) async {
        let normalizedName = normalizedSearchName(contentName)
        let trimmedId = (contentId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // Fast path: open detail immediately when API already provides a stream id.
        if let streamId = Int(trimmedId) {
            let placeholderName = (contentName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            detailContent = .vod(
                VodStream(
                    num: nil,
                    name: placeholderName.isEmpty ? "VOD \(streamId)" : placeholderName,
                    streamType: nil,
                    streamId: streamId,
                    streamIcon: contentPoster,
                    rating: nil,
                    rating5based: nil,
                    added: nil,
                    categoryIds: nil,
                    containerExtension: nil,
                    customSid: nil,
                    directSource: nil
                )
            )
            currentDestination = nil
            return
        }

        let vodStreams: [VodStream]
        if let cached = vodLookupCache {
            vodStreams = cached
        } else if let fetched = try? await APIClient.shared.getVodStreams(categoryId: nil) {
            vodLookupCache = fetched
            vodStreams = fetched
        } else {
            openDestination(fallbackDestination)
            return
        }

        let match = vodStreams.first(where: { stream in
            normalizedSearchName(stream.name) == normalizedName && !normalizedName.isEmpty
        })

        if let match {
            detailContent = .vod(match)
            currentDestination = nil
        } else {
            openDestination(fallbackDestination)
        }
    }

    @MainActor
    private func openSeriesItem(
        contentId: String?,
        contentName: String?,
        contentPoster: String?,
        fallbackDestination: HomeDestination = .series
    ) async {
        let normalizedId = (contentId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = normalizedSearchName(contentName)

        // Fast path: open detail immediately when API already provides a series id.
        if !normalizedId.isEmpty {
            let placeholderName = (contentName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            detailContent = .series(
                SeriesInfo(
                    num: nil,
                    name: placeholderName.isEmpty ? "Series \(normalizedId)" : placeholderName,
                    seriesId: normalizedId,
                    cover: contentPoster,
                    plot: nil,
                    cast: nil,
                    director: nil,
                    genre: nil,
                    releaseDate: nil,
                    rating: nil,
                    rating5based: nil,
                    categoryIds: nil,
                    youtubeTrailer: nil
                )
            )
            currentDestination = nil
            return
        }

        let allSeries: [SeriesInfo]
        if let cached = seriesLookupCache {
            allSeries = cached
        } else if let fetched = try? await APIClient.shared.getSeries(categoryId: nil) {
            seriesLookupCache = fetched
            allSeries = fetched
        } else {
            openDestination(fallbackDestination)
            return
        }

        let match = allSeries.first(where: {
            normalizedSearchName($0.name) == normalizedName && !normalizedName.isEmpty
        })

        if let match {
            detailContent = .series(match)
            currentDestination = nil
        } else {
            openDestination(fallbackDestination)
        }
    }

    private func normalizedSearchName(_ value: String?) -> String {
        value?
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func prewarmCatalogCategoriesIfNeeded() {
        guard !didPrewarmCatalogCategories else { return }
        didPrewarmCatalogCategories = true
        Task(priority: .utility) {
            async let vodCategories = APIClient.shared.getVodCategories()
            async let seriesCategories = APIClient.shared.getSeriesCategories()
            _ = try? await (vodCategories, seriesCategories)
        }
    }

    private var isCatalogFresh: Bool {
        let lastFetch = UserDefaults.standard.double(forKey: Self.catalogFetchTimestampKey)
        guard lastFetch > 0 else { return false }
        return Date().timeIntervalSince1970 - lastFetch < Self.catalogTTL
    }

    private func markCatalogFetched() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.catalogFetchTimestampKey)
    }

    private func invalidateCatalogTimestamp() {
        UserDefaults.standard.removeObject(forKey: Self.catalogFetchTimestampKey)
    }

    private func handleLaunchAutomationIfNeeded() {
        guard !didHandleLaunchAutomation else { return }
        guard auth.isLoggedIn else { return }
        guard ProcessInfo.processInfo.arguments.contains("-debug_open_live") else { return }
        didHandleLaunchAutomation = true
        AppLogger.liveTV.info("launchAutomation — opening live destination from launch argument")
        openDestination(.live)
    }

    private func openDestination(_ destination: HomeDestination) {
        if destination == .live {
            AppLogger.liveTV.info("openDestination — entering live immediately (no bootstrap)")
            liveTVViewModel.prepareForEntry(resetSearch: true)
        }
        currentDestination = destination
    }

    private func isCatalogDestination(_ destination: HomeDestination) -> Bool {
        destination == .movies || destination == .series
    }

    private func isCatalogDestinationReady(_ destination: HomeDestination) -> Bool {
        switch destination {
        case .movies:
            return !moviesViewModel.categories.isEmpty && !moviesViewModel.movies.isEmpty
        case .series:
            return !seriesViewModel.categories.isEmpty && !seriesViewModel.seriesList.isEmpty
        default:
            return true
        }
    }

    private func startDestinationBootstrap(for destination: HomeDestination) {
        guard isCatalogDestination(destination) else { return }
        if isCatalogDestinationReady(destination) {
            stopDestinationBootstrap()
            return
        }

        destinationBootstrapTask?.cancel()
        isBootstrappingDestination = true
        bootstrappingDestination = destination

        destinationBootstrapTask = Task {
            await runWithTimeout(seconds: 20) {
                await bootstrapDestinationContent(destination)
            }

            await MainActor.run {
                guard bootstrappingDestination == destination else { return }
                isBootstrappingDestination = false
                bootstrappingDestination = nil
                destinationBootstrapTask = nil
            }
        }
    }

    private func stopDestinationBootstrap() {
        destinationBootstrapTask?.cancel()
        destinationBootstrapTask = nil
        isBootstrappingDestination = false
        bootstrappingDestination = nil
    }

    private func bootstrapDestinationContent(_ destination: HomeDestination) async {
        switch destination {
        case .movies:
            if moviesViewModel.categories.isEmpty {
                await moviesViewModel.loadCategories()
            }
            if moviesViewModel.movies.isEmpty {
                await moviesViewModel.loadMovies()
            }
        case .series:
            if seriesViewModel.categories.isEmpty {
                await seriesViewModel.loadCategories()
            }
            if seriesViewModel.seriesList.isEmpty {
                await seriesViewModel.loadSeries()
            }
        default:
            break
        }
    }

    private func runWithTimeout(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async -> Void
    ) async {
        let timeoutNanos = UInt64(max(1, seconds) * 1_000_000_000)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await operation() }
            group.addTask { try? await Task.sleep(nanoseconds: timeoutNanos) }
            _ = await group.next()
            group.cancelAll()
        }
    }

    @MainActor
    private func triggerCatalogReload() {
        Task {
            await reloadCatalogFromScratch()
        }
    }

    @MainActor
    private func reloadCatalogFromScratch() async {
        guard !isReloadingCatalog else { return }

        isReloadingCatalog = true
        catalogReloadProgress = 0.02
        catalogReloadMessage = String(localized: "catalog.reload.starting")

        await auth.reloadSession()
        if Task.isCancelled {
            finishCatalogReloadOverlay()
            return
        }

        catalogReloadProgress = 0.1
        catalogReloadMessage = String(localized: "catalog.reload.clearing")
        resetCatalogCachesForFullReload()

        catalogReloadProgress = 0.2
        catalogReloadMessage = String(localized: "catalog.reload.movies")

        // Load all three catalogs in parallel instead of sequentially.
        // This reduces total time from ~sum(movies+series+live) to ~max(movies,series,live).
        liveTVViewModel.prepareForEntry(resetSearch: true)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor [moviesViewModel] in
                await moviesViewModel.loadCategories()
            }
            group.addTask { @MainActor [seriesViewModel] in
                await seriesViewModel.loadCategories()
            }
            group.addTask { @MainActor [liveTVViewModel] in
                await liveTVViewModel.loadCategories()
            }
            // Update progress as each finishes
            var completed = 0
            for await _ in group {
                completed += 1
                let progress = 0.2 + Double(completed) / 3.0 * 0.7
                catalogReloadProgress = progress
                switch completed {
                case 1: catalogReloadMessage = String(localized: "catalog.reload.series")
                case 2: catalogReloadMessage = String(localized: "catalog.reload.live")
                default: break
                }
            }
        }

        if Task.isCancelled {
            finishCatalogReloadOverlay()
            return
        }

        catalogReloadProgress = 1
        catalogReloadMessage = String(localized: "catalog.reload.done")
        markCatalogFetched()
        try? await Task.sleep(nanoseconds: 800_000_000)
        finishCatalogReloadOverlay()
    }

    @MainActor
    private func resetCatalogCachesForFullReload() {
        invalidateCatalogTimestamp()
        AlphaXImageCacheController.clearAll()
        vodLookupCache = nil
        seriesLookupCache = nil
        didPrewarmCatalogCategories = false
        moviesViewModel.resetCatalogCache(clearPersistedCache: true)
        seriesViewModel.resetCatalogCache(clearPersistedCache: true)
        liveTVViewModel.resetCatalogCache(clearPersistedCache: true)
    }

    @MainActor
    private func finishCatalogReloadOverlay() {
        isReloadingCatalog = false
        catalogReloadProgress = 0
        catalogReloadMessage = ""
    }

    private var catalogReloadOverlay: some View {
        VStack {
            Spacer()
            VStack(spacing: AlphaXSpacing.sm) {
                Text(catalogReloadMessage)
                    .font(.alphaXBody)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                ProgressView(value: catalogReloadProgress, total: 1)
                    .tint(.white)
                    .frame(width: 280)

                Text("\(Int((catalogReloadProgress * 100).rounded()))%")
                    .font(.alphaXCaption)
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.vertical, AlphaXSpacing.md)
            .background(Color.alphaXBgMid.opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.alphaXCardBorder.opacity(0.9), lineWidth: 1)
            )
            .padding(.bottom, AlphaXSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.35).ignoresSafeArea())
        .transition(.opacity)
    }

    private var offlineBanner: some View {
        Text(String(localized: "network.offline"))
            .font(.alphaXCaption)
            .foregroundColor(.white)
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(Color.red.opacity(0.9))
            .clipShape(Capsule())
            .padding(.top, AlphaXSpacing.md)
    }

    private var onlineRestoredBanner: some View {
        Text(String(localized: "network.online_restored"))
            .font(.alphaXCaption)
            .foregroundColor(.white)
            .padding(.horizontal, AlphaXSpacing.md)
            .padding(.vertical, AlphaXSpacing.sm)
            .background(Color.green.opacity(0.88))
            .clipShape(Capsule())
    }
}

private struct PlayerPresentationRequest: Identifiable {
    let id = UUID()
    let url: URL
    let candidateURLs: [URL]
    let title: String
    let isLive: Bool
    let initialStartSeconds: Double?
    let apiDurationSeconds: Double?
    let progressContext: PlaybackProgressContext?
    let onPlaybackEnded: (() -> Void)?
}

private struct SplashView: View {
    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            let short = min(w, h)
            #if canImport(UIKit)
            let isPhone = UIDevice.current.userInterfaceIdiom == .phone
            #else
            let isPhone = false
            #endif
            // Splash logo must stay visible on small real devices (e.g. iPhone SE).
            let logoSide = isPhone
                ? min(max(170, short * 0.56), min(w * 0.66, h * 0.52))
                : min(max(220, short * 0.64), min(w * 0.56, h * 0.6))
            ZStack {
                LinearGradient(
                    colors: [
                        Color.alphaXBgDark,
                        Color.alphaXBgMid.opacity(0.96),
                        Color.alphaXSplashGradBottom
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 20) {
                    Image("launch_logo_alphax")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: logoSide, height: logoSide)
                        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 6)
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white.opacity(0.92))
                        .scaleEffect(1.2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .padding(.horizontal, 24)
            }
        }
        .preferredColorScheme(.dark)
    }
}
