import Foundation
import Combine
import AVKit
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif
import OSLog
import QuartzCore
import UniformTypeIdentifiers
import VideoToolbox

enum PlaybackStartupProfile: String {
    case live
    case vod

    var startupBudget: TimeInterval {
        switch self {
        case .live: return 40.0
        case .vod: return 60.0
        }
    }

    var candidateTimeout: TimeInterval {
        switch self {
        case .live: return 8.0
        case .vod: return 25.0
        }
    }
}

enum PlaybackFailureReason: Equatable {
    case timeout
    case startupBudgetExceeded
    case criticalNetwork(code: Int)
    case network(code: Int)
    case media(code: Int?)
    case unknown

    var errorCode: Int? {
        switch self {
        case .criticalNetwork(let code), .network(let code):
            return code
        case .media(let code):
            return code
        case .timeout, .startupBudgetExceeded, .unknown:
            return nil
        }
    }

    var metricName: String {
        switch self {
        case .timeout: return "timeout"
        case .startupBudgetExceeded: return "budget_exceeded"
        case .criticalNetwork: return "critical_network"
        case .network: return "network"
        case .media: return "media"
        case .unknown: return "unknown"
        }
    }

    var shouldFailoverImmediately: Bool {
        switch self {
        case .timeout, .criticalNetwork:
            return true
        case .startupBudgetExceeded, .network, .media, .unknown:
            return false
        }
    }
}

enum PlaybackRecoveryState: Equatable {
    case idle
    case recovering(attempt: Int, elapsed: TimeInterval)
    case failedFinal
}

enum PlaybackErrorCategory: String, Equatable {
    case timeout
    case insecureTransportBlocked
    case tlsCertificate
    case hostUnreachable
    case unsupportedFormat
    case network
    case unknown
}

struct SubtitleTrack: Identifiable, Equatable {
    let id: String
    let displayName: String
    let option: AVMediaSelectionOption

    static func == (lhs: SubtitleTrack, rhs: SubtitleTrack) -> Bool {
        lhs.id == rhs.id
    }
}

struct AudioTrack: Identifiable, Equatable {
    let id: String
    let displayName: String
    let option: AVMediaSelectionOption

    static func == (lhs: AudioTrack, rhs: AudioTrack) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    private struct VodAssetPreparation {
        let asset: AVURLAsset
        let proxyLoader: ProgressiveMediaProxyLoader?
        let incompatibilityDiagnostic: String?
        let prefersCustomPlayerSurface: Bool
    }

    nonisolated static let criticalNetworkErrorCodes: Set<Int> = [
        NSURLErrorServerCertificateUntrusted, // -1202
        NSURLErrorUserAuthenticationRequired, // -1013
        NSURLErrorCannotFindHost,             // -1003
        NSURLErrorCannotConnectToHost,        // -1004
        NSURLErrorTimedOut,                   // -1001
        NSURLErrorFileDoesNotExist            // -1100
    ]
    private static let liveFailoverDelay: TimeInterval = 0.15
    nonisolated private static let maxStartupCandidates = 8
    nonisolated private static let maxVodStartupCandidates = 4
    nonisolated private static let initialVodBufferSeconds: TimeInterval = 1.5
    nonisolated private static let stableVodBufferSeconds: TimeInterval = 8.0
    nonisolated private static let mediaHTTPUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    nonisolated static let recoveryWindowDuration: TimeInterval = 25.0
    nonisolated private static let recoveryBackoffSchedule: [TimeInterval] = [0.6, 1.2, 2.4, 4.0]
    private static let maxRecoveryAttempts = 2
    nonisolated private static let codecProbe = ProgressiveVideoCodecProbe()
    private static let stallWatchdogThreshold: TimeInterval = 8.0
    nonisolated private static let stallRecoveryWindow: TimeInterval = 60.0
    nonisolated private static let stallRecoveryLimit = 2
    nonisolated private static let runtimeVodFailoverLimit = 2
    private static let subtitleEnabledKey = "settings.subtitle_enabled"
    private static let subtitleLanguageKey = "settings.subtitle_language"
    private static var didLogRuntimeATSPolicy = false

    @Published var isPlaying: Bool = false
    @Published var showControls: Bool = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isLive: Bool = false
    @Published var playerError: String?
    @Published var isBuffering: Bool = false
    /// User-visible status text shown alongside the buffering spinner.
    @Published var bufferingStatus: String?
    @Published var didPlayToEnd: Bool = false
    @Published var recoveryState: PlaybackRecoveryState = .idle
    @Published var availableSubtitleTracks: [SubtitleTrack] = []
    @Published var selectedSubtitleTrack: SubtitleTrack?
    @Published var availableAudioTracks: [AudioTrack] = []
    @Published var selectedAudioTrack: AudioTrack?
    @Published var playbackRate: Float = 1.0
    @Published var prefersCustomPlayerSurface: Bool = false
    @Published var isVLCEngineActive: Bool = false

#if canImport(MobileVLCKit)
    @Published var vlcPlayer: VLCMediaPlayer?
#else
    @Published var vlcPlayer: Any?
#endif

    private(set) var player: AVPlayer?
    private var shouldAutoPlay: Bool = false
    private var forceVLCEngine: Bool = false

    private var currentURL: URL?
    private var startupProfile: PlaybackStartupProfile = .vod
    private var playbackCandidates: [URL] = []
    private var currentCandidateIndex: Int = 0
    private var activeSessionToken: UInt64 = 0
    private var startupStartedAt: Date?
    private var startupDeadline: Date?
    private var candidateStartedAt: Date?
    private var didReportStartupSuccess = false
    private var didObservePlaybackAdvance = false
    private var didFinalizeStartupError = false
    private var didHandleCurrentCandidateFailure = false
    private var runtimeVodFailoverAttempts = 0

    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var bufferEmptyObservation: NSKeyValueObservation?
    private var likelyToKeepUpObservation: NSKeyValueObservation?
    private var bufferFullObservation: NSKeyValueObservation?
    private var failedToPlayObserver: NSObjectProtocol?
    private var endedObserver: NSObjectProtocol?
    private var playbackStalledObserver: NSObjectProtocol?
    private var errorLogObserver: NSObjectProtocol?
    private var periodicTimeObserver: Any?
    private var visualOutputValidationTask: Task<Void, Never>?
    private var activeVideoOutput: AVPlayerItemVideoOutput?
    private var candidateTimeoutTask: Task<Void, Never>?
    private var failedToEndValidationTask: Task<Void, Never>?
    private var playbackStalledValidationTask: Task<Void, Never>?
    private var errorLogValidationTask: Task<Void, Never>?
    private var liveRecoveryTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private var vlcObserverTask: Task<Void, Never>?
    private var autoRecoveryTask: Task<Void, Never>?
    private var stallWatchdogTask: Task<Void, Never>?
    private var idleEndDetectionTask: Task<Void, Never>?
    private var pendingSeekSeconds: Double?
    private var apiDurationHint: Double?
    private var recoveryWindowStartedAt: Date?
    private var recoveryAttemptCount = 0
    private var stallRecoveryTimestamps: [Date] = []
    private var lastStablePlaybackTime: Double = 0
    private var lastPlaybackAdvanceObservedAt: Date?
    private var didObserveVideoFrame = false
    private var activeProxyLoader: ProgressiveMediaProxyLoader?
    var debugPendingSeekSeconds: Double? { pendingSeekSeconds }
    nonisolated static var debugMaxVodStartupCandidates: Int { maxVodStartupCandidates }

    func configure(url: URL, isLive: Bool) {
        configure(urls: [url], isLive: isLive, startupProfile: isLive ? .live : .vod)
    }

    func configure(urls: [URL], isLive: Bool) {
        configure(urls: urls, isLive: isLive, startupProfile: isLive ? .live : .vod)
    }

    func configure(
        urls: [URL],
        isLive: Bool,
        startupProfile: PlaybackStartupProfile,
        apiDurationSeconds: Double? = nil,
        isRecoveryRestart: Bool = false
    ) {
        self.apiDurationHint = apiDurationSeconds
        let playerPref = PlayerTypePreference(
            rawValue: UserDefaults.standard.string(forKey: AppSettingsStore.Keys.playerType) ?? ""
        ) ?? .native
        self.forceVLCEngine = playerPref == .vlc
        let normalizedCandidates: [URL] = {
            var dedup: [URL] = []
            for candidate in urls {
                if dedup.contains(where: { $0.absoluteString == candidate.absoluteString }) { continue }
                dedup.append(candidate)
                if dedup.count >= Self.maxStartupCandidates { break }
            }
            return dedup
        }()

        let sessionToken = invalidateSessionToken()
        teardownPlayerState()
        logRuntimeATSPolicyIfNeeded(sessionToken: sessionToken)

        AppLogger.player.info("configure — session=\(sessionToken) profile=\(startupProfile.rawValue, privacy: .public) isLive=\(isLive) candidates=\(normalizedCandidates.count) urls=\(normalizedCandidates.map(\.absoluteString).joined(separator: " | "), privacy: .public)")

        self.startupProfile = startupProfile
        playbackCandidates = normalizedCandidates
        currentCandidateIndex = 0
        currentURL = normalizedCandidates.first
        runtimeVodFailoverAttempts = 0
        self.isLive = isLive
        startupStartedAt = Date()
        startupDeadline = startupStartedAt?.addingTimeInterval(
            effectiveStartupBudget(for: normalizedCandidates, profile: startupProfile)
        )
        candidateStartedAt = nil
        didReportStartupSuccess = false
        didObservePlaybackAdvance = false
        didFinalizeStartupError = false
        didHandleCurrentCandidateFailure = false
        lastPlaybackAdvanceObservedAt = nil
        if !isRecoveryRestart {
            recoveryWindowStartedAt = nil
            recoveryAttemptCount = 0
            recoveryState = .idle
            stallRecoveryTimestamps = []
            lastStablePlaybackTime = 0
        }
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        idleEndDetectionTask?.cancel()
        idleEndDetectionTask = nil
        if !isRecoveryRestart {
            autoRecoveryTask?.cancel()
            autoRecoveryTask = nil
        }
        playerError = nil
        didPlayToEnd = false
        isPlaying = false
        currentTime = 0
        duration = 0
        isBuffering = true
        bufferingStatus = String(localized: "player.status.connecting")
        prefersCustomPlayerSurface = false
        clearMediaSelectionState()

        guard !normalizedCandidates.isEmpty else {
            isBuffering = false
            bufferingStatus = nil
            isPlaying = false
            playerError = String(localized: "player.error.stream")
            AppLogger.player.error("configure — session=\(sessionToken) no candidates")
            return
        }

        if let first = normalizedCandidates.first {
            AppLogger.player.info(
                "startupInitialCandidate session=\(sessionToken) profile=\(startupProfile.rawValue, privacy: .public) idx=0 url=\(first.absoluteString, privacy: .public)"
            )
        }

        loadCurrentCandidate(sessionToken: sessionToken)

        if startupProfile == .live, normalizedCandidates.count > 1 {
            let capturedCandidates = normalizedCandidates
            probeTask = Task { [weak self] in
                guard let winnerIndex = await Self.probeAndSelectCandidate(from: capturedCandidates) else { return }
                await MainActor.run {
                    guard let self, self.isSessionCurrent(sessionToken),
                          !self.didReportStartupSuccess,
                          winnerIndex != self.currentCandidateIndex else { return }
                    // Don't interrupt VLC if it's already loading — VLC handles its own
                    // buffering and jumping would restart the pipeline, causing a black frame.
                    if self.isVLCEngineActive {
                        AppLogger.player.info("probe — session=\(sessionToken) winner=\(winnerIndex) skipped (VLC active)")
                        return
                    }
                    AppLogger.player.info("probe — session=\(sessionToken) winner=\(winnerIndex) jumping from idx=\(self.currentCandidateIndex)")
                    self.currentCandidateIndex = winnerIndex
                    self.loadCurrentCandidate(sessionToken: sessionToken)
                    self.player?.play()
                    self.applyPlaybackRateIfNeeded()
                }
            }
        }
    }

    func play() {
        shouldAutoPlay = true
        if isVLCEngineActive {
            #if canImport(MobileVLCKit)
            vlcPlayer?.play()
            #endif
            isPlaying = true
            return
        }
        player?.play()
        applyPlaybackRateIfNeeded()
        if !isLive {
            scheduleStallWatchdogIfNeeded()
        }
    }

    func pause() {
        shouldAutoPlay = false
        if isVLCEngineActive {
            #if canImport(MobileVLCKit)
            vlcPlayer?.pause()
            #endif
            isPlaying = false
            return
        }
        player?.pause()
        cancelStallWatchdog()
    }

    func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(by deltaSeconds: Double) {
        guard deltaSeconds.isFinite, deltaSeconds != 0 else { return }
        let target = max(0, currentTime + deltaSeconds)
        seek(to: target)
    }

    func setRate(_ rate: Float) {
        playbackRate = max(0.5, min(rate, 2.0))
        applyPlaybackRateIfNeeded()
    }

    func retry() {
        autoRecoveryTask?.cancel()
        autoRecoveryTask = nil
        recoveryWindowStartedAt = nil
        recoveryAttemptCount = 0
        recoveryState = .idle
        let resumeSeconds = max(lastStablePlaybackTime, currentTime)
        let candidates = playbackCandidates.isEmpty
            ? (currentURL.map { [$0] } ?? [])
            : playbackCandidates
        configure(urls: candidates, isLive: isLive, startupProfile: startupProfile)
        if !isLive, resumeSeconds > 0 {
            seek(to: resumeSeconds)
        }
        play()
    }

