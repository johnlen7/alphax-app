<?php
/**
 * ONBR Player Panel — /api/login-mac
 *
 * Ativacao por MAC address para o app iOS.
 * O app envia o MAC (identifierForVendor ou device ID) e recebe
 * as credenciais Xtream associadas.
 *
 * POST JSON: { "mac": "AA:BB:CC:DD:EE:FF" }
 *   ou
 * GET ?mac=AA:BB:CC:DD:EE:FF
 *
 * Retorna JSON compativel com ONBRLoginResponse.
 */

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Accept, Authorization');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

require_once __DIR__ . '/../includes/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));
require_once __DIR__ . '/../includes/dns_schema.php';

// ------------------------------------------------------------------
// Parse MAC from request
// ------------------------------------------------------------------
$mac = '';
$deviceKey = '';

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $rawBody = file_get_contents('php://input');
    $body = json_decode($rawBody, true);
    if ($body && is_array($body)) {
        $mac = trim((string) ($body['mac'] ?? $body['mac_address'] ?? $body['device_id'] ?? ''));
        $deviceKey = trim((string) ($body['device_key'] ?? ''));
    }
} else {
    $mac = trim((string) ($_GET['mac'] ?? $_GET['m'] ?? ''));
    $deviceKey = trim((string) ($_GET['device_key'] ?? ''));
}

if (empty($mac)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'message' => 'MAC address obrigatorio'], JSON_UNESCAPED_UNICODE);
    exit;
}

// ------------------------------------------------------------------
// Normalize MAC
// ------------------------------------------------------------------
function normalizeMacAddr(string $mac): string {
    $clean = preg_replace('/[^A-Za-z0-9]/', '', $mac);
    $hex   = preg_replace('/[^A-Fa-f0-9]/', '', $clean);
    if (strlen($hex) === 32) {
        return strtoupper(sprintf(
            '%s-%s-%s-%s-%s',
            substr($hex, 0, 8),
            substr($hex, 8, 4),
            substr($hex, 12, 4),
            substr($hex, 16, 4),
            substr($hex, 20, 12)
        ));
    }
    if (strlen($hex) >= 12) {
        return strtoupper(implode(':', str_split(substr($hex, 0, 12), 2)));
    }
    $padded = str_pad($hex, 12, '0');
    return strtoupper(implode(':', str_split($padded, 2)));
}

$mac = normalizeMacAddr($mac);

// ------------------------------------------------------------------
// Database
// ------------------------------------------------------------------
$db = new SQLite3(__DIR__ . '/.ansdb.db');
$db->exec("PRAGMA journal_mode=WAL");
$db->exec("PRAGMA busy_timeout=5000");

// ------------------------------------------------------------------
// Buscar ativacao pelo MAC
// ------------------------------------------------------------------
$stmt = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
$stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
$result = $stmt->execute();
$row = $result->fetchArray(SQLITE3_ASSOC);

