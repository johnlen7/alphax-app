<?php
/**
 * GET  /api/reseller/activations.php  — list activations (paginated, filtered)
 * POST /api/reseller/activations.php  — create a new activation
 */

require __DIR__ . '/_auth.php';
require __DIR__ . '/_platforms.php';

$method = $_SERVER['REQUEST_METHOD'];

// -------------------------------------------------------------------------
// GET — List activations
// -------------------------------------------------------------------------
if ($method === 'GET') {

    $page    = max(1, (int) ($_GET['page']     ?? 1));
    $perPage = min(200, max(1, (int) ($_GET['per_page'] ?? 50)));
    $offset  = ($page - 1) * $perPage;

    $platformFilter = isset($_GET['platform']) ? strtolower(trim($_GET['platform'])) : null;
    $activeFilter   = isset($_GET['active'])   ? (string) $_GET['active']            : null;

    $mainDb = reseller_main_db();

    // Build WHERE clause
    $conditions = [];
    $bindings   = [];

    if ($reseller['admin'] != 1) {
        $conditions[] = 'id_user = ?';
        $bindings[]   = [$reseller['id'], SQLITE3_INTEGER];
    }

    if ($activeFilter !== null) {
        $conditions[] = 'active = ?';
        $bindings[]   = [(int) $activeFilter, SQLITE3_INTEGER];
    }

    if ($platformFilter !== null) {
        if ($platformFilter === 'roku') {
            $conditions[] = "mac_address LIKE 'ROKU%'";
        } elseif ($platformFilter !== '') {
            // For any other platform filter, we cannot filter by column (no type col guaranteed)
            // Return an empty set with a note — or skip the filter. We skip silently.
        }
    }

    $where = $conditions ? ('WHERE ' . implode(' AND ', $conditions)) : '';

    // Count total
    $countSql  = "SELECT COUNT(*) AS cnt FROM ibo {$where}";
    $countStmt = $mainDb->prepare($countSql);
    $bIdx = 1;
    foreach ($bindings as $b) {
        $countStmt->bindValue($bIdx++, $b[0], $b[1]);
    }
    $countRow = $countStmt->execute()->fetchArray(SQLITE3_ASSOC);
    $total    = (int) ($countRow['cnt'] ?? 0);

    // Fetch page
    $dataSql  = "SELECT id, mac_address, username, password, expire_date, dns, epg_url,
                        title, url, type, active, dns_codigo, id_user
                   FROM ibo
                  {$where}
                  ORDER BY id DESC
                  LIMIT ? OFFSET ?";
    $dataStmt = $mainDb->prepare($dataSql);
    $bIdx = 1;
    foreach ($bindings as $b) {
        $dataStmt->bindValue($bIdx++, $b[0], $b[1]);
    }
    $dataStmt->bindValue($bIdx++, $perPage, SQLITE3_INTEGER);
    $dataStmt->bindValue($bIdx,   $offset,  SQLITE3_INTEGER);

    $rows   = [];
    $result = $dataStmt->execute();
    while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
        $mac = $row['mac_address'] ?? '';
        if (stripos($mac, 'ROKU') === 0) {
            $row['platform'] = 'roku';
        } else {
            $row['platform'] = 'other';
        }
        // Cast numeric fields
        $row['id']      = (int) $row['id'];
        $row['active']  = (int) $row['active'];
        $row['id_user'] = (int) $row['id_user'];
        $rows[] = $row;
    }

    http_response_code(200);
    echo json_encode([
        'data'       => $rows,
        'pagination' => [
            'page'     => $page,
            'per_page' => $perPage,
            'total'    => $total,
        ],
    ], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// POST — Create activation
// -------------------------------------------------------------------------
if ($method === 'POST') {

    $body = json_decode(file_get_contents('php://input'), true);
    if (!is_array($body)) {
        reseller_json_error(400, 'invalid_json', 'Request body must be valid JSON');
    }

    // Required fields
    $platform   = trim((string) ($body['platform']    ?? ''));
    $rawMac     = trim((string) ($body['mac_address'] ?? ''));
    $username   = trim((string) ($body['username']    ?? ''));
    $password   = trim((string) ($body['password']    ?? ''));

    if ($platform === '') {
        reseller_json_error(400, 'missing_field', 'Field "platform" is required');
    }
    if ($rawMac === '') {
        reseller_json_error(400, 'missing_field', 'Field "mac_address" is required');
    }
    if ($username === '') {
        reseller_json_error(400, 'missing_field', 'Field "username" is required');
    }
    if ($password === '') {
        reseller_json_error(400, 'missing_field', 'Field "password" is required');
    }

    // Normalize MAC
    $mac = normalize_mac($platform, $rawMac);
    if ($mac === '') {
        reseller_json_error(400, 'invalid_mac_address', 'The provided mac_address is invalid for platform "' . $platform . '"');
    }

    $expireDays = isset($body['expire_days']) ? max(1, (int) $body['expire_days']) : 30;
    $dnsCodigo  = isset($body['dns_codigo'])  ? trim((string) $body['dns_codigo']) : null;
    $title      = isset($body['title'])       ? trim((string) $body['title'])      : ($platform . ' via API');

    $mainDb = reseller_main_db();

    // Check quota
    $usedStmt = $mainDb->prepare(
        "SELECT COUNT(*) AS cnt FROM ibo WHERE id_user = ? AND active = 1 AND expire_date > date('now')"
    );
    $usedStmt->bindValue(1, $reseller['id'], SQLITE3_INTEGER);
    $usedRow = $usedStmt->execute()->fetchArray(SQLITE3_ASSOC);
    $used    = (int) ($usedRow['cnt'] ?? 0);

    if ($used >= $reseller['mac_amount']) {
        reseller_json_error(
            403,
            'quota_exceeded',
            "Limite de MACs atingido ({$used}/{$reseller['mac_amount']})"
        );
    }

    // Check MAC uniqueness
    $dupStmt = $mainDb->prepare('SELECT id FROM ibo WHERE mac_address = ?');
    $dupStmt->bindValue(1, $mac, SQLITE3_TEXT);
    $dupRow  = $dupStmt->execute()->fetchArray(SQLITE3_ASSOC);
    if ($dupRow) {
        reseller_json_error(409, 'mac_already_exists', 'A device with this MAC address already exists');
    }

    // Resolve DNS server if dns_codigo given
    $dnsUrl      = '';
    $epgUrl      = '';
    $dnsPassword = '';
    $dnsUsername = '';

    if ($dnsCodigo !== null && $dnsCodigo !== '') {
        $dnsStmt = $mainDb->prepare(
            'SELECT dns_url, default_username, default_password, epg_url
               FROM dns_servers
              WHERE codigo = ? AND active = 1
              LIMIT 1'
        );
        $dnsStmt->bindValue(1, $dnsCodigo, SQLITE3_TEXT);
        $dnsRow = $dnsStmt->execute()->fetchArray(SQLITE3_ASSOC);
        if ($dnsRow) {
            $dnsUrl      = $dnsRow['dns_url']           ?? '';
            $epgUrl      = $dnsRow['epg_url']           ?? '';
            $dnsUsername = $dnsRow['default_username']  ?? '';
            $dnsPassword = $dnsRow['default_password']  ?? '';
        }
    }

    $expireDate = date('Y-m-d', strtotime("+{$expireDays} days"));
    $key        = bin2hex(random_bytes(8));

    $insStmt = $mainDb->prepare(
        "INSERT INTO ibo (mac_address, key, username, password, expire_date, dns, epg_url, title, url, type, id_user, active, dns_codigo)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'xtream', ?, 1, ?)"
    );
    $insStmt->bindValue(1,  $mac,        SQLITE3_TEXT);
    $insStmt->bindValue(2,  $key,        SQLITE3_TEXT);
    $insStmt->bindValue(3,  $username,   SQLITE3_TEXT);
    $insStmt->bindValue(4,  $password,   SQLITE3_TEXT);
    $insStmt->bindValue(5,  $expireDate, SQLITE3_TEXT);
    $insStmt->bindValue(6,  $dnsUrl,     SQLITE3_TEXT);
    $insStmt->bindValue(7,  $epgUrl,     SQLITE3_TEXT);
    $insStmt->bindValue(8,  $title,      SQLITE3_TEXT);
    $insStmt->bindValue(9,  $dnsUrl,     SQLITE3_TEXT);
    $insStmt->bindValue(10, $reseller['id'], SQLITE3_INTEGER);
    $insStmt->bindValue(11, $dnsCodigo !== null ? $dnsCodigo : '', SQLITE3_TEXT);

    if (!$insStmt->execute()) {
        reseller_json_error(500, 'db_error', 'Failed to insert activation');
    }

    $newId  = (int) $mainDb->lastInsertRowID();

    // Fetch the newly created row
    $selStmt = $mainDb->prepare(
        'SELECT id, mac_address, username, password, expire_date, dns, epg_url, title, url, type, active, dns_codigo, id_user
           FROM ibo WHERE id = ?'
    );
    $selStmt->bindValue(1, $newId, SQLITE3_INTEGER);
    $newRow = $selStmt->execute()->fetchArray(SQLITE3_ASSOC);

    if ($newRow) {
        $newRow['id']      = (int) $newRow['id'];
        $newRow['active']  = (int) $newRow['active'];
        $newRow['id_user'] = (int) $newRow['id_user'];
        $mac = $newRow['mac_address'] ?? '';
        $newRow['platform'] = (stripos($mac, 'ROKU') === 0) ? 'roku' : 'other';
    }

    http_response_code(201);
    echo json_encode($newRow ?: ['id' => $newId], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

// -------------------------------------------------------------------------
// Any other method
// -------------------------------------------------------------------------
reseller_json_error(405, 'method_not_allowed', 'Only GET and POST are accepted');
