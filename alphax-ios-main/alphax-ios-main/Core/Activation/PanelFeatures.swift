// AlphaX — Feature flags that the panel can toggle per user.
//
// When a device is activated via the panel (not via App Store IAP), the admin
// chooses which input methods the user is allowed to see in LoginView. Devices
// activated via IAP get all features (`.unlockedAll`) — Apple does not let the
// developer restrict what the buyer can do with what they paid for.

import Foundation

struct PanelFeatures: Codable, Equatable {
    var allowM3UUpload: Bool
    var allowM3UURL: Bool
    var allowXtreamLogin: Bool

    static let unlockedAll = PanelFeatures(
        allowM3UUpload: true,
        allowM3UURL: true,
        allowXtreamLogin: true
    )

    static let none = PanelFeatures(
        allowM3UUpload: false,
        allowM3UURL: false,
        allowXtreamLogin: false
    )

    var hasAnyInputMethod: Bool {
        allowM3UUpload || allowM3UURL || allowXtreamLogin
    }
}

/// Optional pre-configured credentials the admin can fill in. When present,
/// the app skips the login form entirely and connects with these creds.
struct PanelPreset: Codable, Equatable {
    var xtreamServerURL: String?
    var xtreamUsername: String?
    var xtreamPassword: String?
    var m3uURL: String?

    var hasXtream: Bool {
        guard
            let url = xtreamServerURL, !url.isEmpty,
            let user = xtreamUsername, !user.isEmpty,
            let pass = xtreamPassword, !pass.isEmpty
        else { return false }
        return true
    }

    var hasM3U: Bool {
        guard let url = m3uURL else { return false }
        return !url.isEmpty
    }

    var isEmpty: Bool {
        !hasXtream && !hasM3U
    }
}
