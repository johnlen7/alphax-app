<?php
/**
 * POST /api/alphax/entitlement-recover.php
 *
 * Body: { "mac_address": "XX:XX:XX:XX:XX:XX", "device_key": "ABCDEFGHJKLM" }
 *
 * Allows the iOS app to recover a lost pair token by re-validating the
 * device_key (the secret generated on first install and stored in Keychain).
 * If mac+device_key match an existing claimed entitlement, a new pair_token
 * is issued and the full entitlement payload is returned.
 *
 * This does NOT require the current bearer token — it re-authenticates using
 * the device key, which is equivalent security (device_key is a secret that
 * only the installed app knows).
 */

require __DIR__ . '/_lib.php';
require_once __DIR__ . '/_log.php';
alphax_cors_headers();

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    alphax_error('POST required', 405);
}

$mac = alphax_require_mac();

$body    = json_decode(file_get_contents('php://input'), true) ?: $_POST;
$rawKey  = isset($body['device_key']) ? strtoupper(trim($body['device_key'])) : '';
$key     = preg_replace('/[^A-Z0-9]/', '', $rawKey);

if (strlen($key) < 8 || strlen($key) > 32) {
    alphax_error('device_key required (8-32 alphanumeric characters)', 400);
}

$db = alphax_db();

// Look up the pair code for this MAC
$stmt = $db->prepare('SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1');
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$pairRow = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$pairRow) {
    alphax_log('recover_not_found', ['mac' => $mac]);
    alphax_json(['status' => 'not_found', 'message' => 'Dispositivo não encontrado. Faça uma nova ativação.'], 404);
}

// Validate device_key
if (!hash_equals(strtoupper((string)$pairRow['device_key']), $key)) {
    alphax_log('recover_key_mismatch', ['mac' => $mac]);
    alphax_error('device_key inválido', 401);
}

// Must already be claimed (i.e., previously activated)
if ($pairRow['status'] !== 'claimed') {
    alphax_log('recover_not_claimed', ['mac' => $mac, 'status' => $pairRow['status']]);
    alphax_json(['status' => 'not_activated', 'message' => 'Este dispositivo ainda não foi ativado. Complete a ativação em /activate.php.'], 403);
}

$userId = (int)$pairRow['claimed_user_id'];
$userStmt = $db->prepare('SELECT * FROM alphax_users WHERE id = :id LIMIT 1');
$userStmt->bindValue(':id', $userId, SQLITE3_INTEGER);
$user = $userStmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$user) {
    alphax_log('recover_user_missing', ['mac' => $mac, 'user_id' => $userId]);
    alphax_json(['status' => 'expired', 'message' => 'Conta não encontrada. Contate o suporte.'], 404);
}

if ($user['status'] !== 'active') {
    alphax_json(['status' => $user['status']], 200);
}

if (!empty($user['expires_at']) && strtotime($user['expires_at']) < time()) {
    alphax_json(['status' => 'expired'], 200);
}

// Issue a new pair_token
$newToken = alphax_random_token();

$db->exec('BEGIN IMMEDIATE');
$stmt2 = $db->prepare("UPDATE alphax_pair_codes SET pair_token=:tok WHERE mac_address=:mac");
$stmt2->bindValue(':tok', $newToken, SQLITE3_TEXT);
$stmt2->bindValue(':mac', $mac, SQLITE3_TEXT);
$stmt2->execute();

$stmt3 = $db->prepare(
    "UPDATE alphax_entitlements SET pair_token=:tok, status='active', last_validated_at=datetime('now'), updated_at=datetime('now')
     WHERE mac_address=:mac AND user_id=:uid"
);
$stmt3->bindValue(':tok', $newToken, SQLITE3_TEXT);
$stmt3->bindValue(':mac', $mac, SQLITE3_TEXT);
$stmt3->bindValue(':uid', $userId, SQLITE3_INTEGER);
$stmt3->execute();

$db->exec('COMMIT');

alphax_log('recover_ok', ['mac' => $mac, 'user_id' => $userId]);

$payload = alphax_entitlement_payload($user, $newToken);
$payload['status'] = 'recovered';
alphax_json($payload);
