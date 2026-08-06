<?php
/**
 * Deprecated legacy endpoint.
 *
 * The previous implementation was obfuscated and unsafe to keep alive on the
 * production panel. Nothing in the current panel references this path, so we
 * fail closed with a clear response.
 */

header('Content-Type: application/json; charset=UTF-8');
http_response_code(410);

echo json_encode([
    'ok' => false,
    'error' => 'endpoint_retired',
], JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
