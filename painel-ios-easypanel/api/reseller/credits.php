<?php
/**
 * GET /api/reseller/credits.php
 *
 * Returns quota usage and total activation count for this reseller.
 */

require __DIR__ . '/_auth.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    reseller_json_error(405, 'method_not_allowed', 'Only GET is accepted');
}

$mainDb = reseller_main_db();

// Active non-expired activations (used quota)
$usedStmt = $mainDb->prepare(
    "SELECT COUNT(*) AS cnt FROM ibo WHERE id_user = ? AND active = 1 AND expire_date > date('now')"
);
$usedStmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
$usedResult = $usedStmt->execute()->fetchArray(SQLITE3_ASSOC);
$used = (int) ($usedResult['cnt'] ?? 0);

// All activations regardless of status
$totalStmt = $mainDb->prepare(
    'SELECT COUNT(*) AS cnt FROM ibo WHERE id_user = ?'
);
$totalStmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
$totalResult = $totalStmt->execute()->fetchArray(SQLITE3_ASSOC);
$activationsTotal = (int) ($totalResult['cnt'] ?? 0);

$quota     = (int) $reseller['mac_amount'];
$remaining = max(0, $quota - $used);

http_response_code(200);
echo json_encode([
    'quota'              => $quota,
    'used'               => $used,
    'remaining'          => $remaining,
    'activations_total'  => $activationsTotal,
], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
