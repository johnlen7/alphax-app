<?php
/**
 * Validates Xtream credentials against the upstream server.
 *
 * @param array  $dnsRow  Row from dns_servers (must have 'base_url').
 * @param string $usuario Xtream username.
 * @param string $senha   Xtream password.
 * @return array|false    user_info array on success, false on invalid creds.
 *                        Throws RuntimeException on network/server error.
 */
function alphax_validate_xtream(array $dnsRow, string $usuario, string $senha): array|false
{
    require_once __DIR__ . '/_log.php';

    $baseUrl = rtrim($dnsRow['base_url'] ?? '', '/');
    if (!$baseUrl) {
        alphax_log('xtream_validate_error', ['reason' => 'missing_base_url', 'dns_codigo' => $dnsRow['codigo'] ?? '?']);
        throw new RuntimeException('DNS row missing base_url');
    }

    $url = $baseUrl . '/player_api.php?username=' . rawurlencode($usuario) . '&password=' . rawurlencode($senha);

    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT        => 10,
        CURLOPT_CONNECTTIMEOUT => 8,
        CURLOPT_FOLLOWLOCATION => true,
        CURLOPT_SSL_VERIFYPEER => false,
        CURLOPT_USERAGENT      => 'AlphaXPanel/1.0',
    ]);
    $body     = curl_exec($ch);
    $httpCode = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $curlErr  = curl_error($ch);
    curl_close($ch);

    if ($curlErr || $httpCode === 0) {
        alphax_log('xtream_validate_error', [
            'reason'    => 'network_error',
            'curl_err'  => $curlErr,
            'http_code' => $httpCode,
            'base_url'  => $baseUrl,
            'usuario'   => $usuario,
        ]);
        throw new RuntimeException('Servidor temporariamente indisponível. Tente novamente ou contate seu revendedor.');
    }

    if ($httpCode < 200 || $httpCode >= 300 || !$body) {
        alphax_log('xtream_validate_error', [
            'reason'      => 'bad_http_response',
            'http_code'   => $httpCode,
            'body_prefix' => substr((string)$body, 0, 200),
            'base_url'    => $baseUrl,
            'usuario'     => $usuario,
        ]);
        throw new RuntimeException(
            "O servidor de streaming retornou erro HTTP $httpCode. " .
            "Verifique se a URL do servidor ({$baseUrl}) está correta."
        );
    }

    $data = json_decode($body, true);
    if (!is_array($data) || !isset($data['user_info'])) {
        alphax_log('xtream_validate_error', [
            'reason'      => 'invalid_json_or_no_user_info',
            'http_code'   => $httpCode,
            'body_prefix' => substr((string)$body, 0, 300),
            'base_url'    => $baseUrl,
            'usuario'     => $usuario,
        ]);
        return false;
    }

    if ((int)($data['user_info']['auth'] ?? 0) !== 1) {
        alphax_log('xtream_validate_fail', [
            'reason'   => 'auth_zero',
            'base_url' => $baseUrl,
            'usuario'  => $usuario,
            'auth'     => $data['user_info']['auth'] ?? 'missing',
        ]);
        return false;
    }

    alphax_log('xtream_validate_ok', [
        'base_url' => $baseUrl,
        'usuario'  => $usuario,
        'exp_date' => $data['user_info']['exp_date'] ?? null,
    ]);

    return $data['user_info'];
}
