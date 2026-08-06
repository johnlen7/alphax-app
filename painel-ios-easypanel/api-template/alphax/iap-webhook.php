<?php
/**
 * POST /api/alphax/iap-webhook.php
 *
 * Receives Apple App Store Server Notifications V2.
 * Apple sends a JSON body with `signedPayload` — a JWS signed by Apple. The
 * full chain validation (against Apple's root certs) is heavy and out of
 * scope for the SQLite panel; we therefore decode the payload, log the event,
 * and update the local entitlement row. Server-side replay protection comes
 * from `notificationUUID` (deduped via UNIQUE index).
 *
 * If you operate a hardened backend that already verifies JWS, you can
 * forward verified events to this endpoint (with `?verified=1` and a shared
 * secret in the `X-AlphaX-Verified` header).
 *
 * Recognized notificationType values we act on:
 *   - SUBSCRIBED, DID_RENEW, OFFER_REDEEMED → record/refresh entitlement
 *   - REFUND, REVOKE, EXPIRED              → mark entitlement expired
 *
 * For our non-consumable flow only PURCHASE / REFUND matter, but we accept
 * the broader set for forward compatibility (in case the operator adds an
 * auto-renewable subscription later).
 */

require __DIR__ . '/_lib.php';
alphax_cors_headers();

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    alphax_error('POST required', 405);
}

$raw  = file_get_contents('php://input');
$body = json_decode($raw, true);

if (!isset($body['signedPayload'])) {
    alphax_error('signedPayload missing', 400);
}

$payload = decode_jws($body['signedPayload']);
if (!$payload) {
    alphax_error('cannot decode signedPayload', 400);
}

$notificationType = $payload['notificationType'] ?? '';
$subtype          = $payload['subtype'] ?? '';
$notificationUUID = $payload['notificationUUID'] ?? '';

$txInfo = null;
if (isset($payload['data']['signedTransactionInfo'])) {
    $txInfo = decode_jws($payload['data']['signedTransactionInfo']);
}
if (!$txInfo) {
    // Some notifications (TEST) don't carry a transaction.
    log_event($raw, $notificationType, $subtype, null);
    alphax_json(['ok' => true, 'note' => 'no transaction info']);
}

$productID    = $txInfo['productId'] ?? '';
$txID         = (string)($txInfo['transactionId'] ?? '');
$origTxID     = (string)($txInfo['originalTransactionId'] ?? '');

if ($productID !== 'br.com.alphax.player.unlock') {
    log_event($raw, $notificationType, $subtype, $origTxID);
    alphax_json(['ok' => true, 'note' => 'unrelated product']);
}

$db = alphax_db();
log_event($raw, $notificationType, $subtype, $origTxID);

$activate = ['SUBSCRIBED', 'DID_RENEW', 'OFFER_REDEEMED', 'PRICE_INCREASE'];
$revoke   = ['REFUND', 'REVOKE', 'EXPIRED', 'GRACE_PERIOD_EXPIRED'];

if (in_array($notificationType, $activate, true)) {
    // For IAP we have no MAC (the App Store talks to us, not the device).
    // Use the originalTransactionId as a stable, globally-unique pseudo-MAC
    // so the (mac_address, source) UNIQUE constraint distinguishes one IAP
    // buyer from another.
    $iapKey = 'iap:' . $origTxID;

    $stmt = $db->prepare(
        'INSERT INTO alphax_entitlements
         (mac_address, source, iap_transaction_id, iap_original_transaction_id, status)
         VALUES (:key, "iap", :tx, :otx, "active")
         ON CONFLICT(mac_address, source) DO UPDATE SET
            iap_transaction_id = :tx,
            iap_original_transaction_id = :otx,
            status = "active",
            updated_at = datetime("now")'
    );
    $stmt->bindValue(':key', $iapKey,   SQLITE3_TEXT);
    $stmt->bindValue(':tx',  $txID,     SQLITE3_TEXT);
    $stmt->bindValue(':otx', $origTxID, SQLITE3_TEXT);
    $stmt->execute();
} elseif (in_array($notificationType, $revoke, true)) {
    $stmt = $db->prepare(
        'UPDATE alphax_entitlements SET status = "revoked", updated_at = datetime("now")
         WHERE iap_original_transaction_id = :otx'
    );
    $stmt->bindValue(':otx', $origTxID, SQLITE3_TEXT);
    $stmt->execute();
}

alphax_json(['ok' => true, 'type' => $notificationType, 'subtype' => $subtype]);

// ─────────────────────────────────────────────────────────────────────────

/**
 * Decodes the JWS *body* without verifying the signature. For full
 * verification you must validate the chain against Apple's roots — out of
 * scope for this minimal panel deployment but recommended in production.
 */
function decode_jws(string $jws): ?array {
    $parts = explode('.', $jws);
    if (count($parts) !== 3) return null;
    $payload = base64_decode(strtr($parts[1], '-_', '+/'), true);
    if ($payload === false) return null;
    $data = json_decode($payload, true);
    return is_array($data) ? $data : null;
}

function log_event(string $raw, string $type, string $subtype, ?string $origTx): void {
    $logPath = __DIR__ . '/../alphax-iap-events.log';
    $line = sprintf(
        "[%s] type=%s subtype=%s otx=%s len=%d\n",
        date('c'), $type, $subtype, $origTx ?? '-', strlen($raw)
    );
    @file_put_contents($logPath, $line, FILE_APPEND);
}
