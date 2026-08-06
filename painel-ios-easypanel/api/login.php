<?php
/**
 * ONBR Player Panel — /api/login
 *
 * Endpoint compativel com o app iOS (ONBRApiClient.swift).
 * Aceita POST JSON com:
 *   - codigo   : codigo do DNS cadastrado OU codigo de ativacao do usuario
 *   - usuario  : username Xtream
 *   - senha    : password Xtream
 *   - device_key (opcional)
 *   - platform  (opcional)
 *   - app_version (opcional)
 *
 * Modos de login:
 *   1) codigo + usuario + senha  -> busca DNS pelo codigo, valida user/pass no DNS
 *   2) usuario + senha (sem codigo ou codigo vazio) -> usa DNS padrao
 *   3) codigo = MAC address  -> busca ativacao por MAC
 *
 * Retorna JSON compativel com ONBRLoginResponse:
 *   { success, token, server: { url, username, password, stream_format }, message, device_key, ... }
 */

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Accept, Authorization');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'message' => 'Method not allowed'], JSON_UNESCAPED_UNICODE);
    exit;
}

// Parse JSON body
$rawBody = file_get_contents('php://input');
$body = json_decode($rawBody, true);

if (!$body || !is_array($body)) {
    http_response_code(400);
    echo json_encode(['success' => false, 'message' => 'JSON invalido'], JSON_UNESCAPED_UNICODE);
    exit;
}

$codigo     = trim((string) ($body['codigo'] ?? ''));
$usuario    = trim((string) ($body['usuario'] ?? ''));
$senha      = trim((string) ($body['senha'] ?? ''));
$deviceKey  = trim((string) ($body['device_key'] ?? ''));
$platform   = trim((string) ($body['platform'] ?? 'ios'));
$appVersion = trim((string) ($body['app_version'] ?? '1.0.0'));

// ------------------------------------------------------------------
// Database setup
// ------------------------------------------------------------------
require_once __DIR__ . '/../includes/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));
require_once __DIR__ . '/../includes/dns_schema.php';

$db = new SQLite3(__DIR__ . '/.ansdb.db');
$db->exec("PRAGMA journal_mode=WAL");
$db->exec("PRAGMA busy_timeout=5000");

// ------------------------------------------------------------------
// Helper: build success response (matches ONBRLoginResponse)
// ------------------------------------------------------------------
function buildSuccessResponse(string $serverUrl, string $username, string $password, string $deviceKey = '', string $streamFormat = 'ts'): array {
    return [
        'success'    => true,
        'token'      => bin2hex(random_bytes(16)),
        'message'    => 'Login realizado com sucesso',
        'device_key' => $deviceKey,
        'expires_in' => 86400 * 365,
        'user'       => [
            'id'       => $username,
            'username' => $username,
            'password' => $password,
            'name'     => null,
            'email'    => null,
        ],
        'server'     => [
            'url'           => rtrim($serverUrl, '/'),
            'username'      => $username,
            'password'      => $password,
            'stream_format' => $streamFormat,
        ],
        'config'     => [
            'allow_offline' => true,
            'use_tmdb'      => true,
        ],
    ];
}

