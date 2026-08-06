import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum AlphaXTypographyDevice {
    static var isPad: Bool {
        #if os(tvOS)
        return false
        #else
        #if canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
        #endif
    }
}

extension Font {
    static var alphaXH1: Font {
        #if os(tvOS)
        return .system(size: 48, weight: .bold)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 40 : 34, weight: .bold)
        #endif
    }

    static var alphaXH2: Font {
        #if os(tvOS)
        return .system(size: 38, weight: .semibold)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 32 : 28, weight: .semibold)
        #endif
    }

    static var alphaXH3: Font {
        #if os(tvOS)
        return .system(size: 30, weight: .semibold)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 26 : 22, weight: .semibold)
        #endif
    }

    static var alphaXBody: Font {
        #if os(tvOS)
        return .system(size: 24, weight: .regular)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 18 : 16, weight: .regular)
        #endif
    }

    static var alphaXBodyBold: Font {
        #if os(tvOS)
        return .system(size: 24, weight: .semibold)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 18 : 16, weight: .semibold)
        #endif
    }

    static var alphaXCaption: Font {
        #if os(tvOS)
        return .system(size: 20, weight: .regular)
        #else
        return .system(size: AlphaXTypographyDevice.isPad ? 15 : 13, weight: .regular)
        #endif
    }
}
