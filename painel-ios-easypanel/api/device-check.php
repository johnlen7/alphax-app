<?php
/**
 * Device verification endpoint.
 *
 * POST /api/device-check  { mac_address }
 * Reports whether the given mac/UUID is registered, active and not expired.
 * Used by the "Verificar" button in users.php so the owner can confirm their
 * iOS device is synced with the panel.
 */

session_start();

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

require_once dirname(__DIR__) . '/includes/i18n.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'message' => 'POST required']);
    exit;
}

$input = json_decode(file_get_contents('php://input'), true);
if (!is_array($input)) { $input = $_POST; }

$rawMac = trim((string) ($input['mac_address'] ?? ''));
if ($rawMac === '') {
    http_response_code(400);
    echo json_encode(['success' => false, 'message' => 'mac_address required']);
    exit;
}

// Normalize like users_create.php so lookups match stored values.
function dc_normalize(string $raw): string {
    $clean = preg_replace('/[^A-Za-z0-9]/', '', $raw);
    if (stripos($clean, 'ROKU') === 0) {
        return strtoupper($clean);
    }
    $hex = preg_replace('/[^A-F0-9]/', '', strtoupper($clean));
    if (strlen($hex) === 32) {
        return strtoupper(sprintf(
            '%s-%s-%s-%s-%s',
            substr($hex, 0, 8), substr($hex, 8, 4),
            substr($hex, 12, 4), substr($hex, 16, 4),
            substr($hex, 20, 12)
        ));
    }
    if (strlen($hex) >= 12) {
        return strtoupper(implode(':', str_split(substr($hex, 0, 12), 2)));
    }
    return strtoupper($clean);
}

$mac = dc_normalize($rawMac);

$db = new SQLite3(__DIR__ . '/.ansdb.db');
$db->exec("PRAGMA busy_timeout=5000");

$stmt = $db->prepare("SELECT id, mac_address, active, expire_date FROM ibo WHERE mac_address = :mac LIMIT 1");
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

if (!$row) {
    echo json_encode([
        'success' => false,
        'state'   => 'not_found',
        'mac'     => $mac,
        'message' => t('devices.verify_notfound'),
    ]);
    $db->close();
    exit;
}

$today    = strtotime(date('Y-m-d'));
$expireTs = !empty($row['expire_date']) ? strtotime($row['expire_date']) : false;
$isActive = !empty($row['active']);
$expired  = $expireTs && $expireTs < $today;

if ($expired) {
    echo json_encode([
        'success' => false,
        'state'   => 'expired',
        'mac'     => $row['mac_address'],
        'message' => t('devices.verify_expired', ['date' => date('d/m/Y', $expireTs)]),
    ]);
} elseif (!$isActive) {
    echo json_encode([
        'success' => false,
        'state'   => 'inactive',
        'mac'     => $row['mac_address'],
        'message' => t('devices.verify_inactive'),
    ]);
} else {
    echo json_encode([
        'success' => true,
        'state'   => 'active',
        'mac'     => $row['mac_address'],
        'message' => t('devices.verify_ok'),
    ]);
}

$db->close();
