<?php
/**
 * POST /api/alphax/deactivate-device.php
 *
 * Headers: Authorization: Bearer <pair_token>
 * Body:    { "mac_address": "XX:XX:XX:XX:XX:XX" }
 *
 * Revokes the entitlement and expires the pair code for the given MAC.
 * The next entitlement.php call from that device returns {status:"expired"}.
 */

require __DIR__ . '/_lib.php';
alphax_cors_headers();

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    alphax_error('POST required', 405);
}

$token = alphax_bearer_token();
if (!$token) {
    alphax_error('Authorization Bearer token required', 401);
}

$mac = alphax_require_mac();

$db = alphax_db();

// Validate that this token owns the given MAC
$stmt = $db->prepare(
    "SELECT e.id FROM alphax_entitlements e
     WHERE e.pair_token = :tok AND e.mac_address = :mac AND e.status = 'active'
     LIMIT 1"
);
$stmt->bindValue(':tok', $token, SQLITE3_TEXT);
$stmt->bindValue(':mac', $mac,   SQLITE3_TEXT);
$row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$row) {
    alphax_error('Token inválido ou aparelho não encontrado', 404);
}

// Revoke entitlement and expire pair code
$db->exec('BEGIN IMMEDIATE');
try {
    $revoke = $db->prepare(
        "UPDATE alphax_entitlements
         SET status='revoked', updated_at=datetime('now')
         WHERE pair_token=:tok AND mac_address=:mac"
    );
    $revoke->bindValue(':tok', $token, SQLITE3_TEXT);
    $revoke->bindValue(':mac', $mac,   SQLITE3_TEXT);
    $revoke->execute();

    $expire = $db->prepare(
        "UPDATE alphax_pair_codes
         SET status='expired', pair_token=NULL
         WHERE mac_address=:mac"
    );
    $expire->bindValue(':mac', $mac, SQLITE3_TEXT);
    $expire->execute();

    $db->exec('COMMIT');
} catch (Throwable $e) {
    $db->exec('ROLLBACK');
    alphax_error('Erro interno: ' . $e->getMessage(), 500);
}

alphax_json(['ok' => true, 'message' => 'Aparelho desativado']);
