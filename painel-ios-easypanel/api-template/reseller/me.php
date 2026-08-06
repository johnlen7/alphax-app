<?php
/**
 * GET /api/reseller/me.php
 *
 * Returns current reseller profile and quota information.
 */

require __DIR__ . '/_auth.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    reseller_json_error(405, 'method_not_allowed', 'Only GET is accepted');
}

// Count active, non-expired activations for this reseller
$mainDb = reseller_main_db();
$usedStmt = $mainDb->prepare(
    "SELECT COUNT(*) AS cnt FROM ibo WHERE id_user = ? AND active = 1 AND expire_date > date('now')"
);
$usedStmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
$usedResult = $usedStmt->execute()->fetchArray(SQLITE3_ASSOC);
$used = (int) ($usedResult['cnt'] ?? 0);

$total     = (int) $reseller['mac_amount'];
$remaining = max(0, $total - $used);

http_response_code(200);
echo json_encode([
    'id'             => $reseller['id'],
    'name'           => $reseller['name'],
    'username'       => $reseller['username'],
    'store_type'     => $reseller['store_type'],
    'mac_amount'     => $reseller['mac_amount'],
    'parent_user_id' => $reseller['parent_user_id'],
    'quota'          => [
        'total'     => $total,
        'used'      => $used,
        'remaining' => $remaining,
    ],
], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
