<?php
/**
 * GET /api/reseller/health.php
 *
 * Always returns 200 once authenticated. Used for liveness checks.
 */

require __DIR__ . '/_auth.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    reseller_json_error(405, 'method_not_allowed', 'Only GET is accepted');
}

http_response_code(200);
echo json_encode([
    'ok'       => true,
    'ts'       => gmdate('Y-m-d\TH:i:s\Z'),
    'reseller' => $reseller['username'],
], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
