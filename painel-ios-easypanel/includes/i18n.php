<?php
/**
 * ONBR Player — i18n loader (thin).
 *
 * Locale files live in includes/lang/<code>.php and each returns an associative
 * array of key → translated string. PT-BR is the source-of-truth; run
 * scripts/i18n_check.php to guarantee parity across locales.
 *
 * Public API:
 *   i18n_supported()        → ['pt-BR', 'en', 'es']
 *   i18n_current()          → 'pt-BR' | 'en' | 'es'
 *   i18n_load()             → assoc array of key→string for current locale
 *   t($key, $params = [])   → translated string with {placeholder} interpolation
 *   t_plural($base, $n)     → chooses between "<base>_one" / "<base>_other"
 *   time_ago($ts)           → relative time string in current locale
 *   i18n_switcher_html()    → legacy lang pill switcher (used by login/admin pages)
 */

// Buffer output so setcookie()/setlocale() can still run even if the host
// emitted anything (BOM, whitespace) before us.
if (!headers_sent() && ob_get_level() === 0) {
    @ob_start();
}

if (session_status() === PHP_SESSION_NONE) {
    @session_start();
}

function i18n_supported() {
    return ['pt-BR', 'en', 'es'];
}

function i18n_detect_browser() {
    $accept = strtolower($_SERVER['HTTP_ACCEPT_LANGUAGE'] ?? '');
    if (strpos($accept, 'pt') !== false) return 'pt-BR';
    if (strpos($accept, 'es') !== false) return 'es';
    return 'en';
}

function i18n_current() {
    if (isset($_GET['lang'])) {
        $lang = $_GET['lang'];
        if (in_array($lang, i18n_supported(), true)) {
            if (!headers_sent()) {
                @setcookie('onbr_lang', $lang, time() + 60 * 60 * 24 * 365, '/');
            }
            $_COOKIE['onbr_lang'] = $lang;
            return $lang;
        }
    }
    if (isset($_COOKIE['onbr_lang']) && in_array($_COOKIE['onbr_lang'], i18n_supported(), true)) {
        return $_COOKIE['onbr_lang'];
    }
    return i18n_detect_browser();
}

function i18n_file_for($lang) {
    $map = [
        'pt-BR' => __DIR__ . '/lang/pt-BR.php',
        'en'    => __DIR__ . '/lang/en.php',
        'es'    => __DIR__ . '/lang/es.php',
    ];
    return $map[$lang] ?? $map['en'];
}

function i18n_load($lang = null) {
    static $cache = [];
    $lang = $lang ?: i18n_current();
    if (!isset($cache[$lang])) {
        $path = i18n_file_for($lang);
        $cache[$lang] = is_file($path) ? (require $path) : [];
        // Fallback: preencher chaves ausentes com PT-BR para evitar eco de chave crua.
        if ($lang !== 'pt-BR') {
            $fallback = is_file(__DIR__ . '/lang/pt-BR.php') ? (require __DIR__ . '/lang/pt-BR.php') : [];
            $cache[$lang] = array_replace($fallback, $cache[$lang]);
        }
    }
    return $cache[$lang];
}

/**
 * Translate a key in the current locale. Supports {placeholder} interpolation.
 *   t('devices.count_other', ['count' => 3]) → "3 dispositivos"
 */
function t($key, array $params = []) {
    static $strings = null;
    if ($strings === null) { $strings = i18n_load(); }
    $str = $strings[$key] ?? $key;
    if ($params) {
        foreach ($params as $k => $v) {
            $str = str_replace('{' . $k . '}', (string) $v, $str);
        }
    }
    return $str;
}

/**
 * Pluralization helper: picks "<base>_one" or "<base>_other" and interpolates {count}.
 *   t_plural('devices.count', 1)  → "1 dispositivo"
 *   t_plural('devices.count', 5)  → "5 dispositivos"
 */
function t_plural($base, $n) {
    $suffix = ((int) $n === 1) ? '_one' : '_other';
    return t($base . $suffix, ['count' => $n]);
}

