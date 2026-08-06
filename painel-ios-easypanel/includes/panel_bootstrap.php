<?php

if (!function_exists('panel_table_columns')) {
    function panel_table_columns(SQLite3 $db, string $table): array
    {
        $columns = [];
        $res = $db->query("PRAGMA table_info($table)");
        while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
            $columns[$row['name']] = true;
        }
        return $columns;
    }
}

if (!function_exists('panel_add_column_if_missing')) {
    function panel_add_column_if_missing(SQLite3 $db, string $table, string $column, string $definition): void
    {
        $columns = panel_table_columns($db, $table);
        if (!isset($columns[$column])) {
            $db->exec("ALTER TABLE $table ADD COLUMN $column $definition");
        }
    }
}

if (!function_exists('panel_bootstrap')) {
    function panel_bootstrap(string $rootDir): void
    {
        static $bootstrapped = [];
        $key = realpath($rootDir) ?: $rootDir;
        if (isset($bootstrapped[$key])) {
            return;
        }
        $bootstrapped[$key] = true;

        $apiDir = rtrim($rootDir, '/\\') . DIRECTORY_SEPARATOR . 'api';
        if (!is_dir($apiDir)) {
            @mkdir($apiDir, 0775, true);
        }
        if (!is_dir($apiDir . DIRECTORY_SEPARATOR . 'db')) {
            @mkdir($apiDir . DIRECTORY_SEPARATOR . 'db', 0775, true);
        }

        // Main panel database
        $ansdb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.ansdb.db');
        require_once $rootDir . DIRECTORY_SEPARATOR . 'includes' . DIRECTORY_SEPARATOR . 'dns_schema.php';
        dns_ensure_schema($ansdb);
        $ansdb->exec("CREATE TABLE IF NOT EXISTS playlist(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            mac_address VARCHAR(100),
            url VARCHAR(255),
            name VARCHAR(100)
        )");
        $ansdb->exec("CREATE TABLE IF NOT EXISTS theme(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            name VARCHAR(100),
            url VARCHAR(255)
        )");
        $ansdb->exec("CREATE TABLE IF NOT EXISTS advert(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            title VARCHAR(120),
            description TEXT,
            url TEXT
        )");
        $ansdb->close();

        // Admin/users database
        $anspanel = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.anspanel.db');
        $anspanel->exec("PRAGMA journal_mode=WAL");
        $anspanel->exec("PRAGMA busy_timeout=5000");
        $anspanel->exec("CREATE TABLE IF NOT EXISTS USERS(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            NAME TEXT,
            USERNAME TEXT,
            PASSWORD TEXT,
            LOGO TEXT,
            ADMIN INT DEFAULT 0,
            store_type INT DEFAULT 1,
            mac_amount INT DEFAULT 999,
            parent_user_id INT DEFAULT NULL
        )");
        panel_add_column_if_missing($anspanel, 'USERS', 'LOGO', "TEXT DEFAULT 'img/logo.png'");
        panel_add_column_if_missing($anspanel, 'USERS', 'ADMIN', "INT DEFAULT 0");
        panel_add_column_if_missing($anspanel, 'USERS', 'store_type', "INT DEFAULT 1");
        panel_add_column_if_missing($anspanel, 'USERS', 'mac_amount', "INT DEFAULT 999");
        panel_add_column_if_missing($anspanel, 'USERS', 'parent_user_id', "INT DEFAULT NULL");
        panel_add_column_if_missing($anspanel, 'USERS', 'server_code', "TEXT");
        panel_add_column_if_missing($anspanel, 'USERS', 'status', "TEXT DEFAULT 'active'");
        $anspanel->exec("UPDATE USERS SET LOGO = 'img/logo.png' WHERE LOGO IS NULL OR LOGO = ''");
        $anspanel->exec("UPDATE USERS SET ADMIN = 0 WHERE ADMIN IS NULL");
        $anspanel->exec("UPDATE USERS SET store_type = 1 WHERE store_type IS NULL");
        $anspanel->exec("UPDATE USERS SET mac_amount = 999 WHERE mac_amount IS NULL");
        // Reclassify iOS app signups (have server_code, ADMIN!=1) as iOS end-users:
        // store_type = 0 (not Revendas) and mac_amount = 1 (single-device quota).
        // Covers both legacy store_type=1 rows and already-migrated rows whose
        // mac_amount is still the default 999.
        $anspanel->exec("UPDATE USERS
            SET store_type = 0, mac_amount = 1
            WHERE (ADMIN IS NULL OR ADMIN != 1)
              AND server_code IS NOT NULL
              AND server_code != ''
              AND (store_type != 0 OR mac_amount > 1)");
        $adminCount = (int) $anspanel->querySingle("SELECT COUNT(*) FROM USERS WHERE id = 1");
        if ($adminCount === 0) {
            $anspanel->exec("INSERT INTO USERS (id, NAME, USERNAME, PASSWORD, LOGO, ADMIN, store_type, mac_amount)
                VALUES (1, 'Seu Nome', 'admin', 'admin', 'img/logo.png', 1, 1, 99999)");
        } else {
            $anspanel->exec("UPDATE USERS SET ADMIN = 1 WHERE id = 1");
            $anspanel->exec("UPDATE USERS SET store_type = 1 WHERE id = 1");
        }
        $anspanel->close();

        // App-level admin settings (monetization mode, price, WhatsApp, defaults).
        // Stored as key/value so new flags don't require migrations.
        $settings = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.anspanel.db');
        $settings->exec("CREATE TABLE IF NOT EXISTS app_settings(
            key TEXT PRIMARY KEY,
            value TEXT
        )");
        $defaults = [
            'activation_mode'     => 'free',  // 'free' | 'paid'
            'activation_price'    => '0',
            'activation_currency' => 'BRL',
            'whatsapp_number'     => '',
            'pix_key'             => '',
            'default_max_devices' => '1',
        ];
        foreach ($defaults as $k => $v) {
            $stmt = $settings->prepare("INSERT OR IGNORE INTO app_settings (key, value) VALUES (:k, :v)");
            $stmt->bindValue(':k', $k, SQLITE3_TEXT);
            $stmt->bindValue(':v', $v, SQLITE3_TEXT);
            $stmt->execute();
        }
        $settings->close();

        // Payment links
        $payment = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.payment_links.db');
        $payment->exec("CREATE TABLE IF NOT EXISTS payment_links(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            mac_address VARCHAR(100) NOT NULL UNIQUE,
            payment_link VARCHAR(255) NOT NULL
        )");
        $payment->close();

        // Ads
        $adb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.adb.db');
        $adb->exec("CREATE TABLE IF NOT EXISTS ads(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            title VARCHAR(100),
            url TEXT
        )");
        $adb->close();

        // Logs
        $logs = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.logs.db');
        $logs->exec("CREATE TABLE IF NOT EXISTS logs(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            ipaddress TEXT,
            date TEXT
        )");
        $logs->close();

        // Intro/splash databases
        $introDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.db.db');
        $introDb->exec("CREATE TABLE IF NOT EXISTS intro(url TEXT)");
        $introDb->close();

        $introApiDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'intro.db');
        $introApiDb->exec("CREATE TABLE IF NOT EXISTS intro(id INTEGER PRIMARY KEY, url TEXT)");
        $introApiRow = (int) $introApiDb->querySingle("SELECT COUNT(*) FROM intro WHERE id = 1");
        if ($introApiRow === 0) {
            $introApiDb->exec("INSERT INTO intro(id, url) VALUES(1, '')");
        }
        $introApiDb->close();

        // Sport databases
        $sportDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'sport.db');
        $sportDb->exec("CREATE TABLE IF NOT EXISTS sport(
            id INTEGER PRIMARY KEY NOT NULL,
            title VARCHAR(25),
            url VARCHAR(200),
            c1 VARCHAR(25),
            c2 VARCHAR(25),
            c3 VARCHAR(25)
        )");
        $sportDb->close();

        $smartSportDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'smartsport.db');
        $smartSportDb->exec("CREATE TABLE IF NOT EXISTS sport(
            id INTEGER PRIMARY KEY NOT NULL,
            title VARCHAR(25),
            url VARCHAR(200),
            c1 VARCHAR(25),
            c2 VARCHAR(25),
            c3 VARCHAR(25)
        )");
        $smartSportDb->close();

        // QRCode database
        $qrDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'db' . DIRECTORY_SEPARATOR . 'studiolivecode_qrcode.db');
        $qrDb->exec("CREATE TABLE IF NOT EXISTS qrcode(id INTEGER PRIMARY KEY, qrcode TEXT)");
        $qrDb->close();

        // Auto ads helper database
        $adsStatusDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'db' . DIRECTORY_SEPARATOR . '.db_ads.db');
        $adsStatusDb->exec("CREATE TABLE IF NOT EXISTS adsstatus(id INTEGER PRIMARY KEY, adstype TEXT)");
        $adsStatusDb->close();

        // API catch table
        $catchDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . 'catch.db');
        $catchDb->exec("CREATE TABLE IF NOT EXISTS catch(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            device TEXT,
            date TEXT
        )");
        $catchDb->close();

        // Legacy API (FlashApi) database
        $eggDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.eggziedb.db');
        $eggDb->exec("CREATE TABLE IF NOT EXISTS portals(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            name TEXT,
            url TEXT
        )");
        $eggDb->exec("CREATE TABLE IF NOT EXISTS ibo(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            mac_address TEXT,
            username TEXT,
            password TEXT,
            expire_date TEXT,
            is_blocked INT DEFAULT 0
        )");
        $eggDb->close();

        // Reseller API keys database
        $resellerDb = new SQLite3($apiDir . DIRECTORY_SEPARATOR . '.reseller_keys.db');
        $resellerDb->exec("PRAGMA journal_mode=WAL");
        $resellerDb->exec("PRAGMA busy_timeout=5000");
        $resellerDb->exec("CREATE TABLE IF NOT EXISTS reseller_api_keys (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL,
            key_hash TEXT NOT NULL UNIQUE,
            key_prefix TEXT NOT NULL,
            label TEXT,
            active INTEGER DEFAULT 1,
            created_at TEXT DEFAULT CURRENT_TIMESTAMP,
            last_used_at TEXT,
            revoked_at TEXT
        )");
        $resellerDb->exec("CREATE TABLE IF NOT EXISTS reseller_api_audit (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            key_id INTEGER NOT NULL,
            endpoint TEXT,
            method TEXT,
            status_code INTEGER,
            ip TEXT,
            request_id TEXT,
            created_at TEXT DEFAULT CURRENT_TIMESTAMP
        )");
        $resellerDb->close();
    }
}
