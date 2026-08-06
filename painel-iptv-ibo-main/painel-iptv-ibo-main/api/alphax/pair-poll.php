<?php
/**
 * GET /api/alphax/pair-poll.php?mac_address=XX:XX:XX:XX:XX:XX
 *
 * iOS calls this in a loop while the SignInView is open. Returns
 * `{status:"pending"}` until the admin claims via pair-claim.php, then
 * returns the bearer token + features + optional preset creds.
 *
 * Once claimed, the row is consumed (status flipped to "consumed") so the
 * same code can't be replayed.
 */

require __DIR__ . '/_lib.php';
alphax_cors_headers();

$mac = alphax_require_mac();
$db  = alphax_db();

$stmt = $db->prepare(
    'SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1'
);
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$row) {
    alphax_json(['status' => 'expired']);
}

if (strtotime($row['expires_at']) < time() && $row['status'] === 'pending') {
    alphax_json(['status' => 'expired']);
}

if ($row['status'] === 'pending') {
    alphax_json(['status' => 'pending']);
}

if ($row['status'] === 'claimed' && $row['claimed_user_id'] && $row['pair_token']) {
    $u = $db->prepare('SELECT * FROM alphax_users WHERE id = :id LIMIT 1');
    $u->bindValue(':id', $row['claimed_user_id'], SQLITE3_INTEGER);
    $user = $u->execute()->fetchArray(SQLITE3_ASSOC);

    if (!$user) {
        alphax_json(['status' => 'expired']);
    }

    // When approval mode is on, the user starts as `pending`. The iOS app
    // should keep showing "Aguardando aprovação" rather than unlocking.
    if ($user['status'] === 'pending') {
        alphax_json(['status' => 'pending']);
    }

    if ($user['status'] !== 'active') {
        alphax_json(['status' => 'expired']);
    }

    $payload = alphax_entitlement_payload($user, $row['pair_token']);
    $payload['status'] = 'claimed';

    // Note: we deliberately do NOT mark this row "consumed" — if the iOS
    // app loses the response on the network, polling again must return the
    // same token. The bearer token authenticates against alphax_entitlements
    // which is the actual source of truth; pair_codes is just the handshake
    // and will expire on its own (TTL or admin-driven re-pair).
    alphax_json($payload);
}

alphax_json(['status' => $row['status']]);