// Se nao encontrou e trial_mode = trial, auto-registrar
if (!$row) {
    $trialMode = trim(@file_get_contents(dirname(__DIR__) . '/trial_mode'));
    if ($trialMode === 'trial') {
        // Tentar auto-registrar via webhook (mesma logica de getappuser.php)
        $appUrl = trim(@file_get_contents(dirname(__DIR__) . '/app_url'));
        $appDns = trim(@file_get_contents(dirname(__DIR__) . '/app_dns'));

        $username = null;
        $password = null;

        if (!empty($appUrl)) {
            $json = json_encode([
                'receiveMessageAppId' => 'com.whatsapp',
                'receiveMessagePattern' => ['*'],
                'senderName' => 'API DE CADASTRO',
                'senderMessage' => 'api_cadastro',
                'messageDateTime' => time(),
                'isMessageFromGroup' => false
            ]);

            $ch = curl_init($appUrl);
            curl_setopt($ch, CURLOPT_POST, true);
            curl_setopt($ch, CURLOPT_POSTFIELDS, $json);
            curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
            curl_setopt($ch, CURLOPT_TIMEOUT, 20);
            curl_setopt($ch, CURLOPT_HTTPHEADER, [
                'Content-Type: application/json',
                'Content-Length: ' . strlen($json),
            ]);
            $resp = json_decode(curl_exec($ch), true);
            curl_close($ch);

            if (isset($resp['username']) && isset($resp['password'])) {
                $username = $resp['username'];
                $password = $resp['password'];
            } elseif (isset($resp['data'][0]['message'])) {
                $parts = explode('|', $resp['data'][0]['message']);
                if (count($parts) >= 2) {
                    $username = $parts[0];
                    $password = $parts[1];
                }
            }
        }

        if (!empty($username) && !empty($password)) {
            $expDate = date('Y-m-d', strtotime('+10 days'));
            $url = rtrim($appDns, '/') . '/get.php?username=' . $username . '&password=' . $password . '&type=m3u_plus&output=ts';

            $ins = $db->prepare("INSERT INTO ibo (mac_address, username, password, expire_date, title, url, dns, type, active)
                VALUES (:mac, :user, :pass, :exp, 'Trial iOS', :url, :dns, 1, 1)");
            $ins->bindValue(':mac', $mac, SQLITE3_TEXT);
            $ins->bindValue(':user', $username, SQLITE3_TEXT);
            $ins->bindValue(':pass', $password, SQLITE3_TEXT);
            $ins->bindValue(':exp', $expDate, SQLITE3_TEXT);
            $ins->bindValue(':url', $url, SQLITE3_TEXT);
            $ins->bindValue(':dns', rtrim($appDns, '/'), SQLITE3_TEXT);
            $ins->execute();

            // Re-fetch
            $stmt2 = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
            $stmt2->bindValue(':mac', $mac, SQLITE3_TEXT);
            $result2 = $stmt2->execute();
            $row = $result2->fetchArray(SQLITE3_ASSOC);
        } else {
            // Criar placeholder
            $expDate = date('Y-m-d', strtotime('+365 days'));
            $ins = $db->prepare("INSERT INTO ibo (mac_address, title, expire_date, type, active)
                VALUES (:mac, 'Pendente Ativacao', :exp, 1, 0)");
            $ins->bindValue(':mac', $mac, SQLITE3_TEXT);
            $ins->bindValue(':exp', $expDate, SQLITE3_TEXT);
            $ins->execute();
        }
    } else {
        // Modo default: criar placeholder inativo
        $expDate = date('Y-m-d', strtotime('+365 days'));
        $ins = $db->prepare("INSERT INTO ibo (mac_address, title, expire_date, type, active)
            VALUES (:mac, 'Pendente Ativacao', :exp, 1, 0)");
        $ins->bindValue(':mac', $mac, SQLITE3_TEXT);
        $ins->bindValue(':exp', $expDate, SQLITE3_TEXT);
        @$ins->execute();
    }
}

// ------------------------------------------------------------------
// Verificar se temos credenciais validas
// ------------------------------------------------------------------
if (!$row) {
    // Re-fetch apos possivel insert
    $stmt3 = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac LIMIT 1");
    $stmt3->bindValue(':mac', $mac, SQLITE3_TEXT);
    $result3 = $stmt3->execute();
    $row = $result3->fetchArray(SQLITE3_ASSOC);
}

if (!$row || empty($row['username']) || empty($row['password'])) {
    echo json_encode([
        'success'      => false,
        'message'      => 'MAC registrado. Aguardando ativacao pelo administrador.',
        'mac_address'  => $mac,
        'mac_registered' => true,
        'server'       => null,
    ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

// Verificar se esta ativo e nao expirado
$isActive = (int) ($row['active'] ?? 1);
$expireDate = $row['expire_date'] ?? '';
$isExpired = (!empty($expireDate) && strtotime($expireDate) < time());

if (!$isActive || $isExpired) {
    echo json_encode([
        'success'      => false,
        'message'      => $isExpired ? 'Assinatura expirada' : 'Conta desativada',
        'mac_address'  => $mac,
        'expire_date'  => $expireDate,
        'server'       => null,
    ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

// ------------------------------------------------------------------
// Montar resposta com credenciais
// ------------------------------------------------------------------
$serverUrl = '';
if (!empty($row['dns'])) {
    $serverUrl = dns_normalize_base($row['dns']);
} elseif (!empty($row['url'])) {
    if (preg_match('#^(https?://[^/]+(?::\d+)?)#i', $row['url'], $m)) {
        $serverUrl = $m[1];
    }
}

echo json_encode([
    'success'      => true,
    'token'        => bin2hex(random_bytes(16)),
    'message'      => 'Login realizado com sucesso',
    'device_key'   => $deviceKey ?: $mac,
    'expires_in'   => 86400 * 365,
    'mac_address'  => $mac,
    'expire_date'  => $row['expire_date'] ?? '',
    'mac_registered' => true,
    'user'         => [
        'id'       => (string) ($row['id'] ?? ''),
        'username' => $row['username'],
        'password' => $row['password'],
        'name'     => $row['title'] ?? null,
        'email'    => null,
    ],
    'server'       => [
        'url'           => $serverUrl,
        'username'      => $row['username'],
        'password'      => $row['password'],
        'stream_format' => 'ts',
    ],
    'config'       => [
        'allow_offline' => true,
        'use_tmdb'      => true,
    ],
], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