    func handleNetworkRestored() {
        guard shouldAutoPlay else { return }
        guard !isLive else {
            if playerError != nil || !isPlaying {
                retry()
            }
            return
        }

        let shouldRecover = playerError != nil || isBuffering || !isPlaying
        guard shouldRecover else { return }
        AppLogger.player.info("networkRestored — auto-resume requested")
        retry()
    }

    func teardown() {
        probeTask?.cancel()
        probeTask = nil
        errorLogValidationTask?.cancel()
        errorLogValidationTask = nil
        autoRecoveryTask?.cancel()
        autoRecoveryTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        _ = invalidateSessionToken()
        teardownPlayerState()
        shouldAutoPlay = false
        playbackCandidates = []
        currentCandidateIndex = 0
        currentURL = nil
        prefersCustomPlayerSurface = false
        startupStartedAt = nil
        startupDeadline = nil
        candidateStartedAt = nil
        didReportStartupSuccess = false
        didObservePlaybackAdvance = false
        isPlaying = false
        isBuffering = false
        pendingSeekSeconds = nil
        recoveryState = .idle
        recoveryWindowStartedAt = nil
        recoveryAttemptCount = 0
        lastStablePlaybackTime = 0
        lastPlaybackAdvanceObservedAt = nil
        stallRecoveryTimestamps = []
        clearMediaSelectionState()
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        if isVLCEngineActive {
            #if canImport(MobileVLCKit)
            vlcPlayer?.time = VLCTime(int: Int32(seconds * 1000))
            #endif
            self.currentTime = seconds
            return
        }
        pendingSeekSeconds = seconds
        applyPendingSeekIfNeeded()
        if !isLive, shouldAutoPlay {
            scheduleStallWatchdogIfNeeded()
        }
    }

