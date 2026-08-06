<?php
/**
 * POST /api/reseller/credits_purchase.php
 *
 * Records a credit purchase request (no payment processing).
 * Creates/ensures the reseller_credit_requests table in .reseller_keys.db.
 */

require __DIR__ . '/_auth.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    reseller_json_error(405, 'method_not_allowed', 'Only POST is accepted');
}

// Ensure the table exists in the reseller keys DB
$keysDb = reseller_db();
$keysDb->exec(
    'CREATE TABLE IF NOT EXISTS reseller_credit_requests (
        id             INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id        INTEGER NOT NULL,
        amount         INTEGER NOT NULL,
        payment_method TEXT,
        status         TEXT DEFAULT \'pending\',
        created_at     TEXT DEFAULT CURRENT_TIMESTAMP,
        processed_at   TEXT
    )'
);

// Parse request body
$body = json_decode(file_get_contents('php://input'), true);
if (!is_array($body)) {
    reseller_json_error(400, 'invalid_json', 'Request body must be valid JSON');
}

$amount        = isset($body['amount'])         ? (int) $body['amount']                   : 0;
$paymentMethod = isset($body['payment_method']) ? trim((string) $body['payment_method']) : null;

if ($amount <= 0) {
    reseller_json_error(400, 'invalid_amount', 'Field "amount" must be a positive integer');
}

$allowedMethods = ['pix', 'transfer', 'other', null];
if ($paymentMethod !== null && !in_array($paymentMethod, ['pix', 'transfer', 'other'], true)) {
    reseller_json_error(400, 'invalid_payment_method', 'payment_method must be one of: pix, transfer, other');
}

// Insert the request
$insStmt = $keysDb->prepare(
    "INSERT INTO reseller_credit_requests (user_id, amount, payment_method, status, created_at)
     VALUES (?, ?, ?, 'pending', datetime('now'))"
);
$insStmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
$insStmt->bindValue(2, $amount,         SQLITE3_INTEGER);
$insStmt->bindValue(3, $paymentMethod,  $paymentMethod !== null ? SQLITE3_TEXT : SQLITE3_NULL);

if (!$insStmt->execute()) {
    reseller_json_error(500, 'db_error', 'Failed to record credit purchase request');
}

$newId = (int) $keysDb->lastInsertRowID();

// Fetch the inserted row
$selStmt = $keysDb->prepare(
    'SELECT id, user_id, amount, payment_method, status, created_at, processed_at
       FROM reseller_credit_requests
      WHERE id = ?'
);
$selStmt->bindValue(1, $newId, SQLITE3_INTEGER);
$newRow = $selStmt->execute()->fetchArray(SQLITE3_ASSOC);

if ($newRow) {
    $newRow['id']      = (int) $newRow['id'];
    $newRow['user_id'] = (int) $newRow['user_id'];
    $newRow['amount']  = (int) $newRow['amount'];
}

http_response_code(201);
echo json_encode($newRow ?: ['id' => $newId], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
