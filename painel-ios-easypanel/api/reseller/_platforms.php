<?php
/**
 * Platform helpers for the Reseller API.
 *
 * Pure function library — no global state, no output, no side effects.
 * Safe to require multiple times (functions are guarded with function_exists).
 *
 *   require __DIR__ . '/_platforms.php';
 *   $mac   = normalize_mac('roku', $raw);
 *   $check = validate_activation_payload('roku', $body);
 */

// ---------------------------------------------------------------------------
// supported_platforms()
// ---------------------------------------------------------------------------

if (!function_exists('supported_platforms')) {
    /**
     * Returns the list of platform identifiers recognised by this API.
     *
     * @return string[]
     */
    function supported_platforms(): array
    {
        return ['roku', 'ios', 'mac', 'android', 'firestick', 'webos', 'tizen'];
    }
}

// ---------------------------------------------------------------------------
// normalize_mac()
// ---------------------------------------------------------------------------

if (!function_exists('normalize_mac')) {
    /**
     * Normalize a MAC address according to platform conventions.
     *
     * - 'roku'     → ROKU:XX:XX:XX:XX:XX:XX  (6 uppercase hex pairs after ROKU:)
     * - 'ios'      → UUID format XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX when given
     *                32 raw hex chars; colon-MAC → XX:XX:XX:XX:XX:XX uppercase;
     *                already-dashed UUID → keep uppercase.
     * - all others → XX:XX:XX:XX:XX:XX uppercase
     *
     * Returns '' when the MAC is malformed (wrong length after stripping non-hex).
     */
    function normalize_mac(string $platform, string $rawMac): string
    {
        $platform = strtolower($platform);

        // ------------------------------------------------------------------ //
        // Roku
        // ------------------------------------------------------------------ //
        if ($platform === 'roku') {
            // Strip existing ROKU: prefix if present (case-insensitive)
            $work = $rawMac;
            if (stripos($work, 'ROKU:') === 0 || stripos($work, 'ROKU') === 0) {
                // Remove any ROKU prefix (with or without colon)
                $work = preg_replace('/^ROKU:?/i', '', $work);
            }
            // Strip all non-hex characters
            $hex = preg_replace('/[^0-9A-Fa-f]/', '', $work);
            if (strlen($hex) !== 12) {
                return '';
            }
            $hex = strtoupper($hex);
            $pairs = str_split($hex, 2);
            return 'ROKU:' . implode(':', $pairs);
        }

        // ------------------------------------------------------------------ //
        // iOS
        // ------------------------------------------------------------------ //
        if ($platform === 'ios') {
            // Already a dashed UUID (8-4-4-4-12)?
            if (preg_match(
                '/^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$/',
                $rawMac
            )) {
                return strtoupper($rawMac);
            }

            // Colon-separated MAC (e.g. aa:bb:cc:dd:ee:ff)?
            if (preg_match('/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/', $rawMac)) {
                return strtoupper($rawMac);
            }

            // Raw 32-hex string → UUID format
            $hex = preg_replace('/[^0-9A-Fa-f]/', '', $rawMac);
            if (strlen($hex) === 32) {
                $hex = strtoupper($hex);
                return sprintf(
                    '%s-%s-%s-%s-%s',
                    substr($hex, 0, 8),
                    substr($hex, 8, 4),
                    substr($hex, 12, 4),
                    substr($hex, 16, 4),
                    substr($hex, 20, 12)
                );
            }

            // Fallback: try standard 12-hex → colon MAC
            if (strlen($hex) === 12) {
                $hex = strtoupper($hex);
                $pairs = str_split($hex, 2);
                return implode(':', $pairs);
            }

            return '';
        }

        // ------------------------------------------------------------------ //
        // All other platforms: mac, android, firestick, webos, tizen, …
        // ------------------------------------------------------------------ //
        $hex = preg_replace('/[^0-9A-Fa-f]/', '', $rawMac);
        if (strlen($hex) !== 12) {
            return '';
        }
        $hex = strtoupper($hex);
        $pairs = str_split($hex, 2);
        return implode(':', $pairs);
    }
}

// ---------------------------------------------------------------------------
// validate_activation_payload()
// ---------------------------------------------------------------------------

if (!function_exists('validate_activation_payload')) {
    /**
     * Validate a reseller activation request body.
     *
     * Required fields for every platform:
     *   username      (non-empty string)
     *   password      (non-empty string)
     *   mac_address   (non-empty string)
     *
     * Optional with defaults:
     *   expire_days   (positive integer; defaults to 30 when absent)
     *
     * Platform-specific advice (non-blocking):
     *   dns_codigo recommended for 'roku' (results in valid=true, warning in errors[])
     *
     * @param  string $platform  Platform identifier (use supported_platforms())
     * @param  array  $body      Decoded request payload
     * @return array{valid: bool, errors: string[]}
     */
    function validate_activation_payload(string $platform, array $body): array
    {
        $errors = [];
        $platform = strtolower($platform);

        // Required: username
        if (empty($body['username']) || !is_string($body['username'])) {
            $errors[] = 'username is required and must be a non-empty string';
        }

        // Required: password
        if (empty($body['password']) || !is_string($body['password'])) {
            $errors[] = 'password is required and must be a non-empty string';
        }

        // Required: mac_address
        if (empty($body['mac_address']) || !is_string($body['mac_address'])) {
            $errors[] = 'mac_address is required and must be a non-empty string';
        }

        // Optional: expire_days — must be a positive integer when present
        if (isset($body['expire_days'])) {
            $days = $body['expire_days'];
            if (!is_int($days) || $days <= 0) {
                // Accept numeric strings as well for lenient JSON consumers
                if (is_string($days) && ctype_digit($days) && (int) $days > 0) {
                    // Fine — numeric string with positive value
                } else {
                    $errors[] = 'expire_days must be a positive integer';
                }
            }
        }
        // Note: default of 30 days is applied by the endpoint, not here.

        // Hard errors → stop early
        if (!empty($errors)) {
            return ['valid' => false, 'errors' => $errors];
        }

        // Platform-specific advisory warnings (non-blocking)
        if ($platform === 'roku' && empty($body['dns_codigo'])) {
            $errors[] = 'dns_codigo recommended for platform roku';
        }

        return ['valid' => true, 'errors' => $errors];
    }
}