/**
 * Locale-aware relative time. Input accepts unix timestamp or date string.
 */
function time_ago($ts) {
    if (!is_numeric($ts)) { $ts = strtotime((string) $ts) ?: time(); }
    $diff = max(0, time() - (int) $ts);
    $lang = i18n_current();

    $u = [
        ['s', 60,        ['pt-BR' => 'há {n} s',  'en' => '{n}s ago',  'es' => 'hace {n} s']],
        ['m', 3600,      ['pt-BR' => 'há {n} min','en' => '{n}m ago',  'es' => 'hace {n} min']],
        ['h', 86400,     ['pt-BR' => 'há {n} h',  'en' => '{n}h ago',  'es' => 'hace {n} h']],
        ['d', 2592000,   ['pt-BR' => 'há {n} d',  'en' => '{n}d ago',  'es' => 'hace {n} d']],
        ['mo', 31536000, ['pt-BR' => 'há {n} mês','en' => '{n}mo ago', 'es' => 'hace {n} m']],
        ['y', PHP_INT_MAX,['pt-BR'=> 'há {n} ano','en' => '{n}y ago',  'es' => 'hace {n} a']],
    ];
    foreach ($u as $i => $row) {
        if ($diff < $row[1]) {
            $div = $i === 0 ? 1 : $u[$i - 1][1];
            $n = max(1, (int) floor($diff / $div));
            return str_replace('{n}', (string) $n, $row[2][$lang] ?? $row[2]['en']);
        }
    }
    return date('Y-m-d', (int) $ts);
}

/**
 * Format a date in the current locale.
 */
function fmt_date($ts, $pattern = 'short') {
    if (!is_numeric($ts)) { $ts = strtotime((string) $ts) ?: time(); }
    $lang = i18n_current();
    if (class_exists('IntlDateFormatter')) {
        $styles = ['short' => IntlDateFormatter::SHORT, 'medium' => IntlDateFormatter::MEDIUM, 'long' => IntlDateFormatter::LONG];
        $style = $styles[$pattern] ?? IntlDateFormatter::SHORT;
        $locale = ['pt-BR' => 'pt_BR', 'en' => 'en_US', 'es' => 'es_ES'][$lang] ?? 'en_US';
        $fmt = new IntlDateFormatter($locale, $style, IntlDateFormatter::NONE);
        return $fmt->format((int) $ts);
    }
    $fallback = ['pt-BR' => 'd/m/Y', 'en' => 'm/d/Y', 'es' => 'd/m/Y'];
    return date($fallback[$lang] ?? 'Y-m-d', (int) $ts);
}

/**
 * Format a currency value. Amount in major unit (e.g. 49.90).
 */
function fmt_money($amount, $currency = null) {
    $lang = i18n_current();
    $currency = $currency ?: ['pt-BR' => 'BRL', 'en' => 'USD', 'es' => 'EUR'][$lang] ?? 'USD';
    if (class_exists('NumberFormatter')) {
        $locale = ['pt-BR' => 'pt_BR', 'en' => 'en_US', 'es' => 'es_ES'][$lang] ?? 'en_US';
        $fmt = new NumberFormatter($locale, NumberFormatter::CURRENCY);
        return $fmt->formatCurrency((float) $amount, $currency);
    }
    return $currency . ' ' . number_format((float) $amount, 2, '.', ',');
}

/**
 * Legacy pill switcher used by login.php / admin.php (small fixed control).
 */
function i18n_switcher_html() {
    $current = i18n_current();
    $langs = ['pt-BR' => 'PT', 'en' => 'EN', 'es' => 'ES'];
    $out = '<div class="lang-switcher" role="group" aria-label="' . htmlspecialchars(t('shell.lang.label')) . '">';
    foreach ($langs as $code => $label) {
        $active = $code === $current ? ' active' : '';
        $out .= '<a class="lang-btn' . $active . '" href="?lang=' . urlencode($code) . '">' . htmlspecialchars($label) . '</a>';
    }
    $out .= '</div>';
    return $out;
}
