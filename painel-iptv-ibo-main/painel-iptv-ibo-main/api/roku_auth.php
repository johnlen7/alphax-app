<?php
/**
 * AlphaX Panel - Roku Authentication Endpoint
 *
 * Accepts POST JSON with two authentication modes:
 *   1. Codigo auth (activation code + credentials):
 *      {"auth_type":"codigo","codigo":"ABC123","usuario":"x","senha":"y","mac":"roku_xxx"}
 *   2. MAC auth (pre-activated device only, NO auto-register):
 *      {"auth_type":"mac","mac":"roku_xxx"}
 *
 * Returns JSON compatible with Roku Alpha X app (MainScene.onLoginSuccess format).
 */

require_once __DIR__ . '/../includes/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');

// Handle CORS preflight
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

// Only accept POST
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'message' => 'Method not allowed']);
    exit;
}

// Parse JSON input
$rawInput = file_get_contents('php://input');
$input = json_decode($rawInput, true);

if (!$input || !is_array($input)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'message' => 'Invalid JSON input']);
    exit;
}

// Extract fields
$authType   = isset($input['auth_type']) ? trim($input['auth_type']) : 'mac';
$mac        = isset($input['mac']) ? trim($input['mac']) : '';
$usuario    = isset($input['usuario']) ? trim($input['usuario']) : '';
$senha      = isset($input['senha']) ? trim($input['senha']) : '';
$codigo     = isset($input['codigo']) ? strtoupper(trim($input['codigo'])) : '';
$model      = isset($input['model']) ? trim($input['model']) : 'Roku';
$appVersion = isset($input['app_version']) ? trim($input['app_version']) : '1.0.0';
$platform   = isset($input['platform']) ? trim($input['platform']) : 'roku';

// Validate auth_type
if (!in_array($authType, ['mac', 'codigo', 'login'])) {
    echo json_encode(['success' => false, 'message' => 'Tipo de autenticacao invalido']);
    exit;
}
if ($authType === 'mac' && $mac === '') {
    echo json_encode(['success' => false, 'message' => 'MAC address is required for device auth']);
    exit;
}
if ($authType === 'codigo') {
    if ($codigo === '') {
        echo json_encode(['success' => false, 'message' => 'Codigo de ativacao e obrigatorio']);
        exit;
    }
    if ($usuario === '' || $senha === '') {
        echo json_encode(['success' => false, 'message' => 'Usuario e senha sao obrigatorios com codigo de ativacao']);
        exit;
    }
}
if ($authType === 'login' && ($usuario === '' || $senha === '')) {
    echo json_encode(['success' => false, 'message' => 'Informe usuario e senha']);
    exit;
}

// Format MAC: uppercase, ensure consistent format
$macFormatted = formatMacAddress($mac);

// Open database
$dbPath = __DIR__ . '/.ansdb.db';
if (!file_exists($dbPath)) {
    http_response_code(500);
    echo json_encode(['success' => false, 'message' => 'Database not found']);
    exit;
}

$db = new SQLite3($dbPath);
$db->exec("CREATE TABLE IF NOT EXISTS ibo(
    id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    mac_address VARCHAR(100),
    key VARCHAR(100),
    username VARCHAR(100),
    password VARCHAR(100),
    expire_date VARCHAR(100),
    dns VARCHAR(100),
    epg_url VARCHAR(100),
    title VARCHAR(100),
    url VARCHAR(100),
    type VARCHAR(100),
    id_user INT,
    active INT DEFAULT 1,
    store_type INT,
    playlistpassword VARCHAR(100),
    is_blocked INT DEFAULT 0,
    dns_codigo VARCHAR(50) DEFAULT ''
)");
$db->exec("CREATE TABLE IF NOT EXISTS dns_servers (
    id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    codigo VARCHAR(50) UNIQUE NOT NULL,
    name VARCHAR(100) NOT NULL,
    dns_url VARCHAR(255) NOT NULL,
    dns_port VARCHAR(10) DEFAULT '',
    default_username VARCHAR(100) DEFAULT '',
    default_password VARCHAR(100) DEFAULT '',
    epg_url VARCHAR(255) DEFAULT '',
    max_connections INT DEFAULT 1,
    trial_days INT DEFAULT 365,
    active INT DEFAULT 1,
    is_default INT DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
)");
@$db->exec("ALTER TABLE dns_servers ADD COLUMN is_default INT DEFAULT 0");

