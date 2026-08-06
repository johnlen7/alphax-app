// AlphaX — Synthetic MAC address generator.
//
// iOS has not exposed the real Wi-Fi MAC to third-party apps since iOS 7
// (sysctl always returns 02:00:00:00:00:00). To give the activation panel a
// stable MAC-formatted device identifier — same pattern Smarters / iMPlayer /
// Televizo use — we derive a synthetic MAC from `identifierForVendor` on
// first launch and persist it in the Keychain forever.
//
// The first byte is forced to `02` (locally-administered, unicast), which is
// the IEEE convention for non-globally-unique MACs. This makes it clear to
// any network analyzer that this is *not* a real hardware address.

import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum DeviceMAC {
    /// Returns the device's stable synthetic MAC, generating it on first call.
    /// Format: `02:1A:2B:3C:4D:5E` (uppercase, colon-separated, six octets).
    static var current: String {
        if let stored = KeychainHelper.load(.deviceMACAddress), isValid(stored) {
            return stored
        }
        let generated = generate()
        KeychainHelper.save(generated, for: .deviceMACAddress)
        return generated
    }

    /// Same as `current` but without padding/colons — useful for compact display
    /// or URL parameters: `021A2B3C4D5E`.
    static var compact: String {
        current.replacingOccurrences(of: ":", with: "")
    }

    // MARK: - Private

    private static func generate() -> String {
        let seed: String = {
            #if canImport(UIKit)
            if let vendorID = UIDevice.current.identifierForVendor?.uuidString {
                return vendorID
            }
            #endif
            return UUID().uuidString
        }()

        // Hash the seed deterministically: take 5 bytes of UUID hex, prefix with `02`.
        let hex = seed.replacingOccurrences(of: "-", with: "").uppercased()
        let chars = Array(hex)
        guard chars.count >= 10 else {
            // Should never happen — UUID hex is 32 chars. Fallback to random.
            return randomFallback()
        }
        var octets: [String] = ["02"]
        var idx = 0
        while octets.count < 6 && idx + 1 < chars.count {
            octets.append(String(chars[idx]) + String(chars[idx + 1]))
            idx += 2
        }
        return octets.joined(separator: ":")
    }

    private static func randomFallback() -> String {
        var octets = ["02"]
        for _ in 0..<5 {
            let value = UInt8.random(in: 0...255)
            octets.append(String(format: "%02X", value))
        }
        return octets.joined(separator: ":")
    }

    private static func isValid(_ mac: String) -> Bool {
        let pattern = #"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$"#
        return mac.range(of: pattern, options: .regularExpression) != nil
    }
}
