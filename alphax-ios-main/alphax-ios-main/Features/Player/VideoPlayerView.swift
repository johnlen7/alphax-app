import Foundation
import SwiftUI
#if os(iOS) || os(tvOS)
import AVKit
import Combine
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif
#endif

#if os(iOS) || os(tvOS)
enum PlayerControlsMode: Equatable {
    case native
    case alphaX
}

struct VideoPlayerView: View {
    @Environment(\.layoutMetrics) private var layout

    let url: URL
    var candidateURLs: [URL] = []
    var title: String = ""
    var isFullScreen: Bool = false
    var isLive: Bool = false
    var playTrigger: UUID? = nil
    var initialStartTime: Double? = nil
    var apiDurationSeconds: Double? = nil
    var coordinator: PlaybackCoordinator? = nil
    var onDismiss: (() -> Void)?
    var onPlaybackEnded: (() -> Void)?
    var onErrorChanged: ((String?) -> Void)?
    var onProgressChanged: ((Double, Double) -> Void)? = nil

    @StateObject private var viewModel = PlayerViewModel()
    @StateObject private var networkMonitor = NetworkMonitor.shared
    @State private var showPostPlay = false
    @State private var showControls = true
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var videoGravity: AVLayerVideoGravity = .resizeAspect
    @State private var appliedInitialVideoGravity = false
    @State private var showPlayerSettings = false
    @State private var playbackRate: Float = 1.0
    @State private var holdSeekTask: Task<Void, Never>?
    @State private var holdSeekSeconds: Int = 0
    @State private var holdSeekDirection: Int = 0
    @State private var tapSeekDirection: Int = 0
    @State private var tapSeekTask: Task<Void, Never>?
    @AppStorage(AppSettingsStore.Keys.playerType) private var playerTypeRaw = PlayerTypePreference.native.rawValue
    @State private var playbackDidStart = false
    @State private var displayTitle: String? = nil
    @State private var forceAlphaXControlsForCurrentItem = false
    @State private var autoPlayCountdown: Int = 0
    @State private var showNextEpisodeBanner = false
    @State private var nextEpisodeCountdown: Int = 0
    @State private var didAutoAdvanceEpisode = false
    @State private var pendingNextAction: (() -> Void)? = nil
    private let autoPlayTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack(alignment: .center) {
            // Layer 1: Video renderer
            if viewModel.isVLCEngineActive {
                #if canImport(MobileVLCKit)
                VLCPlayerView(player: $viewModel.vlcPlayer)
                    .if(isFullScreen) { $0.ignoresSafeArea() }
                #else
                Color.black
                Text("VLC Not Installed")
                #endif
            } else if let player = viewModel.player {
                Group {
                    if controlsMode == .native {
                        AVPlayerViewControllerRepresentable(
                            player: player,
                            allowsPictureInPicturePlayback: true,
                            updatesNowPlayingInfoCenter: true,
                            showsPlaybackControls: showsNativePlaybackControls,
                            videoGravity: videoGravity,
                            onDismiss: onDismiss
                        )
                    } else {
                        AVPlayerLayerViewRepresentable(
                            player: player,
                            videoGravity: videoGravity
                        )
                    }
                }
                .if(isFullScreen) { $0.ignoresSafeArea() }
            } else {
                Color.black
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.2)
                    if let status = viewModel.bufferingStatus {
                        Text(status)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
            }

            // Layer 2: Buffering spinner (independent of controls visibility)
            if viewModel.isBuffering && viewModel.playerError == nil {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                    if let status = viewModel.bufferingStatus {
                        Text(status)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            // Layer 3: Error overlay
            if let error = viewModel.playerError {
                playerErrorView(error)
            }

            // Layer 4a: Pre-end "Next episode" banner (shows 10s before end)
            if showNextEpisodeBanner && !showPostPlay && viewModel.playerError == nil {
                nextEpisodeBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.3), value: showNextEpisodeBanner)
            }

            // Layer 4b: Post-play overlay (only for episodes without next, or manual replay)
            if showPostPlay {
                postPlayOverlay
            }

            // Layer 5: Custom playback controls overlay (hidden when native player selected)
            if !showPostPlay && viewModel.playerError == nil && controlsMode == .alphaX {
                customControlsOverlay
            }

            // Layer 6: Fallback close button (visible only during errors in fullscreen)
            if isFullScreen && !showPostPlay && viewModel.playerError != nil {
                fullScreenActionBar
            }

            if playbackDidStart, case .recovering(let attempt, let elapsed) = viewModel.recoveryState {
                recoveryOverlay(attempt: attempt, elapsed: elapsed)
            }

        }
        .background(Color.black)
        .contentShape(Rectangle())
        #if !os(tvOS)
        .if(controlsMode == .alphaX) {
            $0.onTapGesture {
                stopHoldSeek()
                withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
                scheduleHideControls()
            }
        }
        .if(controlsMode == .native) {
            $0.simultaneousGesture(
                TapGesture().onEnded {
                    stopHoldSeek()
                    withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
                    scheduleHideControls()
                }
            )
        }
        #endif
        .onAppear {
            forceAlphaXControlsForCurrentItem = false
            if !appliedInitialVideoGravity {
                videoGravity = preferredInitialVideoGravity
                appliedInitialVideoGravity = true
            }
            configureAudioSession()
            viewModel.configure(urls: playbackCandidates, isLive: isLive, startupProfile: startupProfile, apiDurationSeconds: apiDurationSeconds)
            if !isLive, let initialStartTime {
                viewModel.seek(to: initialStartTime)
            }
            playbackRate = viewModel.playbackRate
            viewModel.play()
            scheduleHideControls()
        }
        .onDisappear {
            forceAlphaXControlsForCurrentItem = false
            showPostPlay = false
            showNextEpisodeBanner = false
            didAutoAdvanceEpisode = false
            pendingNextAction = nil
            showPlayerSettings = false
            hideControlsTask?.cancel()
            hideControlsTask = nil
            tapSeekTask?.cancel()
            tapSeekTask = nil
            tapSeekDirection = 0
            stopHoldSeek()
            viewModel.teardown()
        }
        .sheet(isPresented: $showPlayerSettings) {
            PlayerSettingsSheet(viewModel: viewModel, rate: $playbackRate)
                .playerSettingsPresentation()
        }
        .onChange(of: url) { _ in
            forceAlphaXControlsForCurrentItem = false
            showPostPlay = false
            showNextEpisodeBanner = false
            nextEpisodeCountdown = 0
            didAutoAdvanceEpisode = false
            pendingNextAction = nil
            playbackDidStart = false
            stopHoldSeek()
            viewModel.configure(urls: playbackCandidates, isLive: isLive, startupProfile: startupProfile, apiDurationSeconds: apiDurationSeconds)
            if !isLive, let initialStartTime {
                viewModel.seek(to: initialStartTime)
            }
            playbackRate = viewModel.playbackRate
            viewModel.play()
            scheduleHideControls()
        }
        .onReceive(coordinatorTransitionPublisher) { _ in
            guard let coordinator else { return }
            displayTitle = coordinator.title
            forceAlphaXControlsForCurrentItem = false
            showPostPlay = false
            showNextEpisodeBanner = false
            nextEpisodeCountdown = 0
            didAutoAdvanceEpisode = false
            pendingNextAction = nil
            playbackDidStart = false
            autoPlayCountdown = 0
            stopHoldSeek()
            let candidates: [URL] = coordinator.candidateURLs.isEmpty
                ? [coordinator.url] + StreamPlayer.fallbackURLs(for: coordinator.url)
                : coordinator.candidateURLs
            let profile: PlaybackStartupProfile = coordinator.isLive ? .live : .vod
            viewModel.configure(
                urls: candidates,
                isLive: coordinator.isLive,
                startupProfile: profile,
                apiDurationSeconds: coordinator.apiDurationSeconds
            )
            if !coordinator.isLive, let start = coordinator.initialStartSeconds {
                viewModel.seek(to: start)
            }
            playbackRate = viewModel.playbackRate
            viewModel.play()
            scheduleHideControls()
        }
        .onChange(of: showControls) { visible in
            if visible {
                stopHoldSeek()
            }
        }
        .onChange(of: showPlayerSettings) { isPresented in
            if isPresented {
                hideControlsTask?.cancel()
                hideControlsTask = nil
                stopHoldSeek()
            } else if !isLive {
                scheduleHideControls()
            }
        }
        .onChange(of: isFullScreen) { _ in
            // Entering fullscreen must keep live preview playing without pause/reload.
            viewModel.play()
        }
        .onChange(of: playTrigger) { _ in
            // External playback intent (channel click / watch now) should always force play.
            viewModel.play()
        }
        .onReceive(
            viewModel.$currentTime
                .combineLatest(viewModel.$duration)
                .removeDuplicates { previous, current in
                    Int(previous.0) == Int(current.0) && Int(previous.1) == Int(current.1)
                }
        ) { currentTime, duration in
            let preference = PlayerTypePreference(rawValue: playerTypeRaw) ?? .native
            if !forceAlphaXControlsForCurrentItem,
               Self.shouldForceAlphaXControlsFallback(
                isLive: isLive,
                playerPreference: preference,
                playbackDidStart: playbackDidStart,
                currentTime: currentTime,
                duration: duration
               ) {
                forceAlphaXControlsForCurrentItem = true
            }

            guard duration.isFinite, duration > 0 else { return }
            onProgressChanged?(currentTime, duration)

            // Pre-end next-episode banner: show at 30s remaining, start 10s countdown.
            if !isLive && !didAutoAdvanceEpisode && resolvedOnPlaybackEnded != nil {
                let remaining = duration - currentTime
                if remaining <= 30 && remaining > 0 && !showNextEpisodeBanner && !showPostPlay {
                    showNextEpisodeBanner = true
                    nextEpisodeCountdown = 10
                    // Capture the callback NOW to avoid reading a stale/advanced one later.
                    pendingNextAction = resolvedOnPlaybackEnded
                }
            }
        }
        .onReceive(viewModel.$playerError.removeDuplicates()) { error in
            onErrorChanged?(error)
        }
        .onReceive(networkMonitor.$lastTransition) { transition in
            guard case .onlineRestored = transition else { return }
            viewModel.handleNetworkRestored()
        }
        .onReceive(viewModel.$isPlaying.removeDuplicates()) { playing in
            if playing {
                playbackDidStart = true
            }
            if playing && !isLive {
                // VOD only: ensure auto-hide exists when playback resumes,
                // without restarting the timer on every isPlaying oscillation.
                scheduleHideControls(forceRestart: false)
            }
            // Safety: when VOD playback stops and post-play hasn't shown yet,
            // force-show controls so the user isn't stuck on a black screen.
            if !playing && playbackDidStart && !isLive && !showPostPlay && viewModel.playerError == nil {
                hideControlsTask?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
            }
        }
        .onReceive(viewModel.$didPlayToEnd.removeDuplicates()) { ended in
            guard ended else { return }
            if viewModel.duration.isFinite, viewModel.duration > 0 {
                onProgressChanged?(viewModel.duration, viewModel.duration)
            }
            // If already auto-advanced by countdown, just show post-play or do nothing.
            if didAutoAdvanceEpisode {
                // Episode already switched — nothing to do.
                return
            }
            // Fallback: if didPlayToEnd fires before countdown finished, advance now.
            if let action = pendingNextAction ?? resolvedOnPlaybackEnded {
                didAutoAdvanceEpisode = true
                showNextEpisodeBanner = false
                nextEpisodeCountdown = 0
                pendingNextAction = nil
                action()
            } else {
                showPostPlay = true
            }
        }
        .onReceive(autoPlayTimer) { _ in
            guard showNextEpisodeBanner, nextEpisodeCountdown > 0, !didAutoAdvanceEpisode else { return }
            nextEpisodeCountdown -= 1
            if nextEpisodeCountdown == 0, let action = pendingNextAction {
                didAutoAdvanceEpisode = true
                showNextEpisodeBanner = false
                pendingNextAction = nil
                // Record current progress before switching.
                if viewModel.duration.isFinite, viewModel.duration > 0 {
                    onProgressChanged?(viewModel.currentTime, viewModel.duration)
                }
                action()
            }
        }
        .onReceive(viewModel.$playbackRate.removeDuplicates()) { newRate in
            playbackRate = newRate
        }
    }

    // MARK: - Error & Post-play overlays

    @ViewBuilder
    private func playerErrorView(_ error: String) -> some View {
        if isFullScreen {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
        } else {
            Color.black.opacity(0.72)
        }

        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundColor(.yellow)
            Text(error)
                .font(.alphaXBody)
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button(String(localized: "player.retry")) {
                showPostPlay = false
                viewModel.retry()
            }
            .font(.alphaXBodyBold)
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.alphaXAccent)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, AlphaXSpacing.lg)
    }

    // MARK: - Pre-end Next Episode Banner

    private var nextEpisodeBanner: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "player.next_episode"))
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.7))
                    if nextEpisodeCountdown > 0 {
                        Text(String(format: String(localized: "player.next_in_seconds"), nextEpisodeCountdown))
                            .font(.alphaXBodyBold)
                            .foregroundColor(.white)
                    }
                }
                Spacer()
                Button {
                    showNextEpisodeBanner = false
                    didAutoAdvanceEpisode = true
                    pendingNextAction = nil
                } label: {
                    Text(String(localized: "player.cancel_autoplay"))
                        .font(.alphaXCaption)
                        .foregroundColor(.white.opacity(0.7))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.vertical, AlphaXSpacing.md)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.0), Color.black.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .allowsHitTesting(true)
    }

    /// Combine publisher that emits when the coordinator transitions to a new episode.
    /// Uses onReceive instead of onChange because coordinator is not @ObservedObject
    /// (it's optional and owned by the parent — fullScreenCover captures the view at creation).
    private var coordinatorTransitionPublisher: AnyPublisher<UUID, Never> {
        guard let coordinator else {
            return Empty<UUID, Never>().eraseToAnyPublisher()
        }
        return coordinator.$episodeTransitionId
            .dropFirst()
            .eraseToAnyPublisher()
    }

    /// Resolved next-episode callback: coordinator takes priority over static prop.
    private var resolvedOnPlaybackEnded: (() -> Void)? {
        coordinator?.onPlaybackEnded ?? onPlaybackEnded
    }

    /// Top safe area inset for fullscreen overlays that ignore safe areas.
    private var topSafeAreaInset: CGFloat {
        #if os(iOS)
        let inset = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first?.safeAreaInsets.top ?? 0
        return max(inset, AlphaXSpacing.md)
        #else
        return AlphaXSpacing.md
        #endif
    }

    /// Resolved title: displayTitle (updated on transitions) > coordinator > static prop.
    private var resolvedTitle: String {
        if let displayTitle, !displayTitle.isEmpty { return displayTitle }
        return title
    }

    private var postPlayOverlay: some View {
        ZStack {
            if isFullScreen {
                Color.black.opacity(0.75)
                    .ignoresSafeArea()
            } else {
                Color.black.opacity(0.75)
            }

            VStack(spacing: 12) {
                Text(resolvedTitle.isEmpty ? String(localized: "detail.watch") : resolvedTitle)
                    .font(.alphaXH3)
                    .foregroundColor(.white)

                Button(String(localized: "player.replay")) {
                    showPostPlay = false
                    didAutoAdvanceEpisode = false
                    viewModel.retry()
                }
                .font(.alphaXBodyBold)
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.alphaXAccent)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if let nextAction = resolvedOnPlaybackEnded {
                    Button {
                        nextAction()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "forward.fill")
                            Text(String(localized: "player.next_episode"))
                        }
                        .font(.alphaXBodyBold)
                        .foregroundColor(.white.opacity(0.92))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.alphaXBgMid.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }

                if let onDismiss {
                    Button(String(localized: "player.back_to_catalog")) {
                        onDismiss()
                    }
                    .font(.alphaXBody)
                    .foregroundColor(.white.opacity(0.8))
                }
            }
            .padding(AlphaXSpacing.lg)
        }
    }

    private func recoveryOverlay(attempt: Int, elapsed: TimeInterval) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                ProgressView()
                    .tint(.white)
                Text(
                    String(
                        format: String(localized: "player.recovering"),
                        attempt,
                        Int(elapsed.rounded())
                    )
                )
                .font(.alphaXCaption)
                .foregroundColor(.white)
                .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.75))
            .clipShape(Capsule())
            .padding(.bottom, AlphaXSpacing.lg)
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    // MARK: - Custom Controls Overlay

    @ViewBuilder
    private var customControlsOverlay: some View {
        ZStack {
            if showControls {
                controlsChrome
                    .transition(.opacity)
            }

            if holdSeekTask != nil {
                holdSeekIndicator
            }

            if tapSeekDirection != 0 {
                tapSeekIndicator
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showControls)
    }

    private var controlsChrome: some View {
        ZStack {
            // ── Gradient scrims for readability (fullscreen only) ──
            if isFullScreen {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.black.opacity(0.75), .black.opacity(0.25), .clear],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 120)
                    Spacer()
                }
                .allowsHitTesting(false)

                if !isLive {
                    VStack(spacing: 0) {
                        Spacer()
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.25), .black.opacity(0.75)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 140)
                    }
                    .allowsHitTesting(false)
                }
            }

            // ── Interactive controls ──
            VStack(spacing: 0) {
                // ── TOP BAR (fullscreen): close, title, live badge, actions ──
                if isFullScreen {
                    HStack(spacing: AlphaXSpacing.sm) {
                        if let onDismiss {
                            Button(action: onDismiss) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Color.white.opacity(0.15))
                                    .clipShape(Circle())
                                    .shadow(color: .black.opacity(0.5), radius: 4)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(localized: "accessibility.back"))
                        }

                        if !resolvedTitle.isEmpty {
                            Text(resolvedTitle)
                                .font(.alphaXBodyBold)
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .shadow(color: .black.opacity(0.5), radius: 4)
                        }

                        if isLive {
                            Text(String(localized: "player.live_badge"))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.red)
                                .clipShape(Capsule())
                        }

                        Spacer()

                        #if os(iOS)
                        AirPlayRoutePickerView()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel(String(localized: "player.airplay.label"))
                        #endif

                        playerActionButton(systemName: "gearshape.fill") {
                            playbackRate = viewModel.playbackRate
                            showPlayerSettings = true
                        }
                        .accessibilityLabel(String(localized: "player.settings.label"))

                        playerActionButton(systemName: videoGravityIcon) {
                            cycleVideoGravity()
                        }
                        .accessibilityLabel(videoGravityLabel)

                        playerActionButton(systemName: "rotate.right") {
                            toggleLandscapeRotation()
                            scheduleHideControls()
                        }
                    }
                    .padding(.horizontal, AlphaXSpacing.lg)
                    .padding(.top, topSafeAreaInset)
                }

                Spacer()

                // ── CENTER: play/pause + skip ──
                HStack(spacing: isFullScreen ? AlphaXSpacing.xl + AlphaXSpacing.md : AlphaXSpacing.xl) {
                    // Restart episode (series fullscreen only)
                    if isFullScreen && !isLive && onPlaybackEnded != nil {
                        Button {
                            viewModel.seek(to: 0)
                            viewModel.play()
                            scheduleHideControls()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.white)
                                .shadow(color: .black.opacity(0.7), radius: 4)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "player.replay"))
                    }

                    if !isLive {
                        Button {
                            viewModel.seek(by: -10)
                            scheduleHideControls()
                        } label: {
                            Image(systemName: "gobackward.10")
                                .font(.system(size: isFullScreen ? 32 : 28, weight: .medium))
                                .foregroundColor(.white)
                                .shadow(color: .black.opacity(0.7), radius: 4)
                                .frame(width: 56, height: 56)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        if viewModel.isPlaying {
                            viewModel.pause()
                            hideControlsTask?.cancel()
                            hideControlsTask = nil
                            withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
                        } else {
                            viewModel.play()
                            if !isLive { scheduleHideControls() }
                        }
                    } label: {
                        Image(systemName: viewModel.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: isFullScreen ? 68 : (isLive ? 52 : 58), weight: .medium))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.7), radius: 6)
                    }
                    .buttonStyle(.plain)

                    if !isLive {
                        Button {
                            viewModel.seek(by: 10)
                            scheduleHideControls()
                        } label: {
                            Image(systemName: "goforward.10")
                                .font(.system(size: isFullScreen ? 32 : 28, weight: .medium))
                                .foregroundColor(.white)
                                .shadow(color: .black.opacity(0.7), radius: 4)
                                .frame(width: 56, height: 56)
                        }
                        .buttonStyle(.plain)
                    }

                    // Skip to next episode (series fullscreen only)
                    if isFullScreen && !isLive && onPlaybackEnded != nil {
                        Button {
                            onPlaybackEnded?()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.white)
                                .shadow(color: .black.opacity(0.7), radius: 4)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "player.next_episode"))
                    }
                }

                Spacer()

                // ── BOTTOM AREA ──
                #if !os(tvOS)
                if !isLive {
                    if isFullScreen {
                        // Fullscreen VOD: full-width scrubber
                        scrubberBar
                            .padding(.horizontal, AlphaXSpacing.lg)
                            .padding(.bottom, AlphaXSpacing.md)
                    } else {
                        // Inline VOD: scrubber + settings
                        LinearGradient(
                            colors: [Color.clear, Color.black.opacity(0.6)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 72)
                        .overlay(alignment: .bottom) {
                            HStack(alignment: .bottom) {
                                scrubberBar
                                    .padding(.leading, AlphaXSpacing.lg)
                                    .padding(.bottom, AlphaXSpacing.md)
                                #if os(iOS)
                                AirPlayRoutePickerView()
                                    .frame(width: 44, height: 44)
                                    .padding(.bottom, AlphaXSpacing.md)
                                #endif
                                settingsButton
                                    .padding(.bottom, AlphaXSpacing.md)
                            }
                        }
                    }
                } else if !isFullScreen {
                    // Inline live: settings button only
                    HStack {
                        Spacer()
                        #if os(iOS)
                        AirPlayRoutePickerView()
                            .frame(width: 44, height: 44)
                        #endif
                        settingsButton
                    }
                    .padding(.horizontal, AlphaXSpacing.md)
                    .padding(.bottom, AlphaXSpacing.md)
                }
                #else
                if !isFullScreen {
                    HStack {
                        Spacer()
                        settingsButton
                    }
                    .padding(.horizontal, AlphaXSpacing.md)
                    .padding(.bottom, AlphaXSpacing.md)
                }
                #endif
            }
        }
    }

    private var fullScreenActionBar: some View {
        VStack {
            HStack {
                if let onDismiss {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.5), radius: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "accessibility.back"))
                }
                Spacer()
            }
            .padding(.horizontal, AlphaXSpacing.lg)
            .padding(.top, topSafeAreaInset)
            Spacer()
        }
    }

    private var holdSeekTouchZones: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    performTapSeek(direction: -1)
                }
                .onLongPressGesture(
                    minimumDuration: 0.4,
                    pressing: { isPressing in
                        if !isPressing {
                            stopHoldSeek()
                        }
                    },
                    perform: {
                        startHoldSeek(direction: -1)
                    }
                )

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    performTapSeek(direction: 1)
                }
                .onLongPressGesture(
                    minimumDuration: 0.4,
                    pressing: { isPressing in
                        if !isPressing {
                            stopHoldSeek()
                        }
                    },
                    perform: {
                        startHoldSeek(direction: 1)
                    }
                )
        }
        .allowsHitTesting(!showControls)
    }

    private var holdSeekIndicator: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: holdSeekDirection < 0 ? "gobackward" : "goforward")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(holdSeekSeconds)s")
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.74))
            .clipShape(Capsule())
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var tapSeekTouchZones: some View {
        GeometryReader { geo in
            let centerNeutralWidth = min(max(geo.size.width * 0.28, 120), 240)

            HStack(spacing: 0) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        performTapSeek(direction: -1)
                    }

                Color.clear
                    .frame(width: centerNeutralWidth)
                    .allowsHitTesting(false)

                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        performTapSeek(direction: 1)
                    }
            }
        }
        .allowsHitTesting(true)
    }

    private var tapSeekIndicator: some View {
        VStack {
            Spacer()
            HStack {
                if tapSeekDirection < 0 {
                    seekIndicatorLabel(systemName: "gobackward.10")
                    Spacer()
                } else {
                    Spacer()
                    seekIndicatorLabel(systemName: "goforward.10")
                }
            }
            .padding(.horizontal, AlphaXSpacing.xl)
            Spacer()
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    private func seekIndicatorLabel(systemName: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
            Text("10s")
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.74))
        .clipShape(Capsule())
    }

    #if !os(tvOS)
    @ViewBuilder
    private var scrubberBar: some View {
        let duration = viewModel.duration
        let current = viewModel.currentTime
        let progress = duration > 0 ? min(max(current / duration, 0), 1) : 0

        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.3))
                        .frame(height: 3)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: geo.size.width * progress, height: 3)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .offset(x: geo.size.width * progress - 6)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = max(0, min(value.location.x / geo.size.width, 1))
                            viewModel.seek(to: fraction * duration)
                        }
                        .onEnded { _ in scheduleHideControls() }
                )
            }
            .frame(height: 12)

            HStack {
                Text(formatSeconds(current))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .monospacedDigit()
                Spacer()
                Text(duration > 0 ? formatSeconds(duration) : "--:--")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .monospacedDigit()
            }
        }
    }
    #endif

    private func scheduleHideControls(forceRestart: Bool = true) {
        if forceRestart {
            hideControlsTask?.cancel()
            hideControlsTask = nil
        } else if hideControlsTask != nil {
            return
        }
        hideControlsTask = Task {
            #if os(tvOS)
            let delay: UInt64 = 10_000_000_000
            #else
            let delay: UInt64 = 10_000_000_000
            #endif
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else {
                await MainActor.run { hideControlsTask = nil }
                return
            }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
                hideControlsTask = nil
            }
        }
    }

    private func startHoldSeek(direction: Int) {
        guard direction == -1 || direction == 1 else { return }
        guard holdSeekTask == nil || holdSeekDirection != direction else { return }
        holdSeekTask?.cancel()
        holdSeekDirection = direction
        holdSeekSeconds = 0
        holdSeekTask = Task { @MainActor in
            while !Task.isCancelled {
                viewModel.seek(by: Double(direction) * 15)
                holdSeekSeconds += 15
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }

    private func stopHoldSeek() {
        holdSeekTask?.cancel()
        holdSeekTask = nil
        holdSeekSeconds = 0
        holdSeekDirection = 0
    }

    private func performTapSeek(direction: Int) {
        guard direction == -1 || direction == 1 else { return }
        guard !isLive else { return }

        viewModel.seek(by: Double(direction) * 10)
        withAnimation(.easeInOut(duration: 0.15)) {
            tapSeekDirection = direction
            showControls = true
        }
        scheduleHideControls()

        tapSeekTask?.cancel()
        tapSeekTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                tapSeekDirection = 0
            }
            tapSeekTask = nil
        }
    }

    private func cycleVideoGravity() {
        switch videoGravity {
        case .resizeAspect:     videoGravity = .resizeAspectFill
        case .resizeAspectFill: videoGravity = .resize
        default:                videoGravity = .resizeAspect
        }
        scheduleHideControls()
    }


    private func toggleLandscapeRotation() {
        #if os(iOS)
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            let isLandscape = windowScene.interfaceOrientation.isLandscape
            let targetOrientation: UIInterfaceOrientationMask = isLandscape ? .portrait : .landscapeRight
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: targetOrientation)) { error in
                AppLogger.player.error("Error asking geometry update: \(error)")
            }
        }
        #endif
    }

    private func playerActionButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.15))
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.5), radius: 4)
        }
        .buttonStyle(.plain)
    }

    private var settingsButton: some View {
        Button {
            playbackRate = viewModel.playbackRate
            showPlayerSettings = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(Color.black.opacity(0.65))
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.5), radius: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "player.settings.label"))
    }

    private var videoGravityIcon: String {
        switch videoGravity {
        case .resizeAspect:     return "rectangle.arrowtriangle.2.inward"
        case .resizeAspectFill: return "rectangle.arrowtriangle.2.outward"
        default:                return "rectangle.fill"
        }
    }

    private var videoGravityLabel: String {
        switch videoGravity {
        case .resizeAspect:     return String(localized: "player.ratio.fit")
        case .resizeAspectFill: return String(localized: "player.ratio.fill")
        default:                return String(localized: "player.ratio.stretch")
        }
    }

    private func formatSeconds(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "--:--" }
        let total = Int(s)
        let h = total / 3600
        let m = (total % 3600) / 60
        let sec = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }

    // MARK: - Helpers

    private func configureAudioSession() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    private var playbackCandidates: [URL] {
        if !candidateURLs.isEmpty {
            return candidateURLs
        }
        return [url] + StreamPlayer.fallbackURLs(for: url)
    }

    private var controlsMode: PlayerControlsMode {
        let preference = PlayerTypePreference(rawValue: playerTypeRaw) ?? .native
        return Self.resolveControlsMode(
            isLive: isLive,
            playerPreference: preference,
            forceCustomControls: forceAlphaXControlsForCurrentItem || viewModel.prefersCustomPlayerSurface || viewModel.isVLCEngineActive,
            isFullScreen: isFullScreen
        )
    }

    static func resolveControlsMode(
        isLive: Bool,
        playerPreference: PlayerTypePreference,
        forceCustomControls: Bool = false,
        isFullScreen: Bool = false
    ) -> PlayerControlsMode {
        #if os(iOS)
        if isFullScreen || playerPreference == .alphaX || playerPreference == .vlc || forceCustomControls {
            return .alphaX
        }
        return .native
        #else
        if isLive || forceCustomControls {
            return .alphaX
        }
        switch playerPreference {
        case .native:
            return .native
        case .alphaX, .vlc:
            return .alphaX
        }
        #endif
    }

    private var startupProfile: PlaybackStartupProfile {
        isLive ? .live : .vod
    }

    static func shouldForceAlphaXControlsFallback(
        isLive: Bool,
        playerPreference: PlayerTypePreference,
        playbackDidStart: Bool,
        currentTime: Double,
        duration: Double
    ) -> Bool {
        #if os(iOS)
        guard !isLive else { return false }
        guard playerPreference == .native else { return false }
        guard playbackDidStart else { return false }
        guard currentTime >= 0.5 else { return false }
        return !duration.isFinite || duration <= 0
        #else
        return false
        #endif
    }

    private var preferredInitialVideoGravity: AVLayerVideoGravity {
        if isFullScreen && isLive {
            return .resizeAspectFill
        }
        return .resizeAspect
    }

    private var showsNativePlaybackControls: Bool {
        controlsMode == .native
    }
}

private extension View {
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }

    @ViewBuilder
    func playerSettingsPresentation() -> some View {
        #if os(iOS)
        self
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        #else
        self.frame(height: 340)
        #endif
    }
}
#else
struct VideoPlayerView: View {
    let url: URL
    var candidateURLs: [URL] = []
    var title: String = ""
    var isFullScreen: Bool = false
    var isLive: Bool = false
    var initialStartTime: Double? = nil
    var onDismiss: (() -> Void)?
    var onPlaybackEnded: (() -> Void)?
    var onErrorChanged: ((String?) -> Void)?
    var onProgressChanged: ((Double, Double) -> Void)? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Text("Video player available on iOS/tvOS")
                .foregroundColor(.white.opacity(0.85))
                .font(.body)
        }
    }
}
#endif
