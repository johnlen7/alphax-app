<?php
/**
 * GET  /api/reseller/subresellers.php  — list sub-resellers
 * POST /api/reseller/subresellers.php  — create a sub-reseller
 */

require __DIR__ . '/_auth.php';

$method = $_SERVER['REQUEST_METHOD'];

// -------------------------------------------------------------------------
// GET — List sub-resellers
// -------------------------------------------------------------------------
if ($method === 'GET') {
    $panelDb = reseller_panel_db();

    if ($reseller['admin'] == 1) {
        $stmt = $panelDb->prepare(
            'SELECT id, NAME, USERNAME, store_type, mac_amount
               FROM USERS
              WHERE ADMIN = 0 AND parent_user_id IS NOT NULL
              ORDER BY id ASC'
        );
    } else {
        $stmt = $panelDb->prepare(
            'SELECT id, NAME, USERNAME, store_type, mac_amount
               FROM USERS
              WHERE parent_user_id = ? AND ADMIN = 0
              ORDER BY id ASC'
        );
        $stmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
    }

    $result = $stmt->execute();
    $rows   = [];
    while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
        $rows[] = [
            'id'         => (int) $row['id'],
            'name'       => $row['NAME']       ?? '',
            'username'   => $row['USERNAME']   ?? '',
            'store_type' => $row['store_type'] ?? null,
            'mac_amount' => (int) ($row['mac_amount'] ?? 0),
        ];
    }

    http_response_code(200);
    echo json_encode(['data' => $rows], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// POST — Create sub-reseller
// -------------------------------------------------------------------------
if ($method === 'POST') {
    // Only store_type == 1 (master reseller) or admin can create sub-resellers
    if ($reseller['admin'] != 1 && (int) $reseller['store_type'] !== 1) {
        reseller_json_error(403, 'forbidden', 'Only master resellers (store_type=1) or admins can create sub-resellers');
    }

    $body = json_decode(file_get_contents('php://input'), true);
    if (!is_array($body)) {
        reseller_json_error(400, 'invalid_json', 'Request body must be valid JSON');
    }

    $name       = trim((string) ($body['name']       ?? ''));
    $username   = trim((string) ($body['username']   ?? ''));
    $password   = trim((string) ($body['password']   ?? ''));
    $macAmount  = isset($body['mac_amount']) ? max(1, (int) $body['mac_amount']) : 10;

    if ($name === '') {
        reseller_json_error(400, 'missing_field', 'Field "name" is required');
    }
    if ($username === '') {
        reseller_json_error(400, 'missing_field', 'Field "username" is required');
    }
    if ($password === '') {
        reseller_json_error(400, 'missing_field', 'Field "password" is required');
    }

    $panelDb = reseller_panel_db();

    // Check username uniqueness
    $checkStmt = $panelDb->prepare('SELECT id FROM USERS WHERE USERNAME = ? LIMIT 1');
    $checkStmt->bindValue(1, $username, SQLITE3_TEXT);
    $checkRow = $checkStmt->execute()->fetchArray(SQLITE3_ASSOC);
    if ($checkRow) {
        reseller_json_error(409, 'username_taken', 'Username "' . $username . '" is already in use');
    }

    // Hash password (MD5 matches existing panel convention; use as-is if panel stores plain)
    // Store the password as provided — the panel convention determines hashing.
    $insStmt = $panelDb->prepare(
        'INSERT INTO USERS (NAME, USERNAME, PASSWORD, ADMIN, store_type, mac_amount, parent_user_id)
         VALUES (?, ?, ?, 0, 2, ?, ?)'
    );
    $insStmt->bindValue(1, $name,              SQLITE3_TEXT);
    $insStmt->bindValue(2, $username,          SQLITE3_TEXT);
    $insStmt->bindValue(3, $password,          SQLITE3_TEXT);
    $insStmt->bindValue(4, $macAmount,         SQLITE3_INTEGER);
    $insStmt->bindValue(5, $reseller['id'],    SQLITE3_INTEGER);

    if (!$insStmt->execute()) {
        reseller_json_error(500, 'db_error', 'Failed to create sub-reseller');
    }

    $newId = (int) $panelDb->lastInsertRowID();

    http_response_code(201);
    echo json_encode([
        'id'         => $newId,
        'name'       => $name,
        'username'   => $username,
        'store_type' => 2,
        'mac_amount' => $macAmount,
    ], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// Any other method
// -------------------------------------------------------------------------
reseller_json_error(405, 'method_not_allowed', 'Only GET and POST are accepted');
