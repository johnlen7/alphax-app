<?php
/**
 * AlphaX activate.php translations.
 *
 * Kept separate from includes/lang/*.php so the canonical panel translations
 * stay untouched. activate.php is a self-contained public page with its own
 * small string table.
 *
 * Public:
 *   ax_t($key)        → translated string for ax_lang()
 *   ax_lang()         → 'pt-BR' | 'en' | 'es' (cookie / GET param / Accept-Lang)
 *   ax_set_lang($x)   → persists choice in a 365-day cookie
 *   ax_lang_links($base)  → array of [code => href] for switcher
 */

if (!function_exists('ax_strings')) {
    function ax_strings(): array {
        return [
            'pt-BR' => [
                'lang.label' => 'Idioma',
                'activate.title' => 'Ativar AlphaX',
                'activate.subtitle' => 'Abra o AlphaX no seu iPhone, toque em <strong>Entrar</strong>, e copie aqui o ID e a chave que aparecem na tela.',
                'activate.mac_label' => 'ID do dispositivo',
                'activate.mac_hint' => 'Aparece em "Entrar" → "Identificador do dispositivo"',
                'activate.key_label' => 'Chave de ativação',
                'activate.key_hint' => 'Aparece logo abaixo do ID',
                'activate.submit' => 'Ativar',
                'activate.error_mac' => 'ID inválido. Use o formato 02:1A:2B:3C:4D:5E exatamente como aparece no app.',
                'activate.error_key' => 'Chave de ativação inválida. Confira no app.',
                'activate.error_not_found' => 'Dispositivo não encontrado. Abra a tela "Entrar" no app primeiro.',
                'activate.error_expired' => 'A solicitação expirou. Volte ao app, feche e reabra a tela "Entrar", e tente de novo.',
                'activate.error_key_mismatch' => 'A chave de ativação não confere. Reveja os caracteres mostrados no app.',
                'activate.already_activated' => 'Esse dispositivo já está ativado. Volte ao app — o desbloqueio aparece em alguns segundos.',
                'activate.success' => 'Dispositivo ativado com sucesso!',
                'activate.pending_approval' => 'Solicitação enviada. Aguardando aprovação do administrador.',

                'step2.title' => 'Configurar lista (opcional)',
                'step2.subtitle' => 'Conecte automaticamente seu app a um servidor ou playlist. Se preferir, pule e configure direto no app.',
                'step2.skip' => 'Pular — vou configurar pelo app',
                'step2.tab_xtream' => 'Servidor',
                'step2.tab_m3u_url' => 'Lista M3U (URL)',
                'step2.tab_m3u_upload' => 'Lista M3U (arquivo)',
                'step2.xtream_url' => 'Domínio / URL do servidor',
                'step2.xtream_user' => 'Usuário',
                'step2.xtream_pass' => 'Senha',
                'step2.m3u_url' => 'URL da lista M3U',
                'step2.m3u_file' => 'Arquivo .m3u ou .m3u8',
                'step2.save' => 'Salvar e abrir o app',
                'step2.saved' => 'Pronto! Volte ao app — ele vai conectar sozinho em alguns segundos.',
                'step2.error_save' => 'Erro ao salvar. Tente novamente.',
                'step2.error_no_data' => 'Preencha pelo menos uma das opções (servidor OU lista M3U).',
                'step2.error_upload' => 'Falha no upload do arquivo.',
            ],
            'en' => [
                'lang.label' => 'Language',
                'activate.title' => 'Activate AlphaX',
                'activate.subtitle' => 'Open AlphaX on your iPhone, tap <strong>Sign In</strong>, and copy the ID and key shown on screen.',
                'activate.mac_label' => 'Device ID',
                'activate.mac_hint' => 'Shown under "Sign In" → "Device identifier"',
                'activate.key_label' => 'Activation key',
                'activate.key_hint' => 'Shown right below the ID',
                'activate.submit' => 'Activate',
                'activate.error_mac' => 'Invalid ID. Use the format 02:1A:2B:3C:4D:5E exactly as shown in the app.',
                'activate.error_key' => 'Invalid activation key. Double-check it in the app.',
                'activate.error_not_found' => 'Device not found. Open the "Sign In" screen in the app first.',
                'activate.error_expired' => 'The request expired. Go back to the app, close and reopen the "Sign In" screen, and try again.',
                'activate.error_key_mismatch' => 'The activation key does not match. Re-check the characters shown in the app.',
                'activate.already_activated' => 'This device is already activated. Go back to the app — unlock appears in a few seconds.',
                'activate.success' => 'Device activated successfully!',
                'activate.pending_approval' => 'Request sent. Waiting for administrator approval.',

                'step2.title' => 'Configure your playlist (optional)',
                'step2.subtitle' => 'Have your app auto-connect to a server or playlist. Or skip and set it up in the app later.',
                'step2.skip' => 'Skip — I will configure it in the app',
                'step2.tab_xtream' => 'Server',
                'step2.tab_m3u_url' => 'M3U list (URL)',
                'step2.tab_m3u_upload' => 'M3U list (file)',
                'step2.xtream_url' => 'Server domain / URL',
                'step2.xtream_user' => 'Username',
                'step2.xtream_pass' => 'Password',
                'step2.m3u_url' => 'M3U list URL',
                'step2.m3u_file' => '.m3u or .m3u8 file',
                'step2.save' => 'Save and open the app',
                'step2.saved' => 'Done! Go back to the app — it will connect on its own in a few seconds.',
                'step2.error_save' => 'Failed to save. Please try again.',
                'step2.error_no_data' => 'Fill at least one of the options (server OR M3U list).',
                'step2.error_upload' => 'File upload failed.',
            ],
            'es' => [
                'lang.label' => 'Idioma',
                'activate.title' => 'Activar AlphaX',
                'activate.subtitle' => 'Abre AlphaX en tu iPhone, toca <strong>Iniciar sesión</strong> y copia el ID y la clave que aparecen en pantalla.',
                'activate.mac_label' => 'ID del dispositivo',
                'activate.mac_hint' => 'Aparece en "Iniciar sesión" → "Identificador del dispositivo"',
                'activate.key_label' => 'Clave de activación',
                'activate.key_hint' => 'Aparece justo debajo del ID',
                'activate.submit' => 'Activar',
                'activate.error_mac' => 'ID inválido. Usa el formato 02:1A:2B:3C:4D:5E tal como aparece en la app.',
                'activate.error_key' => 'Clave de activación inválida. Verifícala en la app.',
                'activate.error_not_found' => 'Dispositivo no encontrado. Abre primero la pantalla "Iniciar sesión" en la app.',
                'activate.error_expired' => 'La solicitud expiró. Vuelve a la app, cierra y reabre "Iniciar sesión", e inténtalo otra vez.',
                'activate.error_key_mismatch' => 'La clave de activación no coincide. Revisa los caracteres mostrados en la app.',
                'activate.already_activated' => 'Este dispositivo ya está activado. Vuelve a la app — el desbloqueo aparece en unos segundos.',
                'activate.success' => '¡Dispositivo activado con éxito!',
                'activate.pending_approval' => 'Solicitud enviada. Esperando aprobación del administrador.',

                'step2.title' => 'Configurar lista (opcional)',
                'step2.subtitle' => 'Haz que tu app se conecte automáticamente a un servidor o lista. O sáltalo y configúralo dentro de la app.',
                'step2.skip' => 'Saltar — lo configuraré en la app',
                'step2.tab_xtream' => 'Servidor',
                'step2.tab_m3u_url' => 'Lista M3U (URL)',
                'step2.tab_m3u_upload' => 'Lista M3U (archivo)',
                'step2.xtream_url' => 'Dominio / URL del servidor',
                'step2.xtream_user' => 'Usuario',
                'step2.xtream_pass' => 'Contraseña',
                'step2.m3u_url' => 'URL de la lista M3U',
                'step2.m3u_file' => 'Archivo .m3u o .m3u8',
                'step2.save' => 'Guardar y abrir la app',
                'step2.saved' => '¡Listo! Vuelve a la app — se conectará solo en unos segundos.',
                'step2.error_save' => 'Error al guardar. Inténtalo de nuevo.',
                'step2.error_no_data' => 'Rellena al menos una de las opciones (servidor O lista M3U).',
                'step2.error_upload' => 'Error subiendo el archivo.',
            ],
        ];
    }
}

