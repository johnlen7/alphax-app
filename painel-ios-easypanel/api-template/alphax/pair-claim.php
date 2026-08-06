<?php
/**
 * POST /api/alphax/pair-claim.php
 *
 * Body: { "mac_address": "...", "user_id": 42 }
 *
 * Called by the admin page (alphax_pair.php) after the admin selects which
 * AlphaX user account to bind to the pending MAC. Generates the bearer token
 * and creates the entitlement row. The next pair-poll call from the iOS app
 * will return that token plus features.
 *
 * Auth: requires an admin session (same session helpers used by the rest of
 * the panel — `$_SESSION['admin']`).
 */

if (session_status() !== PHP_SESSION_ACTIVE) { session_start(); }
require __DIR__ . '/_lib.php';
alphax_cors_headers();

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    alphax_error('POST required', 405);
}

if (empty($_SESSION['admin'])) {
    alphax_error('admin session required', 401);
}

$body = json_decode(file_get_contents('php://input'), true);
if (!is_array($body)) {
    $body = $_POST;
}

$mac = isset($body['mac_address']) ? strtoupper(trim($body['mac_address'])) : '';
$userId = isset($body['user_id']) ? (int) $body['user_id'] : 0;

if (!preg_match('/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/', $mac)) {
    alphax_error('invalid mac_address');
}
if ($userId <= 0) {
    alphax_error('user_id required');
}

$db = alphax_db();

$pair = $db->prepare('SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1');
$pair->bindValue(':mac', $mac, SQLITE3_TEXT);
$pairRow = $pair->execute()->fetchArray(SQLITE3_ASSOC);

if (!$pairRow) {
    alphax_error('mac not found — ask the user to reopen the Sign In screen', 404);
}
if ($pairRow['status'] === 'expired' || strtotime($pairRow['expires_at']) < time()) {
    alphax_error('pair code expired', 410);
}

$u = $db->prepare('SELECT id, status FROM alphax_users WHERE id = :id LIMIT 1');
$u->bindValue(':id', $userId, SQLITE3_INTEGER);
$user = $u->execute()->fetchArray(SQLITE3_ASSOC);
if (!$user || $user['status'] !== 'active') {
    alphax_error('user not found or suspended', 404);
}

$token = alphax_random_token();

$db->exec('BEGIN TRANSACTION');
try {
    $upd = $db->prepare(
        'UPDATE alphax_pair_codes SET status = "claimed", claimed_user_id = :uid, pair_token = :tok WHERE mac_address = :mac'
    );
    $upd->bindValue(':uid', $userId, SQLITE3_INTEGER);
    $upd->bindValue(':tok', $token, SQLITE3_TEXT);
    $upd->bindValue(':mac', $mac, SQLITE3_TEXT);
    $upd->execute();

    $ent = $db->prepare(
        'INSERT INTO alphax_entitlements (mac_address, user_id, source, pair_token, status)
         VALUES (:mac, :uid, "panel", :tok, "active")
         ON CONFLICT(mac_address, source) DO UPDATE SET
            user_id = :uid,
            pair_token = :tok,
            status = "active",
            updated_at = datetime("now")'
    );
    $ent->bindValue(':mac', $mac, SQLITE3_TEXT);
    $ent->bindValue(':uid', $userId, SQLITE3_INTEGER);
    $ent->bindValue(':tok', $token, SQLITE3_TEXT);
    $ent->execute();

    $db->exec('COMMIT');
} catch (Throwable $e) {
    $db->exec('ROLLBACK');
    alphax_error('database error: ' . $e->getMessage(), 500);
}

alphax_json(['ok' => true, 'mac_address' => $mac, 'user_id' => $userId]);