// Ensure dns_codigo column exists (for existing databases)
@$db->exec("ALTER TABLE ibo ADD COLUMN dns_codigo VARCHAR(50) DEFAULT ''");

$rows = [];

// ========================================
// AUTH TYPE: CODIGO (activation code)
// ========================================
if ($authType === 'codigo') {
    // Lookup DNS server by codigo
    $stmtDns = $db->prepare("SELECT * FROM dns_servers WHERE codigo = :codigo AND active = 1");
    $stmtDns->bindValue(':codigo', $codigo, SQLITE3_TEXT);
    $dnsResult = $stmtDns->execute();
    $dnsServer = $dnsResult->fetchArray(SQLITE3_ASSOC);

    if (!$dnsServer) {
        echo json_encode(['success' => false, 'message' => 'Codigo de ativacao invalido ou servidor inativo']);
        $db->close();
        exit;
    }

    // Build server URL from dns_servers record
    $serverUrl = rtrim($dnsServer['dns_url'], '/');
    if (!empty($dnsServer['dns_port'])) {
        // Only append port if not already in URL
        $parsedDns = parse_url($serverUrl);
        if (!isset($parsedDns['port'])) {
            $serverUrl .= ':' . $dnsServer['dns_port'];
        }
    }

    $dnsEpg = $dnsServer['epg_url'];
    $dnsTrialDays = intval($dnsServer['trial_days']);
    $dnsMaxConn = intval($dnsServer['max_connections']);

    // usuario+senha are required and always used as Xtream credentials
    $dnsUsername = $usuario;
    $dnsPassword = $senha;

    // Find or create device by MAC
    $deviceRow = null;
    if ($mac !== '') {
        $stmtDev = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
        $stmtDev->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
        $devResult = $stmtDev->execute();
        $deviceRow = $devResult->fetchArray(SQLITE3_ASSOC);
    }

    if (!$deviceRow && $mac !== '') {
        // Auto-register new device linked to this DNS server
        $trialExpire = date('Y-m-d', strtotime('+' . $dnsTrialDays . ' days'));
        $stmtIns = $db->prepare("INSERT INTO ibo (mac_address, username, password, expire_date, dns, epg_url, title, type, active, dns_codigo) VALUES (:mac, :user, :pass, :expire, :dns, :epg, :title, 1, 1, :dns_codigo)");
        $stmtIns->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
        $stmtIns->bindValue(':user', $dnsUsername, SQLITE3_TEXT);
        $stmtIns->bindValue(':pass', $dnsPassword, SQLITE3_TEXT);
        $stmtIns->bindValue(':expire', $trialExpire, SQLITE3_TEXT);
        $stmtIns->bindValue(':dns', $serverUrl, SQLITE3_TEXT);
        $stmtIns->bindValue(':epg', $dnsEpg, SQLITE3_TEXT);
        $stmtIns->bindValue(':title', 'Roku - ' . $dnsServer['name'], SQLITE3_TEXT);
        $stmtIns->bindValue(':dns_codigo', $codigo, SQLITE3_TEXT);
        $stmtIns->execute();

        // Re-fetch
        $stmtDev2 = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
        $stmtDev2->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
        $devResult2 = $stmtDev2->execute();
        $deviceRow = $devResult2->fetchArray(SQLITE3_ASSOC);
    } else if ($deviceRow) {
        // Update existing device: link to this DNS server and update credentials
        $stmtUpd = $db->prepare("UPDATE ibo SET dns = :dns, epg_url = :epg, dns_codigo = :dns_codigo, username = :user, password = :pass WHERE id = :id");
        $stmtUpd->bindValue(':dns', $serverUrl, SQLITE3_TEXT);
        $stmtUpd->bindValue(':epg', $dnsEpg, SQLITE3_TEXT);
        $stmtUpd->bindValue(':dns_codigo', $codigo, SQLITE3_TEXT);
        $stmtUpd->bindValue(':user', $dnsUsername, SQLITE3_TEXT);
        $stmtUpd->bindValue(':pass', $dnsPassword, SQLITE3_TEXT);
        $stmtUpd->bindValue(':id', $deviceRow['id'], SQLITE3_INTEGER);
        $stmtUpd->execute();

        // Re-fetch updated row
        $stmtDev3 = $db->prepare("SELECT * FROM ibo WHERE id = :id");
        $stmtDev3->bindValue(':id', $deviceRow['id'], SQLITE3_INTEGER);
        $devResult3 = $stmtDev3->execute();
        $deviceRow = $devResult3->fetchArray(SQLITE3_ASSOC);
    }

    if (!$deviceRow) {
        echo json_encode(['success' => false, 'message' => 'Erro ao registrar dispositivo']);
        $db->close();
        exit;
    }

    // Validate device status
    if (!empty($deviceRow['is_blocked']) && $deviceRow['is_blocked'] == '1') {
        echo json_encode(['success' => false, 'message' => 'Dispositivo bloqueado. Contate o administrador.']);
        $db->close();
        exit;
    }
    $today = date('Y-m-d');
    $expDate = isset($deviceRow['expire_date']) ? $deviceRow['expire_date'] : '';
    if ($expDate !== '' && $expDate < $today) {
        echo json_encode(['success' => false, 'message' => 'Assinatura expirada. Contate o administrador.']);
        $db->close();
        exit;
    }

    // Build response
    $sessionToken = 'panel_roku_' . md5($macFormatted . time() . rand(100000, 999999));
    $finalUsername = !empty($deviceRow['username']) ? $deviceRow['username'] : $dnsUsername;
    $finalPassword = !empty($deviceRow['password']) ? $deviceRow['password'] : $dnsPassword;

    $playlistUrl = $serverUrl . '/get.php?username=' . urlencode($finalUsername) . '&password=' . urlencode($finalPassword) . '&type=m3u_plus&output=m3u8';

    $response = [
        'success' => true,
        'token'   => $sessionToken,
        'message' => 'Login realizado com sucesso via codigo ' . $codigo,
        'user'    => [
            'username'        => $finalUsername,
            'password'        => $finalPassword,
            'status'          => 'Active',
            'exp_date'        => $expDate,
            'is_trial'        => '0',
            'active_cons'     => '1',
            'max_connections'  => strval($dnsMaxConn),
            'created_at'      => date('Y-m-d H:i:s')
        ],
        'server'  => [
            'url'           => $serverUrl,
            'username'      => $finalUsername,
            'password'      => $finalPassword,
            'stream_format' => 'm3u8'
        ],
        'resolved_url'     => $serverUrl,
        'playlist_url'     => $playlistUrl,
        'xtream_server'    => $serverUrl,
        'xtream_username'  => $finalUsername,
        'xtream_password'  => $finalPassword,
        'stream_format'    => 'm3u8',
        'device_key'  => isset($deviceRow['key']) ? $deviceRow['key'] : '',
        'panel_info'  => [
            'title'           => isset($deviceRow['title']) ? $deviceRow['title'] : '',
            'has_credentials' => (!empty($serverUrl) && !empty($finalUsername) && !empty($finalPassword)),
            'mac_address'     => $macFormatted,
            'platform'        => $platform,
            'dns_codigo'      => $codigo,
            'dns_server_name' => $dnsServer['name'],
            'is_default_dns'  => false
        ]
    ];

    echo json_encode($response, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    $db->close();
    exit;
}

// ========================================
// AUTH TYPE: LOGIN (usuario+senha, usa DNS padrao)
// ========================================
if ($authType === 'login') {
    // Busca DNS padrao (is_default=1) ou o primeiro DNS ativo cadastrado
    $stmtDns = $db->query("SELECT * FROM dns_servers WHERE active = 1 ORDER BY is_default DESC, id ASC LIMIT 1");
    $dnsServer = $stmtDns->fetchArray(SQLITE3_ASSOC);

    if (!$dnsServer) {
        echo json_encode(['success' => false, 'message' => 'Nenhum servidor DNS configurado. Contate o administrador.']);
        $db->close();
        exit;
    }

    // Monta URL do servidor
    $serverUrl = rtrim($dnsServer['dns_url'], '/');
    if (!empty($dnsServer['dns_port'])) {
        $parsedDns = parse_url($serverUrl);
        if (!isset($parsedDns['port'])) {
            $serverUrl .= ':' . $dnsServer['dns_port'];
        }
    }

    $dnsEpg      = $dnsServer['epg_url'];
    $dnsTrialDays = intval($dnsServer['trial_days']);
    $dnsMaxConn  = intval($dnsServer['max_connections']);

    // Busca ou cria dispositivo pelo MAC
    $deviceRow = null;
    if ($mac !== '') {
        $stmtDev = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
        $stmtDev->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
        $deviceRow = $stmtDev->execute()->fetchArray(SQLITE3_ASSOC);
    }

    if (!$deviceRow && $mac !== '') {
        $trialExpire = date('Y-m-d', strtotime('+' . $dnsTrialDays . ' days'));
        $stmtIns = $db->prepare("INSERT INTO ibo (mac_address, username, password, expire_date, dns, epg_url, title, type, active, dns_codigo) VALUES (:mac, :user, :pass, :expire, :dns, :epg, :title, 1, 1, :dns_codigo)");
        $stmtIns->bindValue(':mac',       $macFormatted,           SQLITE3_TEXT);
        $stmtIns->bindValue(':user',      $usuario,                SQLITE3_TEXT);
        $stmtIns->bindValue(':pass',      $senha,                  SQLITE3_TEXT);
        $stmtIns->bindValue(':expire',    $trialExpire,            SQLITE3_TEXT);
        $stmtIns->bindValue(':dns',       $serverUrl,              SQLITE3_TEXT);
        $stmtIns->bindValue(':epg',       $dnsEpg,                 SQLITE3_TEXT);
        $stmtIns->bindValue(':title',     'Roku - ' . $dnsServer['name'], SQLITE3_TEXT);
        $stmtIns->bindValue(':dns_codigo', $dnsServer['codigo'],   SQLITE3_TEXT);
        $stmtIns->execute();

        $stmtDev2 = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
        $stmtDev2->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
        $deviceRow = $stmtDev2->execute()->fetchArray(SQLITE3_ASSOC);
    } else if ($deviceRow) {
        // Atualiza credenciais e DNS
        $stmtUpd = $db->prepare("UPDATE ibo SET dns = :dns, epg_url = :epg, username = :user, password = :pass, dns_codigo = :dns_codigo WHERE id = :id");
        $stmtUpd->bindValue(':dns',       $serverUrl,             SQLITE3_TEXT);
        $stmtUpd->bindValue(':epg',       $dnsEpg,                SQLITE3_TEXT);
        $stmtUpd->bindValue(':user',      $usuario,               SQLITE3_TEXT);
        $stmtUpd->bindValue(':pass',      $senha,                 SQLITE3_TEXT);
        $stmtUpd->bindValue(':dns_codigo', $dnsServer['codigo'],  SQLITE3_TEXT);
        $stmtUpd->bindValue(':id',        $deviceRow['id'],       SQLITE3_INTEGER);
        $stmtUpd->execute();

        $stmtDev3 = $db->prepare("SELECT * FROM ibo WHERE id = :id");
        $stmtDev3->bindValue(':id', $deviceRow['id'], SQLITE3_INTEGER);
        $deviceRow = $stmtDev3->execute()->fetchArray(SQLITE3_ASSOC);
    }

    if (!$deviceRow) {
        echo json_encode(['success' => false, 'message' => 'Erro ao registrar dispositivo']);
        $db->close();
        exit;
    }

    // Valida bloqueio e vencimento
    if (!empty($deviceRow['is_blocked']) && $deviceRow['is_blocked'] == '1') {
        echo json_encode(['success' => false, 'message' => 'Dispositivo bloqueado. Contate o administrador.']);
        $db->close();
        exit;
    }
    $today   = date('Y-m-d');
    $expDate = isset($deviceRow['expire_date']) ? $deviceRow['expire_date'] : '';
    if ($expDate !== '' && $expDate < $today) {
        echo json_encode(['success' => false, 'message' => 'Assinatura expirada. Contate o administrador.']);
        $db->close();
        exit;
    }

    $sessionToken = 'panel_roku_' . md5($macFormatted . time() . rand(100000, 999999));
    $playlistUrl = $serverUrl . '/get.php?username=' . urlencode($usuario) . '&password=' . urlencode($senha) . '&type=m3u_plus&output=m3u8';

    $response = [
        'success' => true,
        'token'   => $sessionToken,
        'message' => 'Login realizado com sucesso',
        'user'    => [
            'username'        => $usuario,
            'password'        => $senha,
            'status'          => 'Active',
            'exp_date'        => $expDate,
            'is_trial'        => '0',
            'active_cons'     => '1',
            'max_connections' => strval($dnsMaxConn),
            'created_at'      => date('Y-m-d H:i:s')
        ],
        'server'  => [
            'url'           => $serverUrl,
            'username'      => $usuario,
            'password'      => $senha,
            'stream_format' => 'm3u8'
        ],
        'resolved_url'     => $serverUrl,
        'playlist_url'     => $playlistUrl,
        'xtream_server'    => $serverUrl,
        'xtream_username'  => $usuario,
        'xtream_password'  => $senha,
        'stream_format'    => 'm3u8',
        'device_key' => isset($deviceRow['key']) ? $deviceRow['key'] : '',
        'panel_info' => [
            'title'           => isset($deviceRow['title']) ? $deviceRow['title'] : '',
            'has_credentials' => (!empty($serverUrl) && !empty($usuario) && !empty($senha)),
            'mac_address'     => $macFormatted,
            'platform'        => $platform,
            'dns_server_name' => $dnsServer['name'],
            'dns_codigo'      => $dnsServer['codigo'],
            'is_default_dns'  => true
        ]
    ];

    echo json_encode($response, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    $db->close();
    exit;
}

// ========================================
// AUTH TYPE: MAC (pre-activated device only)
// ========================================
// MAC auth: device must have been activated by admin/reseller via panel
// NO auto-registration — unregistered MACs are rejected
$stmt = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 10");
$stmt->bindValue(':mac', $macFormatted, SQLITE3_TEXT);
$result = $stmt->execute();
while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
    $rows[] = $row;
}

if (empty($rows)) {
    echo json_encode(['success' => false, 'message' => 'Dispositivo nao ativado. Solicite ativacao ao administrador ou use codigo + usuario + senha.']);
    $db->close();
    exit;
}

$db->close();

// No rows found
if (empty($rows)) {
    echo json_encode(['success' => false, 'message' => 'Credenciais invalidas ou dispositivo nao encontrado']);
    exit;
}

// Use first valid row
$activeRow = null;
$today = date('Y-m-d');

foreach ($rows as $row) {
    // Check blocked
    if (!empty($row['is_blocked']) && $row['is_blocked'] == '1') {
        echo json_encode(['success' => false, 'message' => 'Dispositivo bloqueado. Contate o administrador.']);
        exit;
    }

    // Check expiration
    $expireDate = isset($row['expire_date']) ? $row['expire_date'] : '';
    if ($expireDate !== '' && $expireDate < $today) {
        continue; // Skip expired, try next
    }

    $activeRow = $row;
    break;
}

if ($activeRow === null) {
    echo json_encode(['success' => false, 'message' => 'Assinatura expirada. Contate o administrador.']);
    exit;
}

// Build Xtream credentials from the row
$dns      = isset($activeRow['dns']) ? trim($activeRow['dns']) : '';
$url      = isset($activeRow['url']) ? trim($activeRow['url']) : '';
$username = isset($activeRow['username']) ? trim($activeRow['username']) : '';
$password = isset($activeRow['password']) ? trim($activeRow['password']) : '';
$expDate  = isset($activeRow['expire_date']) ? $activeRow['expire_date'] : '';
$title    = isset($activeRow['title']) ? $activeRow['title'] : '';

// Determine server URL: prefer dns field, fallback to extracting from url field
$serverUrl = '';
if (!empty($dns)) {
    $serverUrl = $dns;
}

// If url field has a full playlist URL, parse it for missing credentials
if (!empty($url)) {
    $parsed = parse_url($url);
    if ($parsed && isset($parsed['host'])) {
        // Extract base server URL if dns was empty
        if (empty($serverUrl)) {
            $scheme = isset($parsed['scheme']) ? $parsed['scheme'] : 'http';
            $port = isset($parsed['port']) ? ':' . $parsed['port'] : '';
            $serverUrl = $scheme . '://' . $parsed['host'] . $port;
        }
        // Extract username/password from query params if db fields are empty
        if (isset($parsed['query'])) {
            parse_str($parsed['query'], $queryParams);
            if (empty($username) && !empty($queryParams['username'])) {
                $username = $queryParams['username'];
            }
            if (empty($password) && !empty($queryParams['password'])) {
                $password = $queryParams['password'];
            }
        }
    } elseif (empty($serverUrl)) {
        $serverUrl = $url;
    }
}

// If no credentials available yet (new device, admin needs to configure)
$hasCredentials = (!empty($serverUrl) && !empty($username) && !empty($password));

// Generate a session token for the Roku
$sessionToken = 'panel_roku_' . md5($macFormatted . time() . rand(100000, 999999));

// Build playlist URL if credentials are complete
$playlistUrl = '';
if ($hasCredentials) {
    $playlistUrl = $serverUrl . '/get.php?username=' . urlencode($username) . '&password=' . urlencode($password) . '&type=m3u_plus&output=m3u8';
}

// Build response in format compatible with Roku MainScene.onLoginSuccess
$response = [
    'success' => $hasCredentials,
    'token'   => $hasCredentials ? $sessionToken : '',
    'message' => $hasCredentials ? 'Login realizado com sucesso' : 'Dispositivo registrado. Aguardando configuracao pelo administrador.',
    'user'    => [
        'username'        => !empty($username) ? $username : $macFormatted,
        'password'        => $password,
        'status'          => 'Active',
        'exp_date'        => $expDate,
        'is_trial'        => '0',
        'active_cons'     => '1',
        'max_connections'  => '1',
        'created_at'      => date('Y-m-d H:i:s')
    ],
    'server'  => [
        'url'           => $serverUrl,
        'username'      => $username,
        'password'      => $password,
        'stream_format' => 'm3u8'
    ],
    'resolved_url'     => $serverUrl,
    'playlist_url'     => $playlistUrl,
    'xtream_server'    => $serverUrl,
    'xtream_username'  => $username,
    'xtream_password'  => $password,
    'stream_format'    => 'm3u8',
    'device_key'  => isset($activeRow['key']) ? $activeRow['key'] : '',
    'panel_info'  => [
        'title'          => $title,
        'has_credentials' => $hasCredentials,
        'mac_address'    => $macFormatted,
        'platform'       => $platform,
        'dns_codigo'     => isset($activeRow['dns_codigo']) ? $activeRow['dns_codigo'] : ''
    ]
];

echo json_encode($response, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
exit;

// ============================================
// Helper Functions
// ============================================

function formatMacAddress($mac) {
    // Remove any non-alphanumeric characters (including underscore, to match Roku normalizeDeviceToken)
    $clean = preg_replace('/[^A-Za-z0-9]/', '', $mac);

    // Roku device IDs start with "roku_" - keep as-is for matching
    // If it looks like a traditional MAC (12 hex chars), format with colons
    $upper = strtoupper($clean);

    // If it's a roku-style ID, normalize to uppercase
    if (stripos($clean, 'ROKU') === 0) {
        return strtoupper($clean);
    }

    // Traditional MAC formatting
    $hexOnly = preg_replace('/[^A-F0-9]/', '', $upper);
    if (strlen($hexOnly) >= 12) {
        $hexOnly = substr($hexOnly, 0, 12);
        return implode(':', str_split($hexOnly, 2));
    }

    return $upper;
}
