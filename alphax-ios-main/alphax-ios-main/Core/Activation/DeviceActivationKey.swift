// AlphaX — Device activation key.
//
// Random secret generated on first launch, persisted in the Keychain forever
// (same lifecycle as the synthetic MAC). Together, MAC + key are the proof
// that the customer typing into the public activation page actually has
// physical possession of this device — guessing one of them is not enough.
//
// Format: 12 base32-ish characters, displayed as `XXXX-XXXX-XXXX` for easy
// transcription. Alphabet excludes ambiguous characters (0/O, 1/I/L) so a
// human reading the screen and typing on a desktop is unlikely to make a
// transcription error.

import Foundation

enum DeviceActivationKey {
    /// Returns the device's stable activation key, generating it on first call.
    /// Display format: `ABCD-EFGH-JKMN` (uppercase, hyphens between groups).
    static var current: String {
        if let stored = KeychainHelper.load(.deviceActivationKey), isValid(stored) {
            return stored
        }
        let generated = generate()
        KeychainHelper.save(generated, for: .deviceActivationKey)
        return generated
    }

    /// Compact form without hyphens — what we send to the panel API.
    static var compact: String {
        current.replacingOccurrences(of: "-", with: "")
    }

    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    private static let groupSize = 4
    private static let totalChars = 12

    private static func generate() -> String {
        var chars: [Character] = []
        chars.reserveCapacity(totalChars)
        for _ in 0..<totalChars {
            let idx = Int.random(in: 0..<alphabet.count)
            chars.append(alphabet[idx])
        }
        return formatted(String(chars))
    }

    private static func formatted(_ raw: String) -> String {
        let cleaned = raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        var groups: [String] = []
        var current = ""
        for ch in cleaned {
            current.append(ch)
            if current.count == groupSize {
                groups.append(current)
                current = ""
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups.joined(separator: "-")
    }

    private static func isValid(_ key: String) -> Bool {
        let cleaned = key.replacingOccurrences(of: "-", with: "")
        guard cleaned.count == totalChars else { return false }
        let allowed = Set(alphabet)
        return cleaned.allSatisfy { allowed.contains($0) }
    }
}
