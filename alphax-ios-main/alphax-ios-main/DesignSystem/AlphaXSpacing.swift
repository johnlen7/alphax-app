import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

enum AlphaXSpacing {
    static var xs: CGFloat { values.xs }
    static var sm: CGFloat { values.sm }
    static var md: CGFloat { values.md }
    static var lg: CGFloat { values.lg }
    static var xl: CGFloat { values.xl }
    static var xxl: CGFloat { values.xxl }

    private static var values: (xs: CGFloat, sm: CGFloat, md: CGFloat, lg: CGFloat, xl: CGFloat, xxl: CGFloat) {
        #if os(tvOS)
        return (6, 12, 18, 24, 36, 48)
        #else
        #if canImport(UIKit)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return (5, 10, 14, 18, 28, 36)
        }
        #endif
        return (4, 8, 12, 16, 24, 32)
        #endif
    }
}