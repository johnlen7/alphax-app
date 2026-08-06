<?php
/**
 * Shared helpers for the AlphaX endpoints.
 *
 *   require __DIR__ . '/_lib.php';
 *   $db = alphax_db();
 *   alphax_json(['ok' => true]);
 *
 * Keeps every endpoint short and consistent.
 */

function alphax_db(): SQLite3 {
    static $db = null;
    if ($db === null) {
        $db = new SQLite3(__DIR__ . '/../.alphaxdb.db');
        $db->exec('PRAGMA foreign_keys = ON;');
        $db->exec('PRAGMA journal_mode = WAL;');
    }
    return $db;
}

function alphax_cors_headers(): void {
    header('Content-Type: application/json; charset=UTF-8');
    header('Access-Control-Allow-Origin: *');
    header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
    header('Access-Control-Allow-Headers: Content-Type, Authorization');
    if (($_SERVER['REQUEST_METHOD'] ?? '') === 'OPTIONS') {
        http_response_code(200);
        exit;
    }
}

function alphax_json($data, int $status = 200): void {
    http_response_code($status);
    echo json_encode($data, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

function alphax_error(string $message, int $status = 400): void {
    alphax_json(['error' => $message], $status);
}

/**
 * Reads MAC from POST body, GET query, or JSON. Validates format
 * (XX:XX:XX:XX:XX:XX) and returns it uppercased. Calls alphax_error on bad
 * input — caller never has to handle that case.
 */
function alphax_require_mac(): string {
    $raw = $_GET['mac_address']
        ?? $_POST['mac_address']
        ?? null;
    if ($raw === null) {
        $body = json_decode(file_get_contents('php://input'), true);
        if (is_array($body)) {
            $raw = $body['mac_address'] ?? null;
        }
    }
    if (!$raw || !preg_match('/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/', $raw)) {
        alphax_error('mac_address required (XX:XX:XX:XX:XX:XX)', 400);
    }
    return strtoupper($raw);
}

function alphax_bearer_token(): ?string {
    $header = $_SERVER['HTTP_AUTHORIZATION'] ?? '';
    if (stripos($header, 'Bearer ') === 0) {
        return trim(substr($header, 7));
    }
    return null;
}

function alphax_random_token(int $bytes = 32): string {
    return bin2hex(random_bytes($bytes));
}

/**
 * Returns the user row joined with their entitlement features. Returns null
 * when the user is missing or the entitlement is suspended/expired.
 */
function alphax_user_for_token(string $token): ?array {
    $db = alphax_db();
    $stmt = $db->prepare(
        'SELECT u.* FROM alphax_users u
         JOIN alphax_entitlements e ON e.user_id = u.id
         WHERE e.pair_token = :tok AND e.status = "active" AND u.status = "active"
         LIMIT 1'
    );
    $stmt->bindValue(':tok', $token, SQLITE3_TEXT);
    $row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);
    return $row ?: null;
}

/**
 * Builds the public entitlement payload from a user row. Decodes features_json
 * and assembles the optional preset block.
 */
function alphax_entitlement_payload(array $user, ?string $token = null): array {
    $features = json_decode($user['features_json'] ?? '', true) ?: [
        'allowM3UUpload' => true,
        'allowM3UURL' => true,
        'allowXtreamLogin' => true,
    ];

    $preset = [];
    if (!empty($user['preset_xtream_url'])) {
        $preset['xtreamServerURL'] = $user['preset_xtream_url'];
        $preset['xtreamUsername']  = $user['preset_xtream_user'];
        $preset['xtreamPassword']  = $user['preset_xtream_pass'];
    }
    if (!empty($user['preset_m3u_url'])) {
        $preset['m3uURL'] = $user['preset_m3u_url'];
    }

    return [
        'status' => 'active',
        'features' => $features,
        'preset' => empty($preset) ? null : $preset,
        'userDisplayName' => $user['display_name'] ?? $user['username'] ?? null,
        'expiresAt' => $user['expires_at'] ?? null,
        'token' => $token,
    ];
}