    private func loadCurrentCandidate(sessionToken: UInt64) {
        guard isSessionCurrent(sessionToken) else { return }
        guard currentCandidateIndex < playbackCandidates.count else {
            finalizeStartupFailure(reason: .unknown, error: nil, sessionToken: sessionToken)
            return
        }

        // When a player is already on screen (candidate failover), keep it visible so
        // there is no black flash between attempts. The old AVPlayer is released on the
        // main actor right after the new one is swapped in (see await MainActor.run below).
        teardownPlayerState(releasePlayer: player == nil)

        let url = playbackCandidates[currentCandidateIndex]
        let capturedIdx = currentCandidateIndex
        let capturedIsLive = isLive
        candidateStartedAt = Date()
        didHandleCurrentCandidateFailure = false
        let timeout = timeoutForCandidate(url, candidateIndex: capturedIdx)
        if hasStartupBudgetRemaining() == false {
            AppLogger.player.info("startupBudget exceeded session=\(sessionToken) elapsed=\(Self.formatSeconds(Date().timeIntervalSince(self.startupStartedAt ?? Date())), privacy: .public) continuing candidate sweep")
        }
        AppLogger.player.info("loadCandidate session=\(sessionToken) [\(self.currentCandidateIndex)/\(self.playbackCandidates.count - 1)] timeout=\(Self.formatSeconds(timeout), privacy: .public) — \(url.absoluteString, privacy: .public)")
        currentURL = url
        playerError = nil
        isBuffering = true
        bufferingStatus = currentCandidateIndex > 0
            ? String(localized: "player.status.trying_another")
            : String(localized: "player.status.connecting")
        isPlaying = false
        didPlayToEnd = false

        let ext = url.pathExtension.lowercased()
        let useVLCEngine = forceVLCEngine || (!capturedIsLive && (ext == "mkv" || ext == "avi" || ext == "wmv"))
        if useVLCEngine {
            self.isVLCEngineActive = true
            // Keep isBuffering = true until VLC actually starts playing.
            self.isBuffering = true
            #if canImport(MobileVLCKit)
            if self.vlcPlayer == nil {
                self.vlcPlayer = VLCMediaPlayer()
            }

            if forceVLCEngine {
                AppLogger.player.info("vlcForced session=\(sessionToken) idx=\(capturedIdx) url=\(url.absoluteString, privacy: .public)")
            }

            // Fix MobileVLCKit UI Crash: Delay assigning media and starting playback
            // so SwiftUI has time to mount VLCPlayerView and assign `.drawable` on the Main Thread.
            let media = VLCMedia(url: url)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard let self, !Task.isCancelled else { return }
                self.vlcPlayer?.media = media
                if self.shouldAutoPlay { self.vlcPlayer?.play() }
            }

            self.vlcObserverTask?.cancel()
            let vlcSessionToken = sessionToken
            let vlcCandidateIdx = capturedIdx
            self.vlcObserverTask = Task { @MainActor [weak self] in
                var didReportVLCSuccess = false
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard let self = self else { break }
                    guard self.isSessionCurrent(vlcSessionToken, candidateIndex: vlcCandidateIdx) else { break }
                    #if canImport(MobileVLCKit)
                    if let player = self.vlcPlayer {
                        // --- Time tracking ---
                        let cTime = Double(player.time.intValue) / 1000.0
                        if cTime > 0 { self.currentTime = cTime }

                        // --- Duration: try media.length first, then parsed media ---
                        let mediaLen = Double(player.media?.length.intValue ?? 0) / 1000.0
                        if mediaLen > 0 {
                            self.duration = mediaLen
                        }

                        // --- Playback & buffering state ---
                        // Use isPlaying as primary signal — VLC's .state oscillates
                        // to .buffering during network streams even while rendering.
                        let playing = player.isPlaying
                        self.isPlaying = playing
                        if playing || cTime > 0 {
                            self.isBuffering = false
                            self.bufferingStatus = nil
                            if !didReportVLCSuccess {
                                didReportVLCSuccess = true
                                self.markStartupSuccess(event: "vlc_playing", sessionToken: vlcSessionToken, candidateIndex: vlcCandidateIdx)
                            }
                        }
                        let vlcState = player.state
                        if vlcState == .ended {
                            self.isBuffering = false
                            self.bufferingStatus = nil
                            self.didPlayToEnd = true
                        } else if vlcState == .error || vlcState == .stopped {
                            self.isBuffering = false
                            self.bufferingStatus = nil
                            // Advance to next candidate on VLC error
                            if vlcState == .error, !didReportVLCSuccess {
                                self.handleCandidateFailure(
                                    reason: .media(code: nil),
                                    error: nil,
                                    sessionToken: vlcSessionToken,
                                    candidateIndex: vlcCandidateIdx,
                                    source: "vlc_error"
                                )
                                break
                            }
                        }
                    }
                    #endif
                }
            }
            #endif
            self.isPlaying = self.shouldAutoPlay
            return
        }
        self.isVLCEngineActive = false

        if capturedIsLive {
            // Live channels: create AVPlayer off-main for non-blocking channel switching.
            Task.detached(priority: .userInitiated) { [weak self] in
                let assetOptions = Self.mediaAssetOptions()
                let asset = AVURLAsset(url: url, options: assetOptions)
                let item = AVPlayerItem(asset: asset)
                item.preferredForwardBufferDuration = 3.0
                item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
                let avPlayer = AVPlayer(playerItem: item)
                avPlayer.automaticallyWaitsToMinimizeStalling = false
#if targetEnvironment(simulator)
                avPlayer.isMuted = true
#endif

                await MainActor.run { [weak self] in
                    guard let self else {
                        avPlayer.pause()
                        return
                    }
                    guard self.isSessionCurrent(sessionToken, candidateIndex: capturedIdx) else {
                        avPlayer.pause()
                        avPlayer.replaceCurrentItem(with: nil)
                        return
                    }
                    let oldPlayer = self.player
                    let oldProxyLoader = self.activeProxyLoader
                    self.player = avPlayer
                    self.activeProxyLoader = nil
                    oldPlayer?.pause()
                    oldPlayer?.replaceCurrentItem(with: nil)
                    oldProxyLoader?.invalidate()
                    if self.shouldAutoPlay {
                        avPlayer.play()
                        self.applyPlaybackRateIfNeeded()
                    }
                    self.observe(item: item, player: avPlayer, sessionToken: sessionToken, candidateIndex: capturedIdx)
                    self.scheduleCandidateTimeout(sessionToken: sessionToken, candidateIndex: capturedIdx, timeout: timeout)
                }
            }
        } else {
            // VOD/series: proxy progressive candidates through URLSession so AVPlayer
            // does not have to consume malformed range semantics from some providers.
            Task.detached(priority: .userInitiated) { [weak self] in
                let isExpensiveNetwork = await MainActor.run { NetworkMonitor.shared.isExpensive }
                let assetPreparation = await Self.prepareVodAsset(for: url)
                if let incompatibilityDiagnostic = assetPreparation.incompatibilityDiagnostic {
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        guard self.isSessionCurrent(sessionToken, candidateIndex: capturedIdx) else { return }
                        self.handleCandidateFailure(
                            reason: .media(code: nil),
                            error: nil,
                            sessionToken: sessionToken,
                            candidateIndex: capturedIdx,
                            source: "codec_probe",
                            diagnostic: incompatibilityDiagnostic
                        )
                    }
                    return
                }

                let asset = assetPreparation.asset
                let proxyLoader = assetPreparation.proxyLoader
                let item = AVPlayerItem(asset: asset)
                let videoOutput = Self.makeVideoOutput()
                item.add(videoOutput)
                item.preferredForwardBufferDuration = Self.initialVodBufferSeconds
                item.preferredPeakBitRate = isExpensiveNetwork ? 2_500_000 : 0
                let avPlayer = AVPlayer(playerItem: item)
                avPlayer.automaticallyWaitsToMinimizeStalling = true

                await MainActor.run { [weak self] in
                    guard let self else {
                        avPlayer.pause()
                        proxyLoader?.invalidate()
                        return
                    }
                    guard self.isSessionCurrent(sessionToken, candidateIndex: capturedIdx) else {
                        avPlayer.pause()
                        avPlayer.replaceCurrentItem(with: nil)
                        proxyLoader?.invalidate()
                        return
                    }

                    self.currentURL = url
                    let oldPlayer = self.player
                    let oldProxyLoader = self.activeProxyLoader
                    self.prefersCustomPlayerSurface = assetPreparation.prefersCustomPlayerSurface
                    self.activeVideoOutput = videoOutput
                    self.didObserveVideoFrame = false
                    if assetPreparation.prefersCustomPlayerSurface {
                        AppLogger.player.info(
                            "vodRenderSurface session=\(sessionToken) idx=\(capturedIdx) action=alphax_layer url=\(url.absoluteString, privacy: .public)"
                        )
                    }
                    self.player = avPlayer
                    self.activeProxyLoader = proxyLoader
                    oldPlayer?.pause()
                    oldPlayer?.replaceCurrentItem(with: nil)
                    oldProxyLoader?.invalidate()
                    if self.shouldAutoPlay {
                        avPlayer.play()
                        self.applyPlaybackRateIfNeeded()
                    }
                    self.observe(item: item, player: avPlayer, sessionToken: sessionToken, candidateIndex: capturedIdx)
                    self.scheduleCandidateTimeout(sessionToken: sessionToken, candidateIndex: capturedIdx, timeout: timeout)
                }
            }
        }
    }

    private func advanceToNextCandidate() -> Bool {
        let next = currentCandidateIndex + 1
        let maxCandidateIndex: Int
        if isLive {
            maxCandidateIndex = playbackCandidates.count - 1
        } else {
            maxCandidateIndex = min(playbackCandidates.count, Self.maxVodStartupCandidates) - 1
        }
        guard maxCandidateIndex >= 0 else { return false }
        guard next <= maxCandidateIndex else { return false }
        currentCandidateIndex = next
        return true
    }

    private func observe(item: AVPlayerItem, player: AVPlayer, sessionToken: UInt64, candidateIndex: Int) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                switch item.status {
                case .readyToPlay:
                    let itemURL = (item.asset as? AVURLAsset)?.url.absoluteString ?? "unknown"
                    AppLogger.player.info("AVPlayerItem readyToPlay session=\(sessionToken) idx=\(candidateIndex) url=\(itemURL, privacy: .public)")
                    self.playerError = nil
                    self.isBuffering = false
                    self.bufferingStatus = String(localized: "player.status.buffering")
                    // Stream loaded successfully — cancel candidate timeout.
                    // Buffer fill time varies with file size/network; the timeout
                    // should only guard against streams that never load at all.
                    self.candidateTimeoutTask?.cancel()
                    self.candidateTimeoutTask = nil
                    self.cancelLiveRecoveryTask()
                    self.cancelAutoRecovery()
#if targetEnvironment(simulator)
                    self.applySimulatorLiveAudioFallbackIfNeeded(item: item, sessionToken: sessionToken, candidateIndex: candidateIndex)
#endif
                    self.loadDurationAsync(for: item, sessionToken: sessionToken, candidateIndex: candidateIndex)
                    self.scheduleVisualOutputValidationIfNeeded(item: item, sessionToken: sessionToken, candidateIndex: candidateIndex)
                    self.applyPendingSeekIfNeeded()
                    self.enumerateSubtitleTracks()
                    self.enumerateAudioTracks()
                    if self.shouldAutoPlay {
                        player.play()
                        self.applyPlaybackRateIfNeeded()
                    }
                case .failed:
                    self.handleCandidateFailure(
                        reason: Self.classifyPlaybackFailure(item.error),
                        error: item.error,
                        sessionToken: sessionToken,
                        candidateIndex: candidateIndex,
                        source: "item_failed",
                        diagnostic: self.errorLogSummary(for: item)
                    )
                case .unknown:
                    self.isBuffering = true
                @unknown default:
                    self.isBuffering = false
                }
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player === player else { return }
                switch player.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                    self.bufferingStatus = nil
                    self.cancelLiveRecoveryTask()
                    self.cancelStallWatchdog()
                    self.cancelAutoRecovery()
                    self.idleEndDetectionTask?.cancel()
                    self.recoveryState = .idle
                    self.applyPlaybackRateIfNeeded()
                    self.markStartupSuccess(event: "playing", sessionToken: sessionToken, candidateIndex: candidateIndex)
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                    self.bufferingStatus = nil
                    self.cancelLiveRecoveryTask()
                    self.cancelStallWatchdog()
                    // VOD: detect natural end-of-playback when AVPlayerItemDidPlayToEndTime
                    // does not fire (common with proxied streams).
                    if !self.isLive, !self.didPlayToEnd, self.didReportStartupSuccess {
                        self.scheduleIdleEndDetection(sessionToken: sessionToken, candidateIndex: candidateIndex)
                    }
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                    // Show "Buffering..." if stream already loaded, otherwise
                    // keep current status ("Connecting..." / "Trying another...").
                    if self.bufferingStatus == nil || item.status == .readyToPlay {
                        self.bufferingStatus = String(localized: "player.status.buffering")
                    }
                    if !self.isLive, self.shouldAutoPlay {
                        self.scheduleStallWatchdogIfNeeded()
                    }
                @unknown default:
                    self.isBuffering = false
                    self.bufferingStatus = nil
                    self.cancelLiveRecoveryTask()
                    self.cancelStallWatchdog()
                }
            }
        }

        bufferEmptyObservation = item.observe(\.isPlaybackBufferEmpty, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                if item.isPlaybackBufferEmpty {
                    AppLogger.player.info("bufferEmpty session=\(sessionToken) idx=\(candidateIndex)")
                    // Only show buffering spinner if the player is not actively
                    // playing. When .playing, AVPlayer still has decoded frames
                    // in its pipeline and will transition to
                    // .waitingToPlayAtSpecifiedRate if it truly stalls.
                    if self.shouldAutoPlay, self.player?.timeControlStatus != .playing {
                        self.isBuffering = true
                    }
                }
            }
        }

        likelyToKeepUpObservation = item.observe(\.isPlaybackLikelyToKeepUp, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                AppLogger.player.info(
                    "bufferLikelyToKeepUp session=\(sessionToken) idx=\(candidateIndex) value=\(item.isPlaybackLikelyToKeepUp)"
                )
                // Clear spinner as soon as AVPlayer predicts the buffer can
                // sustain playback — don't wait for timeControlStatus to
                // transition to .playing (which may lag by ~0.5-1s).
                if item.isPlaybackLikelyToKeepUp {
                    self.isBuffering = false
                    self.bufferingStatus = nil
                }
            }
        }

        bufferFullObservation = item.observe(\.isPlaybackBufferFull, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                if item.isPlaybackBufferFull {
                    AppLogger.player.info("bufferFull session=\(sessionToken) idx=\(candidateIndex)")
                }
            }
        }

        periodicTimeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                self.currentTime = time.seconds.isFinite ? time.seconds : 0
                // If AVPlayer hasn't determined duration (HLS pseudo-live VOD), use API hint.
                if (!self.duration.isFinite || self.duration <= 0),
                   let hint = self.apiDurationHint, hint > 0 {
                    self.duration = hint
                }
                self.observeVideoFrameIfAvailable(for: item, at: time, sessionToken: sessionToken, candidateIndex: candidateIndex)
                if self.currentTime.isFinite, self.currentTime > 0 {
                    if !self.didObservePlaybackAdvance {
                        self.didObservePlaybackAdvance = true
                        AppLogger.player.info(
                            "playbackAdvanced session=\(sessionToken) idx=\(candidateIndex) seconds=\(Self.formatSeconds(self.currentTime), privacy: .public)"
                        )
                    }
                    self.lastPlaybackAdvanceObservedAt = Date()
                    self.markStartupSuccess(event: "time_advanced", sessionToken: sessionToken, candidateIndex: candidateIndex)
                    self.lastStablePlaybackTime = max(self.lastStablePlaybackTime, self.currentTime)
                }

                // Near-end fallback: some streams don't fire AVPlayerItemDidPlayToEndTime.
                // Detect when playback stopped very close to the end and treat as finished.
                // Also try reading duration from AVPlayerItem directly as extra fallback.
                let effectiveDuration: Double = {
                    if self.duration.isFinite, self.duration > 10 { return self.duration }
                    let itemDur = item.duration.seconds
                    if itemDur.isFinite, itemDur > 10 { return itemDur }
                    if let hint = self.apiDurationHint, hint > 10 { return hint }
                    return self.duration
                }()
                if !self.didPlayToEnd,
                   effectiveDuration.isFinite, effectiveDuration > 10,
                   self.currentTime.isFinite, self.currentTime > 0,
                   self.currentTime >= effectiveDuration - 5,
                   player.rate == 0 {
                    AppLogger.player.info("nearEndFallback session=\(sessionToken) idx=\(candidateIndex) time=\(Self.formatSeconds(self.currentTime), privacy: .public) dur=\(Self.formatSeconds(effectiveDuration), privacy: .public)")
                    self.idleEndDetectionTask?.cancel()
                    self.didPlayToEnd = true
                    self.isPlaying = false
                }
            }
        }

        failedToPlayObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                let playbackCheckpoint = max(self.lastStablePlaybackTime, self.currentTime)
                let diagnostic = self.errorLogSummary(for: item)
                let reason = Self.classifyPlaybackFailure(error)
                self.failedToEndValidationTask?.cancel()
                self.failedToEndValidationTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if Task.isCancelled { return }
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                        guard self.player?.currentItem === item else { return }

                        let currentPosition = max(self.lastStablePlaybackTime, self.currentTime)
                        if Self.shouldIgnoreTransientFailedToEndFailure(
                            didReportStartupSuccess: self.didReportStartupSuccess,
                            isLive: self.isLive,
                            lastPlaybackAdvanceAt: self.lastPlaybackAdvanceObservedAt,
                            now: Date(),
                            checkpointPosition: playbackCheckpoint,
                            currentPosition: currentPosition,
                            timeControlStatus: self.player?.timeControlStatus,
                            likelyToKeepUp: item.isPlaybackLikelyToKeepUp
                        ) {
                            AppLogger.player.info(
                                "failedToEndIgnored session=\(sessionToken) idx=\(candidateIndex) checkpoint=\(Self.formatSeconds(playbackCheckpoint), privacy: .public) current=\(Self.formatSeconds(currentPosition), privacy: .public) diagnostic=\(diagnostic ?? "none", privacy: .public)"
                            )
                            return
                        }

                        self.handleCandidateFailure(
                            reason: reason,
                            error: error,
                            sessionToken: sessionToken,
                            candidateIndex: candidateIndex,
                            source: "failed_to_end",
                            diagnostic: diagnostic
                        )
                    }
                }
            }
        }

        endedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                AppLogger.player.info("AVPlayerItemDidPlayToEndTime session=\(sessionToken) idx=\(candidateIndex)")
                self.idleEndDetectionTask?.cancel()
                self.didPlayToEnd = true
                self.isPlaying = false
            }
        }

        playbackStalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                let playbackCheckpoint = max(self.lastStablePlaybackTime, self.currentTime)
                let diagnostic = self.errorLogSummary(for: item)
                self.playbackStalledValidationTask?.cancel()
                self.playbackStalledValidationTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if Task.isCancelled { return }
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                        guard self.player?.currentItem === item else { return }

                        let currentPosition = max(self.lastStablePlaybackTime, self.currentTime)
                        if Self.shouldIgnoreTransientPlaybackStallFailure(
                            didReportStartupSuccess: self.didReportStartupSuccess,
                            isLive: self.isLive,
                            lastPlaybackAdvanceAt: self.lastPlaybackAdvanceObservedAt,
                            now: Date(),
                            checkpointPosition: playbackCheckpoint,
                            currentPosition: currentPosition,
                            timeControlStatus: self.player?.timeControlStatus,
                            likelyToKeepUp: item.isPlaybackLikelyToKeepUp
                        ) {
                            AppLogger.player.info(
                                "playbackStallIgnored session=\(sessionToken) idx=\(candidateIndex) checkpoint=\(Self.formatSeconds(playbackCheckpoint), privacy: .public) current=\(Self.formatSeconds(currentPosition), privacy: .public) diagnostic=\(diagnostic ?? "none", privacy: .public)"
                            )
                            return
                        }

                        self.handleCandidateFailure(
                            reason: .timeout,
                            error: URLError(.timedOut),
                            sessionToken: sessionToken,
                            candidateIndex: candidateIndex,
                            source: "playback_stalled",
                            diagnostic: diagnostic
                        )
                    }
                }
            }
        }

        errorLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewErrorLogEntry,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                let diagnostic = self.errorLogSummary(for: item)
                guard self.shouldTreatErrorLogAsFailure(diagnostic: diagnostic) else { return }
                let playbackCheckpoint = max(self.lastStablePlaybackTime, self.currentTime)
                let failureReason = self.failureReasonForErrorLogDiagnostic(diagnostic)
                self.errorLogValidationTask?.cancel()
                self.errorLogValidationTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if Task.isCancelled { return }
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                        guard self.player?.currentItem === item else { return }

                        let currentPosition = max(self.lastStablePlaybackTime, self.currentTime)
                        if Self.shouldIgnoreTransientErrorLogFailure(
                            didReportStartupSuccess: self.didReportStartupSuccess,
                            isLive: self.isLive,
                            lastPlaybackAdvanceAt: self.lastPlaybackAdvanceObservedAt,
                            now: Date(),
                            checkpointPosition: playbackCheckpoint,
                            currentPosition: currentPosition,
                            timeControlStatus: self.player?.timeControlStatus,
                            likelyToKeepUp: item.isPlaybackLikelyToKeepUp
                        ) {
                            AppLogger.player.info(
                                "errorLogIgnored session=\(sessionToken) idx=\(candidateIndex) checkpoint=\(Self.formatSeconds(playbackCheckpoint), privacy: .public) current=\(Self.formatSeconds(currentPosition), privacy: .public) diagnostic=\(diagnostic ?? "none", privacy: .public)"
                            )
                            return
                        }

                        self.handleCandidateFailure(
                            reason: failureReason,
                            error: nil,
                            sessionToken: sessionToken,
                            candidateIndex: candidateIndex,
                            source: "error_log",
                            diagnostic: diagnostic
                        )
                    }
                }
            }
        }
    }

    private func enumerateSubtitleTracks() {
        guard let item = player?.currentItem else {
            clearMediaSelectionState()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let asset = item.asset
            _ = try? await asset.load(.availableMediaCharacteristicsWithMediaSelectionOptions)

            guard self.player?.currentItem === item else { return }
            guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else {
                self.availableSubtitleTracks = []
                self.selectedSubtitleTrack = nil
                return
            }

            let tracks = group.options.enumerated().map { index, option in
                let localeIdentifier = option.locale?.identifier.lowercased()
                let extendedLanguageTag = option.extendedLanguageTag?.lowercased()
                let trackID: String
                if let localeIdentifier, !localeIdentifier.isEmpty {
                    trackID = localeIdentifier
                } else if let extendedLanguageTag, !extendedLanguageTag.isEmpty {
                    trackID = extendedLanguageTag
                } else {
                    trackID = "subtitle_\(index)"
                }
                return SubtitleTrack(
                    id: trackID,
                    displayName: option.displayName,
                    option: option
                )
            }

            self.availableSubtitleTracks = tracks
            self.autoSelectPreferredSubtitle(from: tracks, in: group, item: item)
            self.syncSelectedSubtitleTrack(from: tracks, in: group, item: item)
        }
    }

    private func enumerateAudioTracks() {
        guard let item = player?.currentItem else {
            availableAudioTracks = []
            selectedAudioTrack = nil
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let asset = item.asset
            _ = try? await asset.load(.availableMediaCharacteristicsWithMediaSelectionOptions)

            guard self.player?.currentItem === item else { return }
            guard let group = try? await asset.loadMediaSelectionGroup(for: .audible) else {
                self.availableAudioTracks = []
                self.selectedAudioTrack = nil
                return
            }

            let tracks = group.options.enumerated().map { index, option in
                let localeIdentifier = option.locale?.identifier.lowercased()
                let extendedLanguageTag = option.extendedLanguageTag?.lowercased()
                let trackID: String
                if let localeIdentifier, !localeIdentifier.isEmpty {
                    trackID = localeIdentifier
                } else if let extendedLanguageTag, !extendedLanguageTag.isEmpty {
                    trackID = extendedLanguageTag
                } else {
                    trackID = "audio_\(index)"
                }

                return AudioTrack(
                    id: trackID,
                    displayName: option.displayName,
                    option: option
                )
            }

            self.availableAudioTracks = tracks
            self.syncSelectedAudioTrack(from: tracks, in: group, item: item)
        }
    }

    private func observeVideoFrameIfAvailable(
        for item: AVPlayerItem,
        at time: CMTime,
        sessionToken: UInt64,
        candidateIndex: Int
    ) {
        guard !didObserveVideoFrame else { return }
        guard isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
        guard player?.currentItem === item else { return }
        guard let videoOutput = activeVideoOutput else { return }

        let fallbackTime = CMTime(seconds: max(time.seconds, 0), preferredTimescale: 600)
        var displayTime = CMTime.invalid
        let hostMappedTime = videoOutput.itemTime(forHostTime: CACurrentMediaTime())
        let candidateTimes = [hostMappedTime, fallbackTime]

        for candidateTime in candidateTimes where candidateTime.isNumeric && candidateTime.seconds >= 0 {
            if videoOutput.copyPixelBuffer(forItemTime: candidateTime, itemTimeForDisplay: &displayTime) != nil {
                didObserveVideoFrame = true
                AppLogger.player.info(
                    "videoFrameObserved session=\(sessionToken) idx=\(candidateIndex) seconds=\(Self.formatSeconds(max(time.seconds, 0)), privacy: .public)"
                )
                visualOutputValidationTask?.cancel()
                visualOutputValidationTask = nil
                return
            }
        }
    }

    private func scheduleVisualOutputValidationIfNeeded(
        item: AVPlayerItem,
        sessionToken: UInt64,
        candidateIndex: Int
    ) {
        guard !isLive else { return }
        visualOutputValidationTask?.cancel()
        visualOutputValidationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }

            let hasVideoTracks = await Self.assetHasVideoTracks(item.asset)
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                guard Self.shouldTreatMissingVideoFramesAsFailure(
                    isLive: self.isLive,
                    didReportStartupSuccess: self.didReportStartupSuccess,
                    currentTime: self.currentTime,
                    hasVideoTracks: hasVideoTracks,
                    didObserveVideoFrame: self.didObserveVideoFrame
                ) else { return }

                self.handleCandidateFailure(
                    reason: .media(code: nil),
                    error: nil,
                    sessionToken: sessionToken,
                    candidateIndex: candidateIndex,
                    source: "no_video_frames",
                    diagnostic: "playback advanced without any video frame output"
                )
            }
        }
    }

    private func autoSelectPreferredSubtitle(
        from tracks: [SubtitleTrack],
        in group: AVMediaSelectionGroup,
        item: AVPlayerItem
    ) {
        let defaults = UserDefaults.standard
        let subtitlesEnabled = defaults.object(forKey: Self.subtitleEnabledKey) == nil
            ? true
            : defaults.bool(forKey: Self.subtitleEnabledKey)

        guard subtitlesEnabled else {
            item.select(nil, in: group)
            selectedSubtitleTrack = nil
            return
        }

        let preferredLanguage = defaults.string(forKey: Self.subtitleLanguageKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        guard !preferredLanguage.isEmpty else { return }

        let preferredPrefix = String(preferredLanguage.prefix(2))
        if let match = tracks.first(where: { $0.id == preferredLanguage })
            ?? tracks.first(where: { !preferredPrefix.isEmpty && $0.id.hasPrefix(preferredPrefix) }) {
            selectSubtitle(match)
        }
    }

    func selectSubtitle(_ track: SubtitleTrack?) {
        if let track {
            selectedSubtitleTrack = track
            UserDefaults.standard.set(track.id, forKey: Self.subtitleLanguageKey)
            UserDefaults.standard.set(true, forKey: Self.subtitleEnabledKey)
        } else {
            selectedSubtitleTrack = nil
            UserDefaults.standard.set(false, forKey: Self.subtitleEnabledKey)
        }

        guard let item = player?.currentItem else { return }
        let selectedTrack = track
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard self.player?.currentItem === item else { return }
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            item.select(selectedTrack?.option, in: group)
        }
    }

    func selectAudioTrack(_ track: AudioTrack) {
        selectedAudioTrack = track
        guard let item = player?.currentItem else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard self.player?.currentItem === item else { return }
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
            item.select(track.option, in: group)
        }
    }

    private func syncSelectedSubtitleTrack(
        from tracks: [SubtitleTrack],
        in group: AVMediaSelectionGroup,
        item: AVPlayerItem
    ) {
        guard let selectedOption = item.currentMediaSelection.selectedMediaOption(in: group) else {
            selectedSubtitleTrack = nil
            return
        }

        selectedSubtitleTrack = tracks.first(where: {
            $0.option === selectedOption || $0.option.isEqual(selectedOption)
        })
    }

    private func syncSelectedAudioTrack(
        from tracks: [AudioTrack],
        in group: AVMediaSelectionGroup,
        item: AVPlayerItem
    ) {
        guard let selectedOption = item.currentMediaSelection.selectedMediaOption(in: group) else {
            selectedAudioTrack = nil
            return
        }

        selectedAudioTrack = tracks.first(where: {
            $0.option === selectedOption || $0.option.isEqual(selectedOption)
        })
    }

    nonisolated static func classifyPlaybackFailure(_ error: Error?) -> PlaybackFailureReason {
        if let code = networkErrorCode(from: error) {
            if criticalNetworkErrorCodes.contains(code) {
                return .criticalNetwork(code: code)
            }
            return .network(code: code)
        }
        if let code = (error as NSError?)?.code {
            return .media(code: code)
        }
        return .unknown
    }

    nonisolated private static func networkErrorCode(from error: Error?) -> Int? {
        guard let error else { return nil }
        var currentError: NSError? = error as NSError
        while let nsError = currentError {
            if nsError.domain == NSURLErrorDomain {
                return nsError.code
            }
            if let next = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
                if next.domain == NSURLErrorDomain {
                    return next.code
                }
                currentError = next
                continue
            }
            break
        }
        return nil
    }

    nonisolated private static func isTLSCertificateCode(_ code: Int) -> Bool {
        [
            NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateUntrusted,
            NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorServerCertificateNotYetValid,
            NSURLErrorClientCertificateRejected,
            NSURLErrorClientCertificateRequired,
            NSURLErrorSecureConnectionFailed
        ].contains(code)
    }

    nonisolated private static func isATSBlockedHTTPCode(_ code: Int) -> Bool {
        code == NSURLErrorAppTransportSecurityRequiresSecureConnection
    }

    nonisolated private static func isHostUnreachableCode(_ code: Int) -> Bool {
        [
            NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost,
            NSURLErrorNotConnectedToInternet,
            NSURLErrorDNSLookupFailed
        ].contains(code)
    }

    nonisolated private static func isLikelyUnsupportedMediaError(_ error: Error?) -> Bool {
        let mediaCodes: Set<Int> = [
            -11828, // AVError.fileFormatNotRecognized
            -11821, // AVError.decodeFailed
            -11829, // AVError.contentIsUnavailable
            -11847  // AVError.noCompatibleAlternatesForExternalDisplay
        ]
        var currentError: NSError? = error as NSError?
        var depth = 0
        while let nsError = currentError, depth < 6 {
            if (nsError.domain == AVFoundationErrorDomain || nsError.domain == NSOSStatusErrorDomain),
               mediaCodes.contains(nsError.code) {
                return true
            }
            currentError = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    nonisolated private static func isLikelyMediaOpenFailure(_ error: Error?) -> Bool {
        let avDomains: Set<String> = [AVFoundationErrorDomain]
        let osDomains: Set<String> = [NSOSStatusErrorDomain]
        // -11850 wraps startup/open interruption and often carries -12939 in underlying error.
        let hasInterrupted = containsErrorCode(-11850, in: error, domains: avDomains)
        let hasMediaServerDied = containsErrorCode(-12939, in: error, domains: osDomains)
        return hasInterrupted || hasMediaServerDied
    }

    nonisolated private static func containsErrorCode(
        _ code: Int,
        in error: Error?,
        domains: Set<String>? = nil
    ) -> Bool {
        guard let error else { return false }
        var currentError: NSError? = error as NSError
        var depth = 0
        while let nsError = currentError, depth < 8 {
            let domainMatches = domains.map { $0.contains(nsError.domain) } ?? true
            if domainMatches, nsError.code == code {
                return true
            }
            currentError = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    nonisolated private static func isLikelyATSBlockedTransport(
        error: Error?,
        diagnostic: String?
    ) -> Bool {
        if let code = networkErrorCode(from: error), isATSBlockedHTTPCode(code) {
            return true
        }
        let atsRelatedDomains: Set<String> = [
            NSURLErrorDomain,
            NSOSStatusErrorDomain,
            "CoreMediaErrorDomain",
            "kCFErrorDomainCFNetwork"
        ]
        if containsErrorCode(
            NSURLErrorAppTransportSecurityRequiresSecureConnection,
            in: error,
            domains: atsRelatedDomains
        ) {
            return true
        }
        if let diagnostic {
            let lower = diagnostic.lowercased()
            if lower.contains("app transport security policy requires the use of a secure connection") {
                return true
            }
        }
        return false
    }

    nonisolated private static func failureCategory(
        reason: PlaybackFailureReason,
        error: Error?,
        diagnostic: String?
    ) -> PlaybackErrorCategory {
        if reason == .timeout || reason == .startupBudgetExceeded {
            return .timeout
        }

        if isLikelyATSBlockedTransport(error: error, diagnostic: diagnostic) {
            return .insecureTransportBlocked
        }

        if let code = networkErrorCode(from: error) {
            if code == NSURLErrorTimedOut {
                return .timeout
            }
            if isTLSCertificateCode(code) {
                return .tlsCertificate
            }
            if isHostUnreachableCode(code) {
                return .hostUnreachable
            }
            return .network
        }

        if isLikelyUnsupportedMediaError(error) {
            return .unsupportedFormat
        }
        if isLikelyMediaOpenFailure(error) {
            return .unsupportedFormat
        }
        if let diagnostic {
            let lower = diagnostic.lowercased()
            if lower.contains("unsupported") || lower.contains("codec") || lower.contains("format") {
                return .unsupportedFormat
            }
        }
        return .unknown
    }

    nonisolated static func debugFailureCategory(
        reason: PlaybackFailureReason,
        error: Error?,
        diagnostic: String? = nil
    ) -> PlaybackErrorCategory {
        failureCategory(reason: reason, error: error, diagnostic: diagnostic)
    }

    private func categoryForFailure(
        reason: PlaybackFailureReason,
        error: Error?,
        diagnostic: String?
    ) -> PlaybackErrorCategory {
        Self.failureCategory(reason: reason, error: error, diagnostic: diagnostic)
    }

    private func friendlyErrorMessage(
        category: PlaybackErrorCategory,
        underlying error: Error?
    ) -> String {
        switch category {
        case .timeout, .network, .hostUnreachable:
            return String(localized: "player.error.network")
        case .insecureTransportBlocked:
            return "HTTP media blocked by iOS security policy (ATS)."
        case .tlsCertificate:
            return "Secure connection failed: invalid or untrusted certificate."
        case .unsupportedFormat:
            return "Media was reachable but appears unsupported by AVPlayer (container/codec mismatch)."
        case .unknown:
            return error?.localizedDescription ?? String(localized: "player.error.stream")
        }
    }

    private func maybeInsertInsecureFallbackCandidate(
        for failedURL: URL?,
        category: PlaybackErrorCategory
    ) -> Bool {
        guard !isLive, category == .tlsCertificate else { return false }
        guard AppSettingsStore.allowInsecureMediaFallback else {
            AppLogger.player.error(
                "tlsCertificateFailure session=\(self.activeSessionToken) insecureFallbackPolicy=disabled"
            )
            return false
        }
        guard let failedURL,
              failedURL.scheme?.lowercased() == "https",
              var insecure = URLComponents(url: failedURL, resolvingAgainstBaseURL: false) else { return false }
        insecure.scheme = "http"
        if insecure.port == 443 {
            insecure.port = nil
        }
        guard let insecureURL = insecure.url else { return false }
        guard !playbackCandidates.contains(where: { $0.absoluteString == insecureURL.absoluteString }) else {
            return false
        }

        let insertionIndex = min(currentCandidateIndex + 1, playbackCandidates.count)
        playbackCandidates.insert(insecureURL, at: insertionIndex)
        AppLogger.player.warning(
            "tlsCertificateFailure session=\(self.activeSessionToken) policyAllowed=true insertedHTTPFallback idx=\(insertionIndex) url=\(insecureURL.absoluteString, privacy: .public)"
        )
        return true
    }

    private func logFailureCategoryDetails(
        _ category: PlaybackErrorCategory,
        failingURL: URL?,
        diagnostic: String?
    ) {
        let urlString = failingURL?.absoluteString ?? "unknown"
        switch category {
        case .insecureTransportBlocked:
            AppLogger.player.error(
                "ATS media blocked in runtime bundle url=\(urlString, privacy: .public) policy=\(self.runtimeATSPolicySummary(), privacy: .public)"
            )
        case .tlsCertificate:
            AppLogger.player.error("tlsCertificateFailure candidate url=\(urlString, privacy: .public)")
        case .hostUnreachable:
            AppLogger.player.error("hostUnreachable candidate url=\(urlString, privacy: .public)")
        case .timeout:
            AppLogger.player.error("networkTimeout candidate url=\(urlString, privacy: .public)")
        case .unsupportedFormat:
            AppLogger.player.error(
                "unsupportedMediaSuspected candidate url=\(urlString, privacy: .public) note=Candidate reachable but likely unsupported by AVPlayer (container/codec mismatch)."
            )
        case .network, .unknown:
            break
        }
        if let diagnostic {
            let lower = diagnostic.lowercased()
            if lower.contains("status=416") || lower.contains("range") {
                AppLogger.player.info("rangeRequestDiagnostic candidate url=\(urlString, privacy: .public) detail=\(diagnostic, privacy: .public)")
            }
        }
    }

    private func handleCandidateFailure(
        reason: PlaybackFailureReason,
        error: Error?,
        sessionToken: UInt64,
        candidateIndex: Int,
        source: String,
        diagnostic: String? = nil
    ) {
        guard isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
        // If startup already finalized (e.g. media error), ignore late timeout callbacks
        guard !didFinalizeStartupError else { return }
        guard !didHandleCurrentCandidateFailure else { return }
        didHandleCurrentCandidateFailure = true
        cancelLiveRecoveryTask()
        cancelStallWatchdog()
        candidateTimeoutTask?.cancel()
        candidateTimeoutTask = nil

        let failingURL = playbackCandidates.indices.contains(candidateIndex)
            ? playbackCandidates[candidateIndex]
            : currentURL
        let category = categoryForFailure(reason: reason, error: error, diagnostic: diagnostic)
        logFailureCategoryDetails(category, failingURL: failingURL, diagnostic: diagnostic)

        let candidateElapsed = Date().timeIntervalSince(candidateStartedAt ?? Date())
        let totalElapsed = Date().timeIntervalSince(startupStartedAt ?? Date())
        let code = reason.errorCode ?? 0
        let errorSummary = errorChainSummary(error)
        if let diagnostic, !diagnostic.isEmpty {
            AppLogger.player.error("candidateFailed session=\(sessionToken) source=\(source, privacy: .public) idx=\(candidateIndex) reason=\(reason.metricName, privacy: .public) category=\(category.rawValue, privacy: .public) code=\(code) immediate=\(reason.shouldFailoverImmediately) elapsedCandidate=\(Self.formatSeconds(candidateElapsed), privacy: .public) elapsedTotal=\(Self.formatSeconds(totalElapsed), privacy: .public) url=\(failingURL?.absoluteString ?? "unknown", privacy: .public) error=\(errorSummary, privacy: .public) diagnostic=\(diagnostic, privacy: .public)")
        } else {
            AppLogger.player.error("candidateFailed session=\(sessionToken) source=\(source, privacy: .public) idx=\(candidateIndex) reason=\(reason.metricName, privacy: .public) category=\(category.rawValue, privacy: .public) code=\(code) immediate=\(reason.shouldFailoverImmediately) elapsedCandidate=\(Self.formatSeconds(candidateElapsed), privacy: .public) elapsedTotal=\(Self.formatSeconds(totalElapsed), privacy: .public) url=\(failingURL?.absoluteString ?? "unknown", privacy: .public) error=\(errorSummary, privacy: .public)")
        }

        // After startup already succeeded, runtime failures should recover without startup candidate thrashing.
        if didReportStartupSuccess, !isLive {
            if performRuntimeCandidateFailover(
                sessionToken: sessionToken,
                reason: reason,
                category: category,
                failingCandidateIndex: candidateIndex
            ) {
                return
            }

            let shouldRecover = shouldUseAutomaticRecovery(for: reason)
                && category != .tlsCertificate
                && category != .insecureTransportBlocked
                && category != .unsupportedFormat
            if shouldRecover {
                scheduleAutomaticRecovery(reason: reason, error: error, sessionToken: sessionToken)
            } else {
                finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken, category: category)
            }
            return
        }

        if !isLive, category == .tlsCertificate {
            _ = maybeInsertInsecureFallbackCandidate(for: failingURL, category: category)
        }

        if category == .insecureTransportBlocked {
            // ATS blocking is deterministic for the active app bundle policy; avoid noisy candidate thrashing.
            finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken, category: category)
            return
        }
        if shouldFinalizeWithoutAdditionalFailover(reason: reason, category: category, candidateIndex: candidateIndex) {
            finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken, category: category)
            return
        }

        let canContinue = advanceToNextCandidate()
        if canContinue {
            if hasStartupBudgetRemaining() == false {
                AppLogger.player.info("candidateFailover session=\(sessionToken) startup budget exceeded before next candidate")
                if shouldUseAutomaticRecovery(for: .startupBudgetExceeded) {
                    scheduleAutomaticRecovery(reason: .startupBudgetExceeded, error: error, sessionToken: sessionToken)
                } else {
                    finalizeStartupFailure(reason: .startupBudgetExceeded, error: error, sessionToken: sessionToken, category: category)
                }
                return
            }

            AppLogger.player.info(
                "candidateFailover session=\(sessionToken) nextIdx=\(self.currentCandidateIndex) reason=\(reason.metricName, privacy: .public) category=\(category.rawValue, privacy: .public)"
            )
            if isLive {
                let delay = reason.shouldFailoverImmediately ? 0 : Self.liveFailoverDelay
                scheduleLiveFailover(
                    sessionToken: sessionToken,
                    candidateIndex: currentCandidateIndex,
                    delay: delay
                )
            } else {
                // For media errors (especially -12939 mediaserverd crash),
                // add a brief delay to let media services recover before
                // creating a new AVPlayer instance on low-memory devices.
                if case .media = reason {
                    scheduleVodFailover(sessionToken: sessionToken, delay: 0.5)
                } else {
                    loadCurrentCandidate(sessionToken: sessionToken)
                    player?.play()
                    applyPlaybackRateIfNeeded()
                }
            }
            return
        }

        let shouldRecover = shouldUseAutomaticRecovery(for: reason)
            && category != .tlsCertificate
            && category != .insecureTransportBlocked
            && category != .unsupportedFormat
        if shouldRecover {
            scheduleAutomaticRecovery(reason: reason, error: error, sessionToken: sessionToken)
            return
        }

        finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken, category: category)
    }

    private func shouldFinalizeWithoutAdditionalFailover(
        reason: PlaybackFailureReason,
        category: PlaybackErrorCategory,
        candidateIndex: Int
    ) -> Bool {
        guard !isLive else { return false }

        // For deterministic missing-file errors, try at most one fallback candidate and stop.
        if case .criticalNetwork(let code) = reason,
           code == NSURLErrorFileDoesNotExist,
           candidateIndex >= 1 {
            return true
        }

        return false
    }

    private func shouldAttemptRuntimeCandidateFailover(
        reason: PlaybackFailureReason,
        category: PlaybackErrorCategory,
        candidateIndex: Int
    ) -> Bool {
        guard !isLive else { return false }
        guard runtimeVodFailoverAttempts < Self.runtimeVodFailoverLimit else { return false }
        guard candidateIndex + 1 < playbackCandidates.count else { return false }
        if category == .tlsCertificate || category == .insecureTransportBlocked {
            return false
        }
        switch reason {
        case .media:
            return true
        default:
            return category == .unsupportedFormat
        }
    }

    @discardableResult
    private func performRuntimeCandidateFailover(
        sessionToken: UInt64,
        reason: PlaybackFailureReason,
        category: PlaybackErrorCategory,
        failingCandidateIndex: Int
    ) -> Bool {
        guard shouldAttemptRuntimeCandidateFailover(
            reason: reason,
            category: category,
            candidateIndex: failingCandidateIndex
        ) else {
            return false
        }

        let remainingCandidates = Array(playbackCandidates.dropFirst(failingCandidateIndex + 1))
        guard !remainingCandidates.isEmpty else { return false }

        runtimeVodFailoverAttempts += 1
        let resumeSeconds = max(lastStablePlaybackTime, currentTime)
        AppLogger.player.warning(
            "runtimeCandidateFailover session=\(sessionToken) attempt=\(self.runtimeVodFailoverAttempts) fromIdx=\(failingCandidateIndex) remaining=\(remainingCandidates.count) reason=\(reason.metricName, privacy: .public) category=\(category.rawValue, privacy: .public)"
        )

        configure(
            urls: remainingCandidates,
            isLive: false,
            startupProfile: startupProfile,
            isRecoveryRestart: true
        )
        if resumeSeconds > 0 {
            seek(to: resumeSeconds)
        }
        if shouldAutoPlay {
            play()
        }
        return true
    }

    private func errorLogSummary(for item: AVPlayerItem?) -> String? {
        guard let event = item?.errorLog()?.events.last else { return nil }
        let statusCode = event.errorStatusCode
        let domain = event.errorDomain
        let uri = event.uri ?? "unknown_uri"
        let comment = event.errorComment ?? ""
        if comment.isEmpty {
            return "domain=\(domain) status=\(statusCode) uri=\(uri)"
        }
        return "domain=\(domain) status=\(statusCode) uri=\(uri) comment=\(comment)"
    }

    private func parsedErrorLogStatus(from diagnostic: String?) -> Int? {
        guard let diagnostic else { return nil }
        for token in diagnostic.split(separator: " ") where token.hasPrefix("status=") {
            let raw = String(token.dropFirst("status=".count))
                .trimmingCharacters(in: .punctuationCharacters)
            if let status = Int(raw) {
                return status
            }
        }
        return nil
    }

    private func shouldTreatErrorLogAsFailure(diagnostic: String?) -> Bool {
        guard let diagnostic else { return false }
        let lower = diagnostic.lowercased()
        if lower.contains("status=-12864") || lower.contains("status=-12900") || lower.contains("status=-12785") {
            return true
        }
        if lower.contains("unsupported") || lower.contains("codec") || lower.contains("decode") || lower.contains("format") {
            return true
        }
        if lower.contains("domain=coremediaerrordomain"), lower.contains("status=-12") {
            return true
        }
        return false
    }

    private func failureReasonForErrorLogDiagnostic(_ diagnostic: String?) -> PlaybackFailureReason {
        if let status = parsedErrorLogStatus(from: diagnostic) {
            return .media(code: status)
        }
        return .media(code: nil)
    }

    nonisolated static func shouldIgnoreTransientErrorLogFailure(
        didReportStartupSuccess: Bool,
        isLive: Bool,
        lastPlaybackAdvanceAt: Date?,
        now: Date,
        checkpointPosition: Double,
        currentPosition: Double,
        timeControlStatus: AVPlayer.TimeControlStatus?,
        likelyToKeepUp: Bool
    ) -> Bool {
        guard didReportStartupSuccess, !isLive else { return false }
        if currentPosition > checkpointPosition + 0.25 {
            return true
        }
        if timeControlStatus == .playing && likelyToKeepUp {
            return true
        }
        if let lastPlaybackAdvanceAt, now.timeIntervalSince(lastPlaybackAdvanceAt) < 3.0 {
            return true
        }
        return false
    }

    nonisolated static func shouldIgnoreTransientPlaybackStallFailure(
        didReportStartupSuccess: Bool,
        isLive: Bool,
        lastPlaybackAdvanceAt: Date?,
        now: Date,
        checkpointPosition: Double,
        currentPosition: Double,
        timeControlStatus: AVPlayer.TimeControlStatus?,
        likelyToKeepUp: Bool
    ) -> Bool {
        guard didReportStartupSuccess, !isLive else { return false }
        if currentPosition > checkpointPosition + 0.25 {
            return true
        }
        if timeControlStatus == .playing && likelyToKeepUp {
            return true
        }
        if let lastPlaybackAdvanceAt, now.timeIntervalSince(lastPlaybackAdvanceAt) < 2.5 {
            return true
        }
        return false
    }

    nonisolated static func shouldIgnoreTransientFailedToEndFailure(
        didReportStartupSuccess: Bool,
        isLive: Bool,
        lastPlaybackAdvanceAt: Date?,
        now: Date,
        checkpointPosition: Double,
        currentPosition: Double,
        timeControlStatus: AVPlayer.TimeControlStatus?,
        likelyToKeepUp: Bool
    ) -> Bool {
        guard didReportStartupSuccess, !isLive else { return false }
        if currentPosition > checkpointPosition + 0.25 {
            return true
        }
        if timeControlStatus == .playing && likelyToKeepUp {
            return true
        }
        if let lastPlaybackAdvanceAt, now.timeIntervalSince(lastPlaybackAdvanceAt) < 3.0 {
            return true
        }
        return false
    }

    private func errorChainSummary(_ error: Error?) -> String {
        guard let error else { return "none" }
        var parts: [String] = []
        var currentError: NSError? = error as NSError
        var depth = 0
        while depth < 6 {
            guard let current = currentError else { break }
            parts.append("\(current.domain)#\(current.code):\(current.localizedDescription)")
            currentError = current.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return parts.joined(separator: " -> ")
    }

#if targetEnvironment(simulator)
    private func applySimulatorLiveAudioFallbackIfNeeded(
        item: AVPlayerItem,
        sessionToken: UInt64,
        candidateIndex: Int
    ) {
        guard isLive else { return }
        var disabledTracks = 0
        for track in item.tracks where track.assetTrack?.mediaType == .audio {
            if track.isEnabled {
                track.isEnabled = false
                disabledTracks += 1
            }
        }
        if disabledTracks > 0 {
            AppLogger.player.info("simulatorAudioFallback session=\(sessionToken) idx=\(candidateIndex) disabledAudioTracks=\(disabledTracks)")
        }
    }
#endif

    private func scheduleLiveFailover(
        sessionToken: UInt64,
        candidateIndex: Int,
        delay: TimeInterval
    ) {
        guard isLive else { return }

        AppLogger.player.info(
            "scheduleLiveFailover session=\(sessionToken) idx=\(candidateIndex) delay=\(Self.formatSeconds(delay), privacy: .public)"
        )
        liveRecoveryTask?.cancel()
        liveRecoveryTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if Task.isCancelled { return }
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.isLive else { return }
                self.loadCurrentCandidate(sessionToken: sessionToken)
                self.player?.play()
            }
        }
    }

    private func cancelLiveRecoveryTask() {
        liveRecoveryTask?.cancel()
        liveRecoveryTask = nil
    }

    private func shouldUseAutomaticRecovery(for reason: PlaybackFailureReason) -> Bool {
        guard !isLive else { return false }
        switch reason {
        case .timeout, .startupBudgetExceeded, .network, .unknown:
            return true
        case .criticalNetwork(let code):
            // 404 / file missing is deterministic for the asset URL family: don't loop recovery.
            if code == NSURLErrorFileDoesNotExist {
                return false
            }
            return true
        case .media:
            // Media open failures should not trigger automatic whole-session restarts;
            // this causes long startup loops when all candidates belong to the same asset family.
            return false
        }
    }

    private func scheduleVodFailover(sessionToken: UInt64, delay: TimeInterval) {
        AppLogger.player.info(
            "scheduleVodFailover session=\(sessionToken) idx=\(self.currentCandidateIndex) delay=\(Self.formatSeconds(delay), privacy: .public)"
        )
        // Reuse liveRecoveryTask slot for the deferred VOD failover.
        liveRecoveryTask?.cancel()
        liveRecoveryTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if Task.isCancelled { return }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken) else { return }
                guard !self.didReportStartupSuccess else { return }
                self.loadCurrentCandidate(sessionToken: sessionToken)
                self.player?.play()
                self.applyPlaybackRateIfNeeded()
            }
        }
    }

    private func scheduleAutomaticRecovery(
        reason: PlaybackFailureReason,
        error: Error?,
        sessionToken: UInt64
    ) {
        guard isSessionCurrent(sessionToken) else { return }
        guard !playbackCandidates.isEmpty else {
            finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken)
            return
        }

        let now = Date()
        if recoveryWindowStartedAt == nil {
            recoveryWindowStartedAt = now
        }
        let elapsed = now.timeIntervalSince(recoveryWindowStartedAt ?? now)
        guard elapsed < Self.recoveryWindowDuration, recoveryAttemptCount < Self.maxRecoveryAttempts else {
            recoveryState = .failedFinal
            finalizeStartupFailure(reason: reason, error: error, sessionToken: sessionToken)
            return
        }

        recoveryAttemptCount += 1
        recoveryState = .recovering(attempt: recoveryAttemptCount, elapsed: elapsed)
        playerError = nil
        isBuffering = true
        cancelStallWatchdog()

        let delay = Self.recoveryDelay(forAttempt: recoveryAttemptCount)
        let resumeSeconds = max(lastStablePlaybackTime, currentTime)
        let candidates = playbackCandidates
        let isLivePlayback = isLive
        let profile = startupProfile

        AppLogger.player.info(
            "autoRecovery scheduled session=\(sessionToken) attempt=\(self.recoveryAttemptCount) elapsed=\(Self.formatSeconds(elapsed), privacy: .public) delay=\(Self.formatSeconds(delay), privacy: .public) reason=\(reason.metricName, privacy: .public)"
        )

        autoRecoveryTask?.cancel()
        autoRecoveryTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if Task.isCancelled { return }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken) else { return }
                guard self.shouldAutoPlay else { return }
                self.configure(
                    urls: candidates,
                    isLive: isLivePlayback,
                    startupProfile: profile,
                    isRecoveryRestart: true
                )
                if !isLivePlayback, resumeSeconds > 0 {
                    self.seek(to: resumeSeconds)
                }
                self.play()
            }
        }
    }

    private func cancelAutoRecovery() {
        autoRecoveryTask?.cancel()
        autoRecoveryTask = nil
        if case .recovering = recoveryState {
            recoveryState = .idle
        }
    }

    private func scheduleStallWatchdogIfNeeded() {
        guard !isLive else { return }
        guard shouldAutoPlay else { return }
        guard player != nil else { return }
        guard didReportStartupSuccess else { return }

        stallWatchdogTask?.cancel()
        let sessionToken = activeSessionToken
        let candidateIndex = currentCandidateIndex
        stallWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.stallWatchdogThreshold * 1_000_000_000))
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.shouldAutoPlay else { return }
                guard self.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
                self.handleStallWatchdogTriggered(now: Date())
            }
        }
    }

    private func cancelStallWatchdog() {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
    }

    /// Detects when VOD playback silently reached the end without firing
    /// AVPlayerItemDidPlayToEndTime (common with proxied streams).
    /// After a short delay, checks if the player is still idle and treats it as ended.
    private func scheduleIdleEndDetection(sessionToken: UInt64, candidateIndex: Int) {
        idleEndDetectionTask?.cancel()
        idleEndDetectionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard !self.didPlayToEnd, !self.isLive else { return }
                // Still paused, no error, not buffering — likely natural end
                guard self.player?.timeControlStatus == .paused,
                      self.playerError == nil,
                      !self.isBuffering else { return }
                // Must have had meaningful playback before (avoid false triggers on initial load)
                guard self.currentTime > 30 else { return }

                // Try all duration sources
                let itemDur = self.player?.currentItem?.duration.seconds ?? 0
                let knownDur = self.duration.isFinite && self.duration > 0 ? self.duration : nil
                let itemDurValid = itemDur.isFinite && itemDur > 10 ? itemDur : nil
                let hintDur = self.apiDurationHint != nil && self.apiDurationHint! > 10 ? self.apiDurationHint : nil
                let bestDuration = knownDur ?? itemDurValid ?? hintDur

                if let dur = bestDuration, self.currentTime >= dur - 10 {
                    AppLogger.player.info(
                        "idleEndDetection session=\(sessionToken) idx=\(candidateIndex) time=\(Self.formatSeconds(self.currentTime), privacy: .public) dur=\(Self.formatSeconds(dur), privacy: .public)"
                    )
                    self.didPlayToEnd = true
                    self.isPlaying = false
                } else if bestDuration == nil {
                    // Duration completely unknown but we played for a while and player stopped.
                    // Treat as ended to avoid stuck black screen.
                    AppLogger.player.info(
                        "idleEndDetection noDuration session=\(sessionToken) idx=\(candidateIndex) time=\(Self.formatSeconds(self.currentTime), privacy: .public)"
                    )
                    self.didPlayToEnd = true
                    self.isPlaying = false
                }
            }
        }
    }

    private func handleStallWatchdogTriggered(now: Date) {
        let cleanup = Self.stallRecoveryCleanup(
            timestamps: stallRecoveryTimestamps,
            now: now,
            window: Self.stallRecoveryWindow
        )
        stallRecoveryTimestamps = cleanup.timestamps
        guard cleanup.timestamps.count < Self.stallRecoveryLimit else {
            recoveryState = .failedFinal
            playerError = String(localized: "player.error.network")
            isBuffering = false
            return
        }

        stallRecoveryTimestamps.append(now)
        AppLogger.player.warning(
            "stallWatchdog triggered — restarting pipeline from \(Self.formatSeconds(max(self.lastStablePlaybackTime, self.currentTime)), privacy: .public)"
        )
        scheduleAutomaticRecovery(
            reason: .timeout,
            error: URLError(.timedOut),
            sessionToken: activeSessionToken
        )
    }

    private func finalizeStartupFailure(
        reason: PlaybackFailureReason,
        error: Error?,
        sessionToken: UInt64,
        category: PlaybackErrorCategory? = nil
    ) {
        guard isSessionCurrent(sessionToken) else { return }
        guard !didFinalizeStartupError else { return }
        didFinalizeStartupError = true
        didHandleCurrentCandidateFailure = true
        cancelLiveRecoveryTask()
        cancelStallWatchdog()
        cancelAutoRecovery()
        candidateTimeoutTask?.cancel()
        candidateTimeoutTask = nil
        isBuffering = false
        isPlaying = false
        let resolvedCategory = category ?? categoryForFailure(reason: reason, error: error, diagnostic: nil)
        playerError = friendlyErrorMessage(category: resolvedCategory, underlying: error)
        recoveryState = .failedFinal
        AppLogger.player.error(
            "startupFailed session=\(sessionToken) profile=\(self.startupProfile.rawValue, privacy: .public) candidates=\(self.playbackCandidates.count) reason=\(reason.metricName, privacy: .public) category=\(resolvedCategory.rawValue, privacy: .public) elapsed=\(Self.formatSeconds(Date().timeIntervalSince(self.startupStartedAt ?? Date())), privacy: .public)"
        )
    }

    private func markStartupSuccess(event: String, sessionToken: UInt64, candidateIndex: Int) {
        guard isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
        guard !didReportStartupSuccess else { return }
        didReportStartupSuccess = true
        didHandleCurrentCandidateFailure = false
        // Startup uses a small buffer; increase after playback stabilizes.
        player?.currentItem?.preferredForwardBufferDuration = isLive ? 3.0 : Self.stableVodBufferSeconds
        player?.currentItem?.preferredPeakBitRate = NetworkMonitor.shared.isExpensive ? 2_500_000 : 0
        cacheSuccessfulPlaybackFormat(candidateIndex: candidateIndex)
        cancelLiveRecoveryTask()
        cancelStallWatchdog()
        cancelAutoRecovery()
        candidateTimeoutTask?.cancel()
        candidateTimeoutTask = nil
        visualOutputValidationTask?.cancel()
        visualOutputValidationTask = nil
        probeTask?.cancel()
        probeTask = nil
        recoveryState = .idle
        recoveryWindowStartedAt = nil
        recoveryAttemptCount = 0
        let elapsed = Date().timeIntervalSince(startupStartedAt ?? Date())
        AppLogger.player.info("startupSuccess session=\(sessionToken) profile=\(self.startupProfile.rawValue, privacy: .public) event=\(event, privacy: .public) idx=\(candidateIndex) elapsed=\(Self.formatSeconds(elapsed), privacy: .public)")
    }

    private func cacheSuccessfulPlaybackFormat(candidateIndex: Int) {
        let candidateURL = playbackCandidates.indices.contains(candidateIndex)
            ? playbackCandidates[candidateIndex]
            : currentURL
        guard let candidateURL,
              let contentType = inferredContentType(for: candidateURL) else { return }
        StreamFormatCache.recordSuccess(url: candidateURL, for: contentType)
    }

    private func inferredContentType(for url: URL) -> StreamFormatCache.ContentType? {
        let path = url.path.lowercased()
        if path.contains("/live/") { return .live }
        if path.contains("/movie/") { return .vod }
        if path.contains("/series/") { return .series }
        if startupProfile == .live || isLive { return .live }
        let hasSeriesCandidate = playbackCandidates.contains { $0.path.lowercased().contains("/series/") }
        return hasSeriesCandidate ? .series : .vod
    }

    private func scheduleCandidateTimeout(sessionToken: UInt64, candidateIndex: Int, timeout: TimeInterval) {
        candidateTimeoutTask?.cancel()
        candidateTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                if self.didReportStartupSuccess { return }
                if self.didHandleCurrentCandidateFailure { return }
                self.handleCandidateFailure(
                    reason: .timeout,
                    error: nil,
                    sessionToken: sessionToken,
                    candidateIndex: candidateIndex,
                    source: "candidate_timeout"
                )
            }
        }
    }

    private func timeoutForCandidate(_ url: URL, candidateIndex _: Int) -> TimeInterval {
        Self.debugCandidateTimeout(for: url, startupProfile: startupProfile)
    }

    nonisolated static func debugCandidateTimeout(
        for url: URL,
        startupProfile: PlaybackStartupProfile
    ) -> TimeInterval {
        if startupProfile == .live {
            switch url.pathExtension.lowercased() {
            case "m3u8":
                // Live HLS often needs extra handshake/playlist latency on CDN providers.
                return 12.0
            case "ts":
                return 10.0
            case "mp4", "mkv":
                return 8.0
            default:
                return startupProfile.candidateTimeout
            }
        }

        return startupProfile.candidateTimeout
    }

    private func hasStartupBudgetRemaining(now: Date = Date()) -> Bool {
        guard let startupDeadline else { return true }
        return now <= startupDeadline
    }

    private func effectiveStartupBudget(for _: [URL], profile: PlaybackStartupProfile) -> TimeInterval {
        profile.startupBudget
    }

    private func isSessionCurrent(_ token: UInt64, candidateIndex: Int? = nil) -> Bool {
        guard token == activeSessionToken else { return false }
        if let candidateIndex, candidateIndex != currentCandidateIndex {
            return false
        }
        return true
    }

    @discardableResult
    private func invalidateSessionToken() -> UInt64 {
        activeSessionToken &+= 1
        return activeSessionToken
    }

    /// Probe top N candidates in parallel; returns the index of the first URL
    /// that responds with HTTP 2xx. Runs fully off MainActor so it never blocks the UI.
    private nonisolated static func probeAndSelectCandidate(
        from candidates: [URL],
        timeout: TimeInterval = 2.0
    ) async -> Int? {
        let probeCandidates = Array(candidates.prefix(4))
        guard !probeCandidates.isEmpty else { return nil }
        return await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, url) in probeCandidates.enumerated() {
                group.addTask {
                    var request = URLRequest(url: url)
                    request.httpMethod = "GET"
                    request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                    request.timeoutInterval = timeout
                    do {
                        let (_, response) = try await URLSession.shared.data(for: request)
                        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                        return (index, code == 200 || code == 206)
                    } catch {
                        return (index, false)
                    }
                }
            }
            for await (index, success) in group {
                if success {
                    group.cancelAll()
                    return index
                }
            }
            return nil
        }
    }

    nonisolated private static func mediaAssetOptions() -> [String: Any] {
        [
            AVURLAssetPreferPreciseDurationAndTimingKey: false,
            AVURLAssetHTTPUserAgentKey: mediaHTTPUserAgent
        ]
    }

    nonisolated private static func makeVodAsset(for url: URL) -> (asset: AVURLAsset, proxyLoader: ProgressiveMediaProxyLoader?) {
        guard shouldUseProgressiveProxy(for: url),
              let proxiedURL = ProgressiveMediaProxyLoader.proxiedURL(from: url) else {
            return (AVURLAsset(url: url, options: mediaAssetOptions()), nil)
        }

        let loader = ProgressiveMediaProxyLoader(userAgent: mediaHTTPUserAgent)
        let asset = AVURLAsset(
            url: proxiedURL,
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: false]
        )
        asset.resourceLoader.setDelegate(loader, queue: loader.callbackQueue)
        AppLogger.player.info(
            "vodProxy enabled original=\(url.absoluteString, privacy: .public) proxied=\(proxiedURL.absoluteString, privacy: .public)"
        )
        return (asset, loader)
    }

    nonisolated private static func prepareVodAsset(for url: URL) async -> VodAssetPreparation {
        guard shouldUseProgressiveProxy(for: url) else {
            let directAsset = AVURLAsset(url: url, options: mediaAssetOptions())
            return VodAssetPreparation(
                asset: directAsset,
                proxyLoader: nil,
                incompatibilityDiagnostic: nil,
                prefersCustomPlayerSurface: false
            )
        }

        let detectedCodec = await codecProbe.detectCodec(for: url, userAgent: mediaHTTPUserAgent)
        let prefersCustomPlayerSurface = shouldPreferCustomPlayerSurface(for: detectedCodec)
        switch preferredVodPreparationMode(for: detectedCodec) {
        case .directNoProxy:
            let directAsset = AVURLAsset(url: url, options: mediaAssetOptions())
            switch detectedCodec {
            case .hevc:
                let reportedHardwareSupport = hevcPlaybackSupportedOnCurrentDevice()
                AppLogger.player.info(
                    "vodCodecProbe detected=hevc action=direct_no_proxy url=\(url.absoluteString, privacy: .public) reportedHardwareSupport=\(reportedHardwareSupport)"
                )
            case .dolbyVision, .av1, .vp9:
                AppLogger.player.info(
                    "vodCodecProbe detected=\(detectedCodec.rawValue, privacy: .public) action=direct_no_proxy url=\(url.absoluteString, privacy: .public)"
                )
            case .avc, .unknown:
                break
            }
            return VodAssetPreparation(
                asset: directAsset,
                proxyLoader: nil,
                incompatibilityDiagnostic: nil,
                prefersCustomPlayerSurface: prefersCustomPlayerSurface
            )
        case .proxy:
            let (asset, proxyLoader) = makeVodAsset(for: url)
            return VodAssetPreparation(
                asset: asset,
                proxyLoader: proxyLoader,
                incompatibilityDiagnostic: nil,
                prefersCustomPlayerSurface: prefersCustomPlayerSurface
            )
        }
    }

    nonisolated static func preferredVodPreparationMode(
        for detectedCodec: ProgressiveVideoCodec
    ) -> ProgressiveVodPreparationMode {
        switch detectedCodec {
        case .avc, .hevc, .unknown:
            return .proxy
        case .dolbyVision, .av1, .vp9:
            return .directNoProxy
        }
    }

    nonisolated static func shouldPreferCustomPlayerSurface(
        for detectedCodec: ProgressiveVideoCodec
    ) -> Bool {
        switch detectedCodec {
        case .dolbyVision:
            return true
        case .hevc, .avc, .av1, .vp9, .unknown:
            return false
        }
    }

    nonisolated private static func makeVideoOutput() -> AVPlayerItemVideoOutput {
        AVPlayerItemVideoOutput(
            pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
        )
    }

    nonisolated static func shouldTreatMissingVideoFramesAsFailure(
        isLive: Bool,
        didReportStartupSuccess: Bool,
        currentTime: Double,
        hasVideoTracks: Bool,
        didObserveVideoFrame: Bool
    ) -> Bool {
        guard !isLive else { return false }
        guard didReportStartupSuccess else { return false }
        guard currentTime >= 1.5 else { return false }
        
        if !hasVideoTracks {
            return true
        }
        
        return !didObserveVideoFrame
    }

    nonisolated private static func assetHasVideoTracks(_ asset: AVAsset) async -> Bool {
        if let tracks = try? await asset.loadTracks(withMediaType: .video) {
            return !tracks.isEmpty
        }
        return false
    }

    nonisolated private static func shouldUseProgressiveProxy(for url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }

        let ext = url.pathExtension.lowercased()
        switch ext {
        case "mp4", "m4v", "mov", "mkv":
            return true
        case "m3u8", "ts":
            // HLS and transport streams are handled natively by AVPlayer.
            return false
        default:
            // URLs with no extension (e.g. CDN redirect targets with auth
            // tokens like /vauth/{token}) are likely progressive video.
            // Route them through the proxy for reliable range-request handling.
            return ext.isEmpty
        }
    }

    private func teardownPlayerState(releasePlayer: Bool = true) {
        clearMediaSelectionState()
        candidateTimeoutTask?.cancel()
        candidateTimeoutTask = nil
        probeTask?.cancel()
        probeTask = nil
        failedToEndValidationTask?.cancel()
        failedToEndValidationTask = nil
        playbackStalledValidationTask?.cancel()
        playbackStalledValidationTask = nil
        errorLogValidationTask?.cancel()
        errorLogValidationTask = nil
        autoRecoveryTask?.cancel()
        autoRecoveryTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        idleEndDetectionTask?.cancel()
        idleEndDetectionTask = nil
        cancelLiveRecoveryTask()
        lastPlaybackAdvanceObservedAt = nil
        activeVideoOutput = nil
        didObserveVideoFrame = false
        if let periodicTimeObserver {
            player?.removeTimeObserver(periodicTimeObserver)
            self.periodicTimeObserver = nil
        }
        statusObservation = nil
        timeControlObservation = nil
        bufferEmptyObservation = nil
        likelyToKeepUpObservation = nil
        bufferFullObservation = nil
        if let failedToPlayObserver {
            NotificationCenter.default.removeObserver(failedToPlayObserver)
            self.failedToPlayObserver = nil
        }
        if let endedObserver {
            NotificationCenter.default.removeObserver(endedObserver)
            self.endedObserver = nil
        }
        if let playbackStalledObserver {
            NotificationCenter.default.removeObserver(playbackStalledObserver)
            self.playbackStalledObserver = nil
        }
        if let errorLogObserver {
            NotificationCenter.default.removeObserver(errorLogObserver)
            self.errorLogObserver = nil
        }

        guard releasePlayer else {
            // Soft teardown for candidate transitions: keep the current AVPlayer in the
            // SwiftUI hierarchy so there is no flash to black while the next candidate
            // loads. The caller is responsible for releasing the old player after the
            // new one is assigned to self.player.
            player?.pause()
            #if canImport(MobileVLCKit)
            vlcPlayer?.pause()
            #endif
            return
        }

        // Publish nil immediately so SwiftUI removes the player from the hierarchy
        let playerToRelease = player
        let proxyLoaderToRelease = activeProxyLoader
        player = nil
        activeProxyLoader = nil
        #if canImport(MobileVLCKit)
        let vlcToRelease = vlcPlayer
        vlcPlayer = nil
        vlcObserverTask?.cancel()
        vlcObserverTask = nil
        #endif
        isVLCEngineActive = false

        // Defer actual cleanup to next run loop cycle — avoids blocking the main thread
        // when media services are in recovery state after rapid AVPlayer creation failures
        if let playerToRelease {
            DispatchQueue.main.async {
                playerToRelease.pause()
                playerToRelease.replaceCurrentItem(with: nil)
            }
        }
        #if canImport(MobileVLCKit)
        if let vlcToRelease {
            DispatchQueue.main.async {
                vlcToRelease.stop()
            }
        }
        #endif
        proxyLoaderToRelease?.invalidate()
    }

    private func applyPendingSeekIfNeeded() {
        guard let seekSeconds = pendingSeekSeconds,
              let player,
              let item = player.currentItem,
              item.status == .readyToPlay else {
            return
        }

        let duration = item.duration.seconds
        let adjustedSeconds: Double
        if duration.isFinite, duration > 1 {
            adjustedSeconds = min(max(0, seekSeconds), max(0, duration - 1))
        } else {
            adjustedSeconds = max(0, seekSeconds)
        }

        // Use a 1-second tolerance window instead of .zero.
        // .zero forces frame-accurate decoding from the nearest keyframe which is slow
        // on streaming content with large GOP sizes. 1 s is imperceptible for resume-from-
        // position and interactive scrubbing while significantly reducing seek latency.
        let tolerance = CMTime(seconds: 1, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: adjustedSeconds, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] _ in
            Task { @MainActor in
                self?.pendingSeekSeconds = nil
                self?.scheduleStallWatchdogIfNeeded()
            }
        }
    }

    private func loadDurationAsync(for item: AVPlayerItem, sessionToken: UInt64, candidateIndex: Int) {
        Task.detached(priority: .utility) { [weak self] in
            let loadedDuration: CMTime
            do {
                loadedDuration = try await item.asset.load(.duration)
            } catch {
                return
            }

            let durationSeconds = loadedDuration.seconds
            guard durationSeconds.isFinite, durationSeconds > 0 else { return }

            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.isSessionCurrent(sessionToken, candidateIndex: candidateIndex) else { return }
                guard self.player?.currentItem === item else { return }
                self.duration = durationSeconds
            }
        }
    }

    private func clearMediaSelectionState() {
        availableSubtitleTracks = []
        selectedSubtitleTrack = nil
        availableAudioTracks = []
        selectedAudioTrack = nil
    }

    private func applyPlaybackRateIfNeeded() {
        guard shouldAutoPlay else { return }
        guard playbackRate != 1 else { return }
        player?.rate = playbackRate
    }

    nonisolated static func recoveryDelay(forAttempt attempt: Int) -> TimeInterval {
        guard attempt > 0 else { return recoveryBackoffSchedule[0] }
        let index = (attempt - 1) % recoveryBackoffSchedule.count
        return recoveryBackoffSchedule[index]
    }

    nonisolated static func stallRecoveryCleanup(
        timestamps: [Date],
        now: Date,
        window: TimeInterval = stallRecoveryWindow
    ) -> (timestamps: [Date], canRecover: Bool) {
        let valid = timestamps.filter { now.timeIntervalSince($0) <= window }
        return (valid, valid.count < stallRecoveryLimit)
    }

    private static func formatSeconds(_ value: TimeInterval) -> String {
        String(format: "%.2fs", value)
    }

    nonisolated private static func hevcPlaybackSupportedOnCurrentDevice() -> Bool {
#if targetEnvironment(simulator)
        return false
#else
        VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
#endif
    }

    private func runtimeATSPolicySummary() -> String {
        guard let ats = Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any] else {
            return "NSAppTransportSecurity=missing"
        }
        let allowsArbitraryLoads = (ats["NSAllowsArbitraryLoads"] as? Bool) ?? false
        let allowsForMedia = (ats["NSAllowsArbitraryLoadsForMedia"] as? Bool) ?? false
        let allowsInWebContent = (ats["NSAllowsArbitraryLoadsInWebContent"] as? Bool) ?? false
        let exceptionDomains = (ats["NSExceptionDomains"] as? [String: Any])?.keys.sorted().joined(separator: ",") ?? "none"
        return "NSAllowsArbitraryLoads=\(allowsArbitraryLoads) NSAllowsArbitraryLoadsForMedia=\(allowsForMedia) NSAllowsArbitraryLoadsInWebContent=\(allowsInWebContent) NSExceptionDomains=\(exceptionDomains)"
    }

    private func logRuntimeATSPolicyIfNeeded(sessionToken: UInt64) {
        guard !Self.didLogRuntimeATSPolicy else { return }
        Self.didLogRuntimeATSPolicy = true
        AppLogger.player.info(
            "runtimeATS session=\(sessionToken) \(self.runtimeATSPolicySummary(), privacy: .public)"
        )
    }
}