if (!function_exists('ax_lang')) {
    function ax_lang(): string {
        $supported = ['pt-BR', 'en', 'es'];

        // 1) Explicit ?lang= takes priority and persists.
        if (isset($_GET['lang']) && in_array($_GET['lang'], $supported, true)) {
            ax_set_lang($_GET['lang']);
            return $_GET['lang'];
        }
        // 2) Sticky cookie.
        if (isset($_COOKIE['ax_lang']) && in_array($_COOKIE['ax_lang'], $supported, true)) {
            return $_COOKIE['ax_lang'];
        }
        // 3) Browser preference.
        $accept = strtolower($_SERVER['HTTP_ACCEPT_LANGUAGE'] ?? '');
        if (strpos($accept, 'pt') !== false) return 'pt-BR';
        if (strpos($accept, 'es') !== false) return 'es';
        return 'en';
    }
}

if (!function_exists('ax_set_lang')) {
    function ax_set_lang(string $code): void {
        if (headers_sent()) return;
        setcookie('ax_lang', $code, [
            'expires'  => time() + 365 * 86400,
            'path'     => '/',
            'samesite' => 'Lax',
        ]);
        $_COOKIE['ax_lang'] = $code;
    }
}

if (!function_exists('ax_t')) {
    function ax_t(string $key, string $fallback = ''): string {
        static $cached;
        if ($cached === null) {
            $all = ax_strings();
            $cached = $all[ax_lang()] ?? $all['en'];
        }
        return $cached[$key] ?? $fallback ?: $key;
    }
}

if (!function_exists('ax_lang_links')) {
    function ax_lang_links(string $script = 'activate.php'): array {
        $current = ax_lang();
        $names = ['pt-BR' => 'Português', 'en' => 'English', 'es' => 'Español'];
        $out = [];
        foreach ($names as $code => $label) {
            $out[$code] = [
                'href'   => $script . '?lang=' . urlencode($code),
                'label'  => $label,
                'active' => ($code === $current),
            ];
        }
        return $out;
    }
}
