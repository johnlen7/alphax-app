import SwiftUI

// NOTA: Para rodar este arquivo sem erro de compilação,
// o MobileVLCKit deve estar instalado via Cocoapods no projeto.
#if canImport(MobileVLCKit)
import MobileVLCKit

/// Thread-safe container for VLC's OpenGL rendering.
/// MobileVLCKit modifies CALayer contents from a background rendering thread,
/// which triggers UIKit's main-thread assertion. This subclass suppresses
/// implicit animations so the assertion path is not hit.
private final class VLCRenderView: UIView {
    override class var layerClass: AnyClass { CALayer.self }

    override func action(for layer: CALayer, forKey event: String) -> (any CAAction)? {
        // Return NSNull to suppress all implicit layer animations.
        // This prevents UIKit from checking thread-safety for animation actions
        // when VLC's background renderer updates the layer contents.
        NSNull()
    }
}

struct VLCPlayerView: UIViewRepresentable {
    @Binding var player: VLCMediaPlayer?

    final class Coordinator {
        /// Persistent render view reused across SwiftUI layout passes.
        /// Avoids VLC losing its drawable during fullscreen transitions.
        let renderView: UIView = {
            let v = VLCRenderView()
            v.backgroundColor = .black
            v.isUserInteractionEnabled = false
            return v
        }()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        // Container view that SwiftUI owns. The persistent renderView lives inside.
        let container = UIView()
        container.backgroundColor = .black
        container.isUserInteractionEnabled = false

        let renderView = context.coordinator.renderView
        renderView.frame = container.bounds
        renderView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(renderView)

        player?.drawable = renderView
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let renderView = context.coordinator.renderView
        // Re-parent the persistent render view if SwiftUI recreated the container.
        if renderView.superview !== uiView {
            renderView.frame = uiView.bounds
            renderView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            uiView.addSubview(renderView)
        }
        // Ensure VLC is always drawing to our render view.
        if player?.drawable as? UIView !== renderView {
            player?.drawable = renderView
        }
    }
}
#else
// Um fallback seguro caso esquecerem de importar o MobileVLCKit
struct VLCPlayerView: View {
    @Binding var player: Any?

    var body: some View {
        ZStack {
            Color.black
            Text("MobileVLCKit não encontrado.\nInstale via Podfile.")
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
        }
    }
}
#endif