enum ProgressiveVideoCodec: String, Equatable {
    case avc
    case hevc
    case dolbyVision
    case av1
    case vp9
    case unknown
}

enum ProgressiveVodPreparationMode: Equatable {
    case directNoProxy
    case proxy
}

actor ProgressiveVideoCodecProbe {
    private let session: URLSession
    private var cache: [String: ProgressiveVideoCodec] = [:]

    init(configuration: URLSessionConfiguration = .ephemeral) {
        let sessionConfiguration = configuration.copy() as? URLSessionConfiguration ?? .ephemeral
        sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        sessionConfiguration.timeoutIntervalForRequest = 12.0
        sessionConfiguration.timeoutIntervalForResource = 12.0
        sessionConfiguration.waitsForConnectivity = false
        self.session = URLSession(configuration: sessionConfiguration)
    }

    func detectCodec(for url: URL, userAgent: String) async -> ProgressiveVideoCodec {
        let key = url.absoluteString
        if let cached = cache[key] {
            return cached
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12.0
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=0-4194303", forHTTPHeaderField: "Range")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        let detected: ProgressiveVideoCodec
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse,
               http.statusCode == 200 || http.statusCode == 206 {
                detected = Self.detectCodec(in: data)
            } else {
                detected = .unknown
            }
        } catch {
            detected = .unknown
        }

        cache[key] = detected
        return detected
    }

    nonisolated static func detectCodec(in data: Data) -> ProgressiveVideoCodec {
        if containsASCII("dvhe", in: data) || containsASCII("dvh1", in: data) {
            return .dolbyVision
        }
        if containsASCII("hev1", in: data) || containsASCII("hvc1", in: data) {
            return .hevc
        }
        if containsASCII("av01", in: data) {
            return .av1
        }
        if containsASCII("vp09", in: data) {
            return .vp9
        }
        if containsASCII("avc1", in: data) {
            return .avc
        }
        return .unknown
    }

    nonisolated private static func containsASCII(_ token: String, in data: Data) -> Bool {
        guard let needle = token.data(using: .ascii), !needle.isEmpty else { return false }
        return data.range(of: needle) != nil
    }
}

