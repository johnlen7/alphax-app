<?php
/**
 * App settings helpers — key/value store in .anspanel.db / app_settings.
 * Schema and defaults live in includes/panel_bootstrap.php.
 */

if (!function_exists('settings_db')) {
    function settings_db(): SQLite3
    {
        static $db = null;
        if ($db === null) {
            $path = __DIR__ . '/../api/.anspanel.db';
            $db = new SQLite3($path);
            $db->exec("PRAGMA busy_timeout=5000");
        }
        return $db;
    }
}

if (!function_exists('get_setting')) {
    function get_setting(string $key, string $default = ''): string
    {
        $db = settings_db();
        $stmt = $db->prepare("SELECT value FROM app_settings WHERE key = :k LIMIT 1");
        $stmt->bindValue(':k', $key, SQLITE3_TEXT);
        $res = $stmt->execute();
        $row = $res ? $res->fetchArray(SQLITE3_ASSOC) : false;
        if ($row === false || !isset($row['value'])) {
            return $default;
        }
        return (string) $row['value'];
    }
}

if (!function_exists('set_setting')) {
    function set_setting(string $key, string $value): void
    {
        $db = settings_db();
        $stmt = $db->prepare("INSERT INTO app_settings (key, value) VALUES (:k, :v)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value");
        $stmt->bindValue(':k', $key, SQLITE3_TEXT);
        $stmt->bindValue(':v', $value, SQLITE3_TEXT);
        $stmt->execute();
    }
}

if (!function_exists('get_all_settings')) {
    function get_all_settings(): array
    {
        $db = settings_db();
        $res = $db->query("SELECT key, value FROM app_settings");
        $out = [];
        while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
            $out[$row['key']] = $row['value'];
        }
        return $out;
    }
}
