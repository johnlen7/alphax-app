import Foundation
import SwiftUI

/// Coordinates seamless episode transitions within a single VideoPlayerView instance.
/// Instead of dismissing/recreating the fullScreenCover (which causes AVPlayer freezes),
/// the coordinator updates published properties that VideoPlayerView observes via onChange.
@MainActor
final class PlaybackCoordinator: ObservableObject {
    @Published var url: URL
    @Published var candidateURLs: [URL]
    @Published var title: String
    @Published var isLive: Bool
    @Published var initialStartSeconds: Double?
    @Published var apiDurationSeconds: Double?
    @Published var progressContext: PlaybackProgressContext?
    @Published var onPlaybackEnded: (() -> Void)?

    /// Monotonic transition ID — guarantees onChange fires even if URL is identical.
    @Published private(set) var episodeTransitionId: UUID = UUID()

    init(
        url: URL,
        candidateURLs: [URL],
        title: String,
        isLive: Bool,
        initialStartSeconds: Double?,
        apiDurationSeconds: Double?,
        progressContext: PlaybackProgressContext?,
        onPlaybackEnded: (() -> Void)?
    ) {
        self.url = url
        self.candidateURLs = candidateURLs
        self.title = title
        self.isLive = isLive
        self.initialStartSeconds = initialStartSeconds
        self.apiDurationSeconds = apiDurationSeconds
        self.progressContext = progressContext
        self.onPlaybackEnded = onPlaybackEnded
    }

    /// Update all properties for a seamless episode transition within the same player.
    func transition(
        url: URL,
        candidateURLs: [URL],
        title: String,
        isLive: Bool,
        initialStartSeconds: Double?,
        apiDurationSeconds: Double?,
        progressContext: PlaybackProgressContext?,
        onPlaybackEnded: (() -> Void)?
    ) {
        self.url = url
        self.candidateURLs = candidateURLs
        self.title = title
        self.isLive = isLive
        self.initialStartSeconds = initialStartSeconds
        self.apiDurationSeconds = apiDurationSeconds
        self.progressContext = progressContext
        self.onPlaybackEnded = onPlaybackEnded
        self.episodeTransitionId = UUID()
    }
}