private final class ProgressiveMediaProxyLoader: NSObject {
    static let proxyHTTPScheme = "alphaxproxyhttps"
    static let proxyHTTPSScheme = "alphaxproxyhttp"

    final class PendingRequest {
        let loadingRequest: AVAssetResourceLoadingRequest
        let originalURL: URL
        let rangeHeader: String?
        let requestedOffset: Int64
        let expectedResponseLength: Int64?
        let contentInfoOnly: Bool
        var task: URLSessionDataTask?
        var totalContentLength: Int64?
        var respondedLength: Int64 = 0
        var isFinished = false

        init(
            loadingRequest: AVAssetResourceLoadingRequest,
            originalURL: URL,
            rangeHeader: String?,
            requestedOffset: Int64,
            expectedResponseLength: Int64?,
            contentInfoOnly: Bool
        ) {
            self.loadingRequest = loadingRequest
            self.originalURL = originalURL
            self.rangeHeader = rangeHeader
            self.requestedOffset = requestedOffset
            self.expectedResponseLength = expectedResponseLength
            self.contentInfoOnly = contentInfoOnly
        }
    }

    let callbackQueue = DispatchQueue(label: "com.alphax.player.vodproxy.loader")

    private let userAgent: String
    private let lock = NSLock()
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 30.0
        configuration.timeoutIntervalForResource = 3600.0
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    private var pendingByTaskID: [Int: PendingRequest] = [:]
    private var taskIDByRequestID: [ObjectIdentifier: Int] = [:]

