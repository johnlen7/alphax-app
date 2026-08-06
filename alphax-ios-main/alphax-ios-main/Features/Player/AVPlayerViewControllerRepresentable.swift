import SwiftUI
import AVKit

struct AVPlayerViewControllerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer
    var allowsPictureInPicturePlayback: Bool = true
    var updatesNowPlayingInfoCenter: Bool = true
    var showsPlaybackControls: Bool = false
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill
    var onDismiss: (() -> Void)?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.delegate = context.coordinator
        controller.player = player
        controller.showsPlaybackControls = showsPlaybackControls
        controller.videoGravity = videoGravity
        #if !os(tvOS)
        controller.updatesNowPlayingInfoCenter = updatesNowPlayingInfoCenter
        #endif
        #if !os(tvOS)
        controller.allowsPictureInPicturePlayback = allowsPictureInPicturePlayback
        #endif
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
        uiViewController.videoGravity = videoGravity
        #if !os(tvOS)
        uiViewController.allowsPictureInPicturePlayback = allowsPictureInPicturePlayback
        uiViewController.updatesNowPlayingInfoCenter = updatesNowPlayingInfoCenter
        #endif
        uiViewController.showsPlaybackControls = showsPlaybackControls
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismiss: onDismiss)
    }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        private let onDismiss: (() -> Void)?

        init(onDismiss: (() -> Void)?) {
            self.onDismiss = onDismiss
        }

        #if os(iOS)
        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator
        ) {
            onDismiss?()
        }
        #endif
    }
}

struct AVPlayerLayerViewRepresentable: UIViewRepresentable {
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.player = player
        view.videoGravity = videoGravity
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        uiView.player = player
        uiView.videoGravity = videoGravity
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }

    var videoGravity: AVLayerVideoGravity {
        get { playerLayer.videoGravity }
        set { playerLayer.videoGravity = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