function buildErrorResponse(string $message, int $httpCode = 401): void {
    http_response_code($httpCode);
    echo json_encode([
        'success' => false,
        'message' => $message,
        'token'   => null,
        'server'  => null,
    ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

// ------------------------------------------------------------------
// Normalizar MAC (mesma logica de getappuser.php)
// ------------------------------------------------------------------
function normalizeMac(string $mac): string {
    $clean = preg_replace('/[^A-Za-z0-9]/', '', $mac);
    $hex   = preg_replace('/[^A-Fa-f0-9]/', '', $clean);
    // iOS identifierForVendor is a 32-char hex UUID → format as 8-4-4-4-12.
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
    // Standard MAC — take first 12 hex chars and colon-separate.
    if (strlen($hex) >= 12) {
        return strtoupper(implode(':', str_split(substr($hex, 0, 12), 2)));
    }
    // Too short to be either — pad and return as-is.
    $padded = str_pad($hex, 12, '0');
    return strtoupper(implode(':', str_split($padded, 2)));
}

// ------------------------------------------------------------------
// Detectar se o codigo parece ser um MAC ou UUID iOS
// ------------------------------------------------------------------
function looksLikeMac(string $str): bool {
    $clean = preg_replace('/[^A-Fa-f0-9]/', '', $str);
    return strlen($clean) >= 12;
}

// ------------------------------------------------------------------
// MODO 1: Login por codigo (DNS) + usuario + senha
// ------------------------------------------------------------------
// Buscar servidores DNS
$dnsServers = dns_fetch_servers($db, true);
$defaultServer = null;
$matchedServer = null;

foreach ($dnsServers as $srv) {
    if (!empty($srv['is_default'])) {
        $defaultServer = $srv;
    }
    if ($codigo !== '' && strcasecmp((string) ($srv['codigo'] ?? ''), $codigo) === 0) {
        $matchedServer = $srv;
    }
}

// ------------------------------------------------------------------
// MODO 3: Se parece MAC, buscar ativacao
// ------------------------------------------------------------------
if ($codigo !== '' && looksLikeMac($codigo) && empty($usuario) && empty($senha)) {
    $mac = normalizeMac($codigo);
    $stmt = $db->prepare("SELECT * FROM ibo WHERE mac_address = :mac AND active = 1 AND expire_date >= date('now') LIMIT 1");
    $stmt->bindValue(':mac', $mac, SQLITE3_TEXT);
    $result = $stmt->execute();
    $row = $result->fetchArray(SQLITE3_ASSOC);

    if ($row && !empty($row['username']) && !empty($row['password'])) {
        $serverUrl = !empty($row['dns']) ? $row['dns'] : (!empty($row['url']) ? $row['url'] : '');
        // Se url contem /get.php, extrair apenas o base
        if (preg_match('#^(https?://[^/]+)#i', $serverUrl, $m)) {
            $serverUrl = $m[1];
        }
        echo json_encode(
            buildSuccessResponse($serverUrl, $row['username'], $row['password'], $deviceKey),
            JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
        );
        exit;
    }

    buildErrorResponse('MAC nao encontrado ou expirado');
}

// ------------------------------------------------------------------
// Validacao basica para modos 1 e 2
// ------------------------------------------------------------------
if (empty($usuario)) {
    buildErrorResponse('Campo usuario e obrigatorio', 400);
}
if (empty($senha)) {
    buildErrorResponse('Campo senha e obrigatorio', 400);
}

// ------------------------------------------------------------------
// Determinar servidor DNS a usar
// ------------------------------------------------------------------
// Se o usuario digitou um codigo mas nao bate com nenhum DNS, rejeitar.
// Codigo vazio = modo sem codigo (usa default). Codigo preenchido = deve existir.
if ($codigo !== '' && $matchedServer === null) {
    buildErrorResponse('Código inválido. Verifique e tente novamente.', 401);
}

$targetServer = $matchedServer ?? $defaultServer;

if (!$targetServer) {
    // Fallback: tentar usar o valor de app_dns como server URL
    $appDnsFile = dirname(__DIR__) . '/app_dns';
    if (file_exists($appDnsFile)) {
        $fallbackDns = trim(file_get_contents($appDnsFile));
        if (!empty($fallbackDns)) {
            $targetServer = ['base_url' => dns_normalize_base($fallbackDns)];
        }
    }
}

// ------------------------------------------------------------------
// MODO A: Buscar usuario na tabela ibo (ativacoes do painel)
// ------------------------------------------------------------------
$stmt = $db->prepare("SELECT * FROM ibo WHERE username = :user AND password = :pass AND active = 1 AND expire_date >= date('now') LIMIT 1");
$stmt->bindValue(':user', $usuario, SQLITE3_TEXT);
$stmt->bindValue(':pass', $senha, SQLITE3_TEXT);
$result = $stmt->execute();
$iboRow = $result->fetchArray(SQLITE3_ASSOC);

if ($iboRow) {
    // Usuario encontrado no painel — usar DNS do registro ou DNS matched/default
    $serverUrl = '';
    if (!empty($iboRow['dns'])) {
        $serverUrl = dns_normalize_base($iboRow['dns']);
    } elseif (!empty($iboRow['url'])) {
        if (preg_match('#^(https?://[^/]+)#i', $iboRow['url'], $m)) {
            $serverUrl = $m[1];
        }
    }
    if (empty($serverUrl) && $targetServer) {
        $serverUrl = $targetServer['base_url'] ?? '';
    }

    echo json_encode(
        buildSuccessResponse($serverUrl, $iboRow['username'], $iboRow['password'], $deviceKey),
        JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
    );
    exit;
}

// ------------------------------------------------------------------
// MODO B: Validar credenciais diretamente no servidor Xtream
// ------------------------------------------------------------------
if ($targetServer && !empty($targetServer['base_url'])) {
    $baseUrl = rtrim($targetServer['base_url'], '/');
    $checkUrl = $baseUrl . '/player_api.php?username=' . rawurlencode($usuario) . '&password=' . rawurlencode($senha);

    $ch = curl_init($checkUrl);
    curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
    curl_setopt($ch, CURLOPT_TIMEOUT, 15);
    curl_setopt($ch, CURLOPT_CONNECTTIMEOUT, 10);
    curl_setopt($ch, CURLOPT_FOLLOWLOCATION, true);
    curl_setopt($ch, CURLOPT_SSL_VERIFYPEER, false);
    curl_setopt($ch, CURLOPT_USERAGENT, 'ONBRPlayer/' . $appVersion . ' (' . $platform . ')');
    $responseBody = curl_exec($ch);
    $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($httpCode >= 200 && $httpCode < 300 && $responseBody) {
        $xtreamData = json_decode($responseBody, true);

        // Xtream retorna user_info.auth = 1 quando valido
        if ($xtreamData && isset($xtreamData['user_info'])) {
            $authOk = (int) ($xtreamData['user_info']['auth'] ?? 0);
            if ($authOk === 1) {
                // Registrar no painel para cache futuro
                $expDate = date('Y-m-d', strtotime('+365 days'));
                if (!empty($xtreamData['user_info']['exp_date']) && $xtreamData['user_info']['exp_date'] !== '') {
                    $ts = (int) $xtreamData['user_info']['exp_date'];
                    if ($ts > 0) {
                        $expDate = date('Y-m-d', $ts);
                    }
                }

                $insertStmt = $db->prepare("INSERT INTO ibo (mac_address, username, password, expire_date, dns, url, title, type, active, id_user)
                    VALUES (:mac, :user, :pass, :exp, :dns, :url, :title, 1, 1, 1)");
                $insertStmt->bindValue(':mac', !empty($deviceKey) ? normalizeMac($deviceKey) : 'IOS-' . strtoupper(substr(md5($usuario . $senha), 0, 12)), SQLITE3_TEXT);
                $insertStmt->bindValue(':user', $usuario, SQLITE3_TEXT);
                $insertStmt->bindValue(':pass', $senha, SQLITE3_TEXT);
                $insertStmt->bindValue(':exp', $expDate, SQLITE3_TEXT);
                $insertStmt->bindValue(':dns', $baseUrl, SQLITE3_TEXT);
                $insertStmt->bindValue(':url', $baseUrl, SQLITE3_TEXT);
                $insertStmt->bindValue(':title', 'iOS Login - ' . $usuario, SQLITE3_TEXT);
                @$insertStmt->execute();

                // Detectar formatos suportados
                $formats = $xtreamData['user_info']['allowed_output_formats'] ?? ['ts'];
                $streamFormat = 'ts';
                if (is_array($formats)) {
                    if (in_array('m3u8', $formats)) {
                        $streamFormat = 'm3u8';
                    } elseif (in_array('ts', $formats)) {
                        $streamFormat = 'ts';
                    }
                }

                echo json_encode(
                    buildSuccessResponse($baseUrl, $usuario, $senha, $deviceKey, $streamFormat),
                    JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
                );
                exit;
            }
        }
    }

    buildErrorResponse('Usuario ou senha invalidos');
}

// ------------------------------------------------------------------
// Nenhum DNS configurado
// ------------------------------------------------------------------
buildErrorResponse('Nenhum servidor DNS configurado. Configure um servidor no painel.', 503);