    init(userAgent: String) {
        self.userAgent = userAgent
    }

    func invalidate() {
        let pendingRequests: [PendingRequest]
        lock.lock()
        pendingRequests = Array(pendingByTaskID.values)
        pendingByTaskID.removeAll()
        taskIDByRequestID.removeAll()
        lock.unlock()

        for pending in pendingRequests where !pending.isFinished {
            pending.isFinished = true
            pending.task?.cancel()
            pending.loadingRequest.finishLoading(with: URLError(.cancelled))
        }
        session.invalidateAndCancel()
    }

    static func proxiedURL(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = scheme == "https" ? proxyHTTPScheme : proxyHTTPSScheme
        return components.url
    }

    static func originalURL(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch scheme {
        case proxyHTTPScheme:
            components.scheme = "https"
        case proxyHTTPSScheme:
            components.scheme = "http"
        default:
            return nil
        }
        return components.url
    }

    private static func parsedTotalContentLength(from response: HTTPURLResponse) -> Int64? {
        if let contentRange = response.value(forHTTPHeaderField: "Content-Range"),
           let total = totalLength(fromContentRange: contentRange),
           total > 0 {
            return total
        }

        if response.statusCode == 200,
           let contentLength = response.value(forHTTPHeaderField: "Content-Length"),
           let total = Int64(contentLength),
           total > 0 {
            return total
        }

        if response.statusCode == 200, response.expectedContentLength > 0 {
            return response.expectedContentLength
        }

        return nil
    }

