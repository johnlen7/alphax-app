<?php
/**
 * Reseller API Authentication Middleware
 *
 *   require __DIR__ . '/_auth.php';
 *
 * After inclusion, the following variables are available to the endpoint:
 *   $reseller      – array with reseller user info (id, name, username, admin,
 *                    store_type, mac_amount, parent_user_id)
 *   $resellerKeyId – int, the reseller_api_keys.id used in this request
 *   $resellerUserId – int, the USERS.id of the reseller
 *
 * Helper functions available globally after inclusion:
 *   reseller_json_error(int, string, string): void
 *   reseller_db(): SQLite3         → .reseller_keys.db
 *   reseller_panel_db(): SQLite3   → .anspanel.db
 *   reseller_main_db(): SQLite3    → .ansdb.db
 */

// ---------------------------------------------------------------------------
// CORS – must be first, before any logic or output
// ---------------------------------------------------------------------------
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, PATCH, DELETE, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, X-API-Key');
header('Content-Type: application/json');
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

// ---------------------------------------------------------------------------
// Helper functions
// ---------------------------------------------------------------------------

/**
 * Emit a JSON error response and terminate.
 */
function reseller_json_error(int $httpCode, string $errorCode, string $message): void
{
    http_response_code($httpCode);
    header('Content-Type: application/json');
    echo json_encode(
        ['error' => $errorCode, 'message' => $message],
        JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE
    );
    exit;
}

/**
 * Singleton connection to the reseller keys database (.reseller_keys.db).
 */
function reseller_db(): SQLite3
{
    static $db = null;
    if ($db === null) {
        $db = new SQLite3(dirname(__FILE__) . '/../.reseller_keys.db');
        $db->exec('PRAGMA foreign_keys = ON;');
        $db->exec('PRAGMA journal_mode = WAL;');
    }
    return $db;
}

/**
 * Singleton connection to the main panel database (.anspanel.db).
 */
function reseller_panel_db(): SQLite3
{
    static $db = null;
    if ($db === null) {
        $db = new SQLite3(dirname(__FILE__) . '/../.anspanel.db');
        $db->exec('PRAGMA foreign_keys = ON;');
        $db->exec('PRAGMA journal_mode = WAL;');
    }
    return $db;
}

/**
 * Singleton connection to the main IPTV database (.ansdb.db).
 * Needed by activation/device endpoints.
 */
function reseller_main_db(): SQLite3
{
    static $db = null;
    if ($db === null) {
        $db = new SQLite3(dirname(__FILE__) . '/../.ansdb.db');
        $db->exec('PRAGMA foreign_keys = ON;');
        $db->exec('PRAGMA journal_mode = WAL;');
    }
    return $db;
}

// ---------------------------------------------------------------------------
// Authentication flow
// ---------------------------------------------------------------------------

// 1. Read X-API-Key header
$rawKey = $_SERVER['HTTP_X_API_KEY'] ?? '';
if ($rawKey === '') {
    reseller_json_error(401, 'missing_api_key', 'X-API-Key header required');
}

// 2. Hash the key
$keyHash = hash('sha256', $rawKey);

// 3. Look up key in reseller_keys DB
$keysDb = reseller_db();
$keyStmt = $keysDb->prepare(
    'SELECT id, user_id, active, revoked_at
       FROM reseller_api_keys
      WHERE key_hash = ?
        AND active = 1
        AND revoked_at IS NULL
      LIMIT 1'
);
$keyStmt->bindValue(1, $keyHash, SQLITE3_TEXT);
$keyRow = $keyStmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$keyRow) {
    reseller_json_error(401, 'invalid_api_key', 'Invalid or revoked API key');
}

// 4. Load the reseller's USERS row from the panel DB
$panelDb = reseller_panel_db();
$userStmt = $panelDb->prepare(
    'SELECT id, NAME, USERNAME, ADMIN, store_type, mac_amount, parent_user_id
       FROM USERS
      WHERE id = ?
      LIMIT 1'
);
$userStmt->bindValue(1, (int) $keyRow['user_id'], SQLITE3_INTEGER);
$userRow = $userStmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$userRow) {
    reseller_json_error(403, 'reseller_not_found', 'API key owner not found');
}

// 5. Update last_used_at on the key
$touchStmt = $keysDb->prepare(
    "UPDATE reseller_api_keys SET last_used_at = datetime('now') WHERE id = ?"
);
$touchStmt->bindValue(1, (int) $keyRow['id'], SQLITE3_INTEGER);
$touchStmt->execute();

// 6. Insert audit row
$requestId = uniqid('req_', true);
$auditStmt = $keysDb->prepare(
    "INSERT INTO reseller_api_audit
        (key_id, endpoint, method, ip, request_id, created_at)
     VALUES (?, ?, ?, ?, ?, datetime('now'))"
);
$auditStmt->bindValue(1, (int) $keyRow['id'], SQLITE3_INTEGER);
$auditStmt->bindValue(2, $_SERVER['REQUEST_URI'] ?? '', SQLITE3_TEXT);
$auditStmt->bindValue(3, $_SERVER['REQUEST_METHOD'] ?? '', SQLITE3_TEXT);
$auditStmt->bindValue(4, $_SERVER['REMOTE_ADDR'] ?? '', SQLITE3_TEXT);
$auditStmt->bindValue(5, $requestId, SQLITE3_TEXT);
$auditStmt->execute();

$auditRowId = (int) $keysDb->lastInsertRowID();

// 7. Register shutdown to record final HTTP status code in the audit row
register_shutdown_function(function () use ($auditRowId): void {
    try {
        $db = reseller_db();
        $stmt = $db->prepare(
            'UPDATE reseller_api_audit SET status_code = ? WHERE id = ?'
        );
        $stmt->bindValue(1, http_response_code(), SQLITE3_INTEGER);
        $stmt->bindValue(2, $auditRowId, SQLITE3_INTEGER);
        $stmt->execute();
    } catch (Throwable $e) {
        // Best-effort; do not disrupt the response
    }
});

// ---------------------------------------------------------------------------
// Expose resolved context to the including endpoint script
// ---------------------------------------------------------------------------

/** @var int Reseller API key row ID (for audit updates) */
$resellerKeyId = (int) $keyRow['id'];

/** @var int Reseller USERS.id */
$resellerUserId = (int) $userRow['id'];

/** @var array Reseller user info */
$reseller = [
    'id'             => (int) $userRow['id'],
    'name'           => $userRow['NAME'] ?? '',
    'username'       => $userRow['USERNAME'] ?? '',
    'admin'          => (int) ($userRow['ADMIN'] ?? 0),
    'store_type'     => $userRow['store_type'] ?? '',
    'mac_amount'     => (int) ($userRow['mac_amount'] ?? 0),
    'parent_user_id' => isset($userRow['parent_user_id']) ? (int) $userRow['parent_user_id'] : null,
];
