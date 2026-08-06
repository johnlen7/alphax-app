<?php
/**
 * GET    /api/reseller/activations_item.php?id=123  — get single activation
 * PATCH  /api/reseller/activations_item.php?id=123  — update activation
 * DELETE /api/reseller/activations_item.php?id=123  — delete activation
 */

require __DIR__ . '/_auth.php';

$method = $_SERVER['REQUEST_METHOD'];

if (!in_array($method, ['GET', 'PATCH', 'DELETE'], true)) {
    reseller_json_error(405, 'method_not_allowed', 'Only GET, PATCH, and DELETE are accepted');
}

// Validate ID parameter
$id = isset($_GET['id']) ? (int) $_GET['id'] : 0;
if ($id <= 0) {
    reseller_json_error(400, 'missing_id', 'Query parameter "id" is required and must be a positive integer');
}

$mainDb = reseller_main_db();

// -------------------------------------------------------------------------
// GET — Fetch single activation
// -------------------------------------------------------------------------
if ($method === 'GET') {
    if ($reseller['admin'] == 1) {
        $stmt = $mainDb->prepare('SELECT * FROM ibo WHERE id = ?');
        $stmt->bindValue(1, $id, SQLITE3_INTEGER);
    } else {
        $stmt = $mainDb->prepare('SELECT * FROM ibo WHERE id = ? AND id_user = ?');
        $stmt->bindValue(1, $id,              SQLITE3_INTEGER);
        $stmt->bindValue(2, $reseller['id'],  SQLITE3_INTEGER);
    }

    $row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);
    if (!$row) {
        reseller_json_error(404, 'not_found', 'Activation not found');
    }

    $row['id']      = (int) $row['id'];
    $row['active']  = (int) $row['active'];
    $row['id_user'] = (int) $row['id_user'];

    http_response_code(200);
    echo json_encode($row, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// PATCH — Update activation (partial update)
// -------------------------------------------------------------------------
if ($method === 'PATCH') {
    $body = json_decode(file_get_contents('php://input'), true);
    if (!is_array($body)) {
        reseller_json_error(400, 'invalid_json', 'Request body must be valid JSON');
    }

    $allowedFields = ['expire_date', 'active', 'title', 'password'];
    $setClauses    = [];
    $bindings      = [];

    foreach ($allowedFields as $field) {
        if (!array_key_exists($field, $body)) {
            continue;
        }
        if ($field === 'active') {
            $setClauses[] = 'active = ?';
            $bindings[]   = [(int) $body['active'], SQLITE3_INTEGER];
        } elseif ($field === 'expire_date') {
            $val = trim((string) $body['expire_date']);
            if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $val)) {
                reseller_json_error(400, 'invalid_expire_date', 'expire_date must be in YYYY-MM-DD format');
            }
            $setClauses[] = 'expire_date = ?';
            $bindings[]   = [$val, SQLITE3_TEXT];
        } else {
            $val = trim((string) $body[$field]);
            $setClauses[] = $field . ' = ?';
            $bindings[]   = [$val, SQLITE3_TEXT];
        }
    }

    if (empty($setClauses)) {
        reseller_json_error(400, 'no_fields', 'No updatable fields provided (expire_date, active, title, password)');
    }

    // Build and execute UPDATE
    $setStr = implode(', ', $setClauses);

    if ($reseller['admin'] == 1) {
        $sql = "UPDATE ibo SET {$setStr} WHERE id = ?";
    } else {
        $sql = "UPDATE ibo SET {$setStr} WHERE id = ? AND id_user = ?";
    }

    $stmt = $mainDb->prepare($sql);
    $bIdx = 1;
    foreach ($bindings as $b) {
        $stmt->bindValue($bIdx++, $b[0], $b[1]);
    }
    $stmt->bindValue($bIdx++, $id, SQLITE3_INTEGER);
    if ($reseller['admin'] != 1) {
        $stmt->bindValue($bIdx, $reseller['id'], SQLITE3_INTEGER);
    }
    $stmt->execute();

    // Verify the row exists and was updated (check changes)
    if ($mainDb->changes() === 0) {
        reseller_json_error(404, 'not_found', 'Activation not found or not owned by this reseller');
    }

    // Return updated row
    $selStmt = $mainDb->prepare('SELECT * FROM ibo WHERE id = ?');
    $selStmt->bindValue(1, $id, SQLITE3_INTEGER);
    $updatedRow = $selStmt->execute()->fetchArray(SQLITE3_ASSOC);

    $updatedRow['id']      = (int) $updatedRow['id'];
    $updatedRow['active']  = (int) $updatedRow['active'];
    $updatedRow['id_user'] = (int) $updatedRow['id_user'];

    http_response_code(200);
    echo json_encode($updatedRow, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// DELETE — Remove activation
// -------------------------------------------------------------------------
if ($method === 'DELETE') {
    if ($reseller['admin'] == 1) {
        $stmt = $mainDb->prepare('DELETE FROM ibo WHERE id = ?');
        $stmt->bindValue(1, $id, SQLITE3_INTEGER);
    } else {
        $stmt = $mainDb->prepare('DELETE FROM ibo WHERE id = ? AND id_user = ?');
        $stmt->bindValue(1, $id,             SQLITE3_INTEGER);
        $stmt->bindValue(2, $reseller['id'], SQLITE3_INTEGER);
    }

    $stmt->execute();

    if ($mainDb->changes() === 0) {
        reseller_json_error(404, 'not_found', 'Activation not found or not owned by this reseller');
    }

    http_response_code(204);
    exit;
}