    private static func totalLength(fromContentRange value: String) -> Int64? {
        guard let slash = value.lastIndex(of: "/") else { return nil }
        let total = value[value.index(after: slash)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard total != "*", let parsed = Int64(total), parsed > 0 else { return nil }
        return parsed
    }

    private static func contentTypeIdentifier(for response: HTTPURLResponse, fallbackURL: URL) -> String {
        if let mimeType = response.mimeType,
           let contentType = UTType(mimeType: mimeType) {
            return contentType.identifier
        }

        let pathExtension = fallbackURL.pathExtension
        if !pathExtension.isEmpty,
           let contentType = UTType(filenameExtension: pathExtension) {
            return contentType.identifier
        }

        return UTType.movie.identifier
    }

    private static func requestParameters(for loadingRequest: AVAssetResourceLoadingRequest) -> (
        offset: Int64,
        expectedLength: Int64?,
        rangeHeader: String?,
        contentInfoOnly: Bool
    ) {
        guard let dataRequest = loadingRequest.dataRequest else {
            return (0, 2, "bytes=0-1", true)
        }

        let requestedOffset = max(dataRequest.requestedOffset, dataRequest.currentOffset)
        if dataRequest.requestsAllDataToEndOfResource {
            return (requestedOffset, nil, "bytes=\(requestedOffset)-", false)
        }

        let requestedEndOffset = dataRequest.requestedOffset + Int64(dataRequest.requestedLength)
        let remaining = max(Int64(1), requestedEndOffset - requestedOffset)
        let endOffset = requestedOffset + remaining - 1
        return (requestedOffset, remaining, "bytes=\(requestedOffset)-\(endOffset)", false)
    }

    private func store(_ pending: PendingRequest, for task: URLSessionDataTask) {
        lock.lock()
        pendingByTaskID[task.taskIdentifier] = pending
        taskIDByRequestID[ObjectIdentifier(pending.loadingRequest)] = task.taskIdentifier
        lock.unlock()
    }

    private func pending(for taskID: Int) -> PendingRequest? {
        lock.lock()
        let pending = pendingByTaskID[taskID]
        lock.unlock()
        return pending
    }

    private func removePending(taskID: Int) -> PendingRequest? {
        lock.lock()
        let pending = pendingByTaskID.removeValue(forKey: taskID)
        if let pending {
            taskIDByRequestID.removeValue(forKey: ObjectIdentifier(pending.loadingRequest))
        }
        lock.unlock()
        return pending
    }

    private func finishSuccessfully(taskID: Int) {
        guard let pending = removePending(taskID: taskID), !pending.isFinished else { return }
        pending.isFinished = true
        pending.loadingRequest.finishLoading()
        pending.task?.cancel()
    }

    private func finishWithError(taskID: Int, error: Error) {
        guard let pending = removePending(taskID: taskID), !pending.isFinished else { return }
        pending.isFinished = true
        pending.loadingRequest.finishLoading(with: error)
        pending.task?.cancel()
    }

    private func updateContentInformation(for pending: PendingRequest, response: HTTPURLResponse) {
        pending.totalContentLength = pending.totalContentLength ?? Self.parsedTotalContentLength(from: response)
        guard let contentInformation = pending.loadingRequest.contentInformationRequest else { return }
        contentInformation.isByteRangeAccessSupported = true
        contentInformation.contentType = Self.contentTypeIdentifier(for: response, fallbackURL: response.url ?? pending.originalURL)
        if let totalContentLength = pending.totalContentLength {
            contentInformation.contentLength = totalContentLength
        }
    }
}

extension ProgressiveMediaProxyLoader: AVAssetResourceLoaderDelegate {
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let requestURL = loadingRequest.request.url,
              let originalURL = Self.originalURL(from: requestURL) else {
            return false
        }

