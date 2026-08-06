<?php
/**
 * GET /api/reseller/dns-servers.php
 *
 * Returns the list of active DNS servers (public info).
 */

require __DIR__ . '/_auth.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    reseller_json_error(405, 'method_not_allowed', 'Only GET is accepted');
}

$mainDb = reseller_main_db();

$stmt = $mainDb->prepare(
    'SELECT id, codigo, name, dns_url, dns_port, epg_url, max_connections, trial_days
       FROM dns_servers
      WHERE active = 1
      ORDER BY name ASC'
);

$result = $stmt->execute();
$rows   = [];
while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
    $row['id']              = (int) $row['id'];
    $row['dns_port']        = isset($row['dns_port'])        ? (int) $row['dns_port']        : null;
    $row['max_connections'] = isset($row['max_connections']) ? (int) $row['max_connections'] : null;
    $row['trial_days']      = isset($row['trial_days'])      ? (int) $row['trial_days']      : null;
    $rows[] = $row;
}

http_response_code(200);
echo json_encode(['data' => $rows], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
