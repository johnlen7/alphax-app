// AlphaX — (Deprecated) Demo disclaimer screen.
// The panel-backed demo server was removed; the new demo mode uses local
// `DemoCatalog` data and does not require a separate disclaimer (the
// first-launch `DisclaimerView` already covers the media-player disclaimer).
// Empty stub kept only so the Xcode project continues to build while this
// file is removed from the project navigator.

import SwiftUI

struct DemoDisclaimerView: View {
    var onAccept: () -> Void = {}
    var body: some View { EmptyView() }
}
