import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum LayoutDeviceClass {
    case iPhone
    case iPad
    case tv
}

enum LayoutIconSize {
    case small
    case medium
    case large
}

struct LayoutMetrics {
    let deviceClass: LayoutDeviceClass
    let isCompact: Bool
    let screenScale: CGFloat

    var posterMinWidth: CGFloat {
        switch deviceClass {
        case .iPhone: return 110
        case .iPad: return 140
        case .tv: return 200
        }
    }

    var sidebarWidth: CGFloat {
        switch deviceClass {
        case .iPhone: return 180
        case .iPad: return 260
        case .tv: return 320
        }
    }

    var headerHeight: CGFloat {
        switch deviceClass {
        case .iPhone: return 200
        case .iPad: return 300
        case .tv: return 400
        }
    }

    var gridMinimum: CGFloat {
        switch deviceClass {
        case .iPhone: return 110
        case .iPad: return 150
        case .tv: return 220
        }
    }

    var maxContentWidth: CGFloat {
        switch deviceClass {
        case .iPhone: return .infinity
        case .iPad: return 1200
        case .tv: return .infinity
        }
    }

    var channelIconSize: CGFloat {
        switch deviceClass {
        case .iPhone: return 36
        case .iPad: return 48
        case .tv: return 64
        }
    }

    var channelNumberWidth: CGFloat {
        switch deviceClass {
        case .iPhone: return 28
        case .iPad: return 38
        case .tv: return 52
        }
    }

    var progressBarHeight: CGFloat {
        switch deviceClass {
        case .iPhone: return 4
        case .iPad: return 5
        case .tv: return 6
        }
    }

    var accountCardWidth: CGFloat {
        switch deviceClass {
        case .iPhone: return .infinity
        case .iPad: return 500
        case .tv: return 600
        }
    }

    func iconSize(_ size: LayoutIconSize) -> CGFloat {
        switch (deviceClass, size) {
        case (.iPhone, .small): return 16
        case (.iPhone, .medium): return 20
        case (.iPhone, .large): return 28
        case (.iPad, .small): return 20
        case (.iPad, .medium): return 26
        case (.iPad, .large): return 32
        case (.tv, .small): return 26
        case (.tv, .medium): return 34
        case (.tv, .large): return 38
        }
    }

    static func resolve(horizontalSizeClass: UserInterfaceSizeClass?) -> LayoutMetrics {
        #if os(tvOS)
        let deviceClass: LayoutDeviceClass = .tv
        #else
        #if canImport(UIKit)
        let idiom = UIDevice.current.userInterfaceIdiom
        let deviceClass: LayoutDeviceClass = idiom == .pad ? .iPad : .iPhone
        #else
        let deviceClass: LayoutDeviceClass = .iPhone
        #endif
        #endif

        #if canImport(UIKit)
        let scale = UIScreen.main.scale
        #else
        let scale: CGFloat = 1
        #endif

        return LayoutMetrics(
            deviceClass: deviceClass,
            isCompact: horizontalSizeClass == .compact,
            screenScale: scale
        )
    }
}

private struct LayoutMetricsKey: EnvironmentKey {
    static let defaultValue: LayoutMetrics = LayoutMetrics.resolve(horizontalSizeClass: nil)
}

extension EnvironmentValues {
    var layoutMetrics: LayoutMetrics {
        get { self[LayoutMetricsKey.self] }
        set { self[LayoutMetricsKey.self] = newValue }
    }
}

struct AdaptiveLayoutProvider: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content.environment(\.layoutMetrics, LayoutMetrics.resolve(horizontalSizeClass: horizontalSizeClass))
    }
}

extension View {
    func withAdaptiveLayout() -> some View {
        modifier(AdaptiveLayoutProvider())
    }
}
