<?php
/**
 * ONBR Player Panel - /api/validate-server
 *
 * Validates whether a direct server URL is allowed for app login.
 */

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Accept');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['authorized' => false, 'message' => 'Method not allowed']);
    exit;
}

$rawBody = file_get_contents('php://input');
$body = json_decode($rawBody, true);

if (!$body || !is_array($body)) {
    http_response_code(400);
    echo json_encode(['authorized' => false, 'message' => 'Invalid JSON']);
    exit;
}

$serverUrl = trim((string) ($body['server_url'] ?? ''));
if ($serverUrl === '') {
    echo json_encode(['authorized' => false, 'message' => 'Server URL is required']);
    exit;
}

require_once __DIR__ . '/../includes/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));
require_once __DIR__ . '/../includes/dns_schema.php';

$db = new SQLite3(__DIR__ . '/.ansdb.db');
$db->exec('PRAGMA journal_mode=WAL');
$db->exec('PRAGMA busy_timeout=5000');
$db->exec("CREATE TABLE IF NOT EXISTS panel_settings (
    key VARCHAR(100) PRIMARY KEY NOT NULL,
    value TEXT DEFAULT ''
)");

$mode = 'whitelist';
$stmt = $db->prepare("SELECT value FROM panel_settings WHERE key = 'server_validation_mode' LIMIT 1");
$result = $stmt->execute();
$row = $result ? $result->fetchArray(SQLITE3_ASSOC) : false;
if ($row && !empty($row['value'])) {
    $mode = strtolower(trim((string) $row['value']));
}
if ($mode === 'open') {
    $mode = 'whitelist';
}

$normalizedUrl = dns_normalize_base($serverUrl);
if ($normalizedUrl === '') {
    echo json_encode(['authorized' => false, 'message' => 'Invalid server URL']);
    exit;
}

if ($mode === 'whitelist') {
    $servers = dns_fetch_servers($db, true);
    $found = false;

    foreach ($servers as $srv) {
        $srvBase = dns_normalize_base((string) ($srv['base_url'] ?? ''));
        if ($srvBase !== '' && strcasecmp($srvBase, $normalizedUrl) === 0) {
            $found = true;
            break;
        }
    }

    if ($found) {
        echo json_encode(['authorized' => true, 'message' => null]);
    } else {
        echo json_encode([
            'authorized' => false,
            'message' => 'Servidor nao autorizado. Entre em contato com o suporte.',
        ]);
    }
    exit;
}

if ($mode === 'blacklist') {
    $db->exec("CREATE TABLE IF NOT EXISTS blocked_servers (
        id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
        server_url VARCHAR(255) NOT NULL,
        reason VARCHAR(255) DEFAULT '',
        created_at DATETIME DEFAULT CURRENT_TIMESTAMP
    )");

    $stmt = $db->prepare("SELECT id FROM blocked_servers
        WHERE :url LIKE '%' || server_url || '%'
           OR server_url LIKE '%' || :url2 || '%'
        LIMIT 1");
    $stmt->bindValue(':url', $normalizedUrl, SQLITE3_TEXT);
    $stmt->bindValue(':url2', $normalizedUrl, SQLITE3_TEXT);
    $blocked = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

    if ($blocked) {
        echo json_encode([
            'authorized' => false,
            'message' => 'Servidor bloqueado. Entre em contato com o suporte.',
        ]);
    } else {
        echo json_encode(['authorized' => true, 'message' => null]);
    }
    exit;
}

echo json_encode([
    'authorized' => false,
    'message' => 'Modo de validacao invalido. Entre em contato com o suporte.',
]);