        let parameters = Self.requestParameters(for: loadingRequest)
        var request = URLRequest(url: originalURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15.0
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("pt-BR,pt;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let rangeHeader = parameters.rangeHeader {
            request.setValue(rangeHeader, forHTTPHeaderField: "Range")
        }

        let pending = PendingRequest(
            loadingRequest: loadingRequest,
            originalURL: originalURL,
            rangeHeader: parameters.rangeHeader,
            requestedOffset: parameters.offset,
            expectedResponseLength: parameters.expectedLength,
            contentInfoOnly: parameters.contentInfoOnly
        )
        let task = session.dataTask(with: request)
        pending.task = task
        store(pending, for: task)
        AppLogger.player.info(
            "vodProxy request start url=\(originalURL.absoluteString, privacy: .public) range=\(parameters.rangeHeader ?? "none", privacy: .public)"
        )
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let taskID: Int?
        lock.lock()
        taskID = taskIDByRequestID.removeValue(forKey: ObjectIdentifier(loadingRequest))
        let pending = taskID.flatMap { pendingByTaskID.removeValue(forKey: $0) }
        lock.unlock()

        pending?.isFinished = true
        pending?.task?.cancel()
    }
}

extension ProgressiveMediaProxyLoader: URLSessionDataDelegate, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var redirected = request
        if let userAgent = task.currentRequest?.value(forHTTPHeaderField: "User-Agent") {
            redirected.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let accept = task.currentRequest?.value(forHTTPHeaderField: "Accept") {
            redirected.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let acceptEncoding = task.currentRequest?.value(forHTTPHeaderField: "Accept-Encoding") {
            redirected.setValue(acceptEncoding, forHTTPHeaderField: "Accept-Encoding")
        }
        if let acceptLanguage = task.currentRequest?.value(forHTTPHeaderField: "Accept-Language") {
            redirected.setValue(acceptLanguage, forHTTPHeaderField: "Accept-Language")
        }
        if let range = task.currentRequest?.value(forHTTPHeaderField: "Range") {
            redirected.setValue(range, forHTTPHeaderField: "Range")
        }
        completionHandler(redirected)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let pending = pending(for: dataTask.taskIdentifier) else {
            completionHandler(.cancel)
            return
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            finishWithError(taskID: dataTask.taskIdentifier, error: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }

        let statusCode = httpResponse.statusCode
        guard statusCode == 200 || statusCode == 206 else {
            AppLogger.player.error(
                "vodProxy response rejected url=\((httpResponse.url ?? pending.originalURL).absoluteString, privacy: .public) status=\(statusCode)"
            )
            finishWithError(taskID: dataTask.taskIdentifier, error: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }

        if pending.requestedOffset > 0, statusCode != 206 {
            AppLogger.player.error(
                "vodProxy response rejected nonPartialRange url=\((httpResponse.url ?? pending.originalURL).absoluteString, privacy: .public) requestedOffset=\(pending.requestedOffset) status=\(statusCode)"
            )
            finishWithError(taskID: dataTask.taskIdentifier, error: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }

        updateContentInformation(for: pending, response: httpResponse)
        AppLogger.player.info(
            "vodProxy response url=\((httpResponse.url ?? pending.originalURL).absoluteString, privacy: .public) status=\(statusCode) range=\(pending.rangeHeader ?? "none", privacy: .public) total=\(pending.totalContentLength ?? 0)"
        )

        if pending.contentInfoOnly {
            finishSuccessfully(taskID: dataTask.taskIdentifier)
            completionHandler(.cancel)
            return
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let pending = pending(for: dataTask.taskIdentifier), !pending.isFinished else { return }
        guard let dataRequest = pending.loadingRequest.dataRequest else {
            finishSuccessfully(taskID: dataTask.taskIdentifier)
            return
        }

        var chunk = data
        if let expectedLength = pending.expectedResponseLength {
            let remaining = max(Int64(0), expectedLength - pending.respondedLength)
            if remaining == 0 {
                finishSuccessfully(taskID: dataTask.taskIdentifier)
                return
            }
            if Int64(chunk.count) > remaining {
                chunk = Data(chunk.prefix(Int(remaining)))
            }
        }

        if pending.requestedOffset + pending.respondedLength < 5_000_000 {
            let hev1 = Data("hev1".utf8)
            let hvc1 = Data("hvc1".utf8)
            while let range = chunk.range(of: hev1) {
                chunk.replaceSubrange(range, with: hvc1)
            }
        }

        dataRequest.respond(with: chunk)
        pending.respondedLength += Int64(chunk.count)

        if let expectedLength = pending.expectedResponseLength,
           pending.respondedLength >= expectedLength {
            finishSuccessfully(taskID: dataTask.taskIdentifier)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let pending = pending(for: task.taskIdentifier), !pending.isFinished else {
            _ = removePending(taskID: task.taskIdentifier)
            return
        }

        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                finishSuccessfully(taskID: task.taskIdentifier)
                return
            }
            AppLogger.player.error(
                "vodProxy request failed url=\(pending.originalURL.absoluteString, privacy: .public) range=\(pending.rangeHeader ?? "none", privacy: .public) error=\(String(describing: error), privacy: .public)"
            )
            finishWithError(taskID: task.taskIdentifier, error: error)
            return
        }

        if let expectedLength = pending.expectedResponseLength,
           pending.respondedLength < expectedLength {
            finishWithError(taskID: task.taskIdentifier, error: URLError(.badServerResponse))
            return
        }

        finishSuccessfully(taskID: task.taskIdentifier)
    }
}
