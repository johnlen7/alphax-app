<?php
/**
 * GET /api/alphax/entitlement.php?mac_address=XX:XX:XX:XX:XX:XX
 * Authorization: Bearer <pair_token>
 *
 * Re-validates an existing paired session. The iOS app calls this on launch
 * and periodically. Returns the latest features + preset (admin may have
 * updated them) or a non-active status if the user/entitlement was suspended.
 */

require __DIR__ . '/_lib.php';
alphax_cors_headers();

$mac   = alphax_require_mac();
$token = alphax_bearer_token();
if (!$token) {
    alphax_error('Authorization: Bearer <token> required', 401);
}

$db = alphax_db();

$stmt = $db->prepare(
    'SELECT u.* FROM alphax_users u
     JOIN alphax_entitlements e ON e.user_id = u.id
     WHERE e.pair_token = :tok AND e.mac_address = :mac LIMIT 1'
);
$stmt->bindValue(':tok', $token, SQLITE3_TEXT);
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$user = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$user) {
    alphax_json(['status' => 'expired'], 200);
}

if ($user['status'] !== 'active') {
    alphax_json(['status' => $user['status']], 200);
}

if (!empty($user['expires_at']) && strtotime($user['expires_at']) < time()) {
    alphax_json(['status' => 'expired'], 200);
}

alphax_json(alphax_entitlement_payload($user, $token));
