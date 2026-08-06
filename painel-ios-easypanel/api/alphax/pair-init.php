<?php
/**
 * POST /api/alphax/pair-init.php
 *
 * Body: { "mac_address": "02:1A:2B:3C:4D:5E", "device_key": "ABCDEFGHJKLM" }
 *
 * Records a pending pairing keyed by MAC. The device_key is the secret the
 * iOS app generates on first launch (also displayed on its Sign In screen);
 * the customer must type it together with the MAC on the public activate.php
 * page for the pairing to be claimed. Idempotent — re-calling refreshes the
 * 10-minute TTL and updates the stored key.
 */

require __DIR__ . '/_lib.php';
require_once __DIR__ . '/_log.php';
alphax_cors_headers();

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    alphax_error('POST required', 405);
}

$mac = alphax_require_mac();

$body = json_decode(file_get_contents('php://input'), true) ?: $_POST;
$key  = isset($body['device_key']) ? strtoupper(trim($body['device_key'])) : '';
$key  = preg_replace('/[^A-Z0-9]/', '', $key);

if (strlen($key) < 8 || strlen($key) > 32) {
    alphax_error('device_key required (8-32 alphanumeric characters)', 400);
}

$db = alphax_db();
$expires = (new DateTime('+10 minutes'))->format('Y-m-d H:i:s');

$existingStmt = $db->prepare(
    'SELECT status, expires_at FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1'
);
$existingStmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$existing = $existingStmt->execute()->fetchArray(SQLITE3_ASSOC);
if ($existing
    && (
        (string) $existing['status'] === 'claimed'
        || ((string) $existing['status'] === 'pending' && strtotime((string) $existing['expires_at']) >= time())
    )
) {
    alphax_log('pair_init_locked', [
        'mac' => $mac,
        'status' => $existing['status'],
        'expires_at' => $existing['expires_at'],
    ]);
    alphax_json([
        'mac_address' => $mac,
        'status'      => $existing['status'],
        'expires_at'  => $existing['expires_at'],
    ]);
}

$stmt = $db->prepare(
    'INSERT INTO alphax_pair_codes (mac_address, device_key, status, expires_at)
     VALUES (:mac, :key, "pending", :exp)
     ON CONFLICT(mac_address) DO UPDATE SET
        device_key = :key,
        status = "pending",
        claimed_user_id = NULL,
        pair_token = NULL,
        created_at = datetime("now"),
        expires_at = :exp'
);
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$stmt->bindValue(':key', $key, SQLITE3_TEXT);
$stmt->bindValue(':exp', $expires, SQLITE3_TEXT);
$stmt->execute();

alphax_log('pair_init', ['mac' => $mac, 'expires_at' => $expires]);

alphax_json([
    'mac_address' => $mac,
    'status'      => 'pending',
    'expires_at'  => $expires,
]);
