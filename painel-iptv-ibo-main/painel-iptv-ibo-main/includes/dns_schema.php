<?php

if (!function_exists('dns_table_columns')) {
    function dns_table_columns(SQLite3 $db, string $table): array
    {
        $columns = [];
        $res = $db->query("PRAGMA table_info($table)");
        while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
            $columns[$row['name']] = true;
        }
        return $columns;
    }
}

if (!function_exists('dns_add_column_if_missing')) {
    function dns_add_column_if_missing(SQLite3 $db, string $table, string $column, string $definition): void
    {
        $columns = dns_table_columns($db, $table);
        if (!isset($columns[$column])) {
            $db->exec("ALTER TABLE $table ADD COLUMN $column $definition");
        }
    }
}

if (!function_exists('dns_normalize_base')) {
    function dns_normalize_base(string $url): string
    {
        $url = trim($url);
        if ($url === '') {
            return '';
        }

        if (!preg_match('#^https?://#i', $url)) {
            $url = 'http://' . ltrim($url, '/');
        }

        $parsed = parse_url($url);
        if (!$parsed || empty($parsed['host'])) {
            return rtrim($url, '/');
        }

        $scheme = isset($parsed['scheme']) ? strtolower($parsed['scheme']) : 'http';
        $host = $parsed['host'];
        $port = isset($parsed['port']) ? ':' . $parsed['port'] : '';
        return $scheme . '://' . $host . $port;
    }
}

if (!function_exists('dns_build_server_base_from_row')) {
    function dns_build_server_base_from_row(array $row): string
    {
        $base = dns_normalize_base((string) ($row['dns_url'] ?? ''));
        if ($base === '') {
            return '';
        }

        $port = trim((string) ($row['dns_port'] ?? ''));
        if ($port !== '') {
            $parsed = parse_url($base);
            if ($parsed && !isset($parsed['port'])) {
                $base .= ':' . $port;
            }
        }
        return rtrim($base, '/');
    }
}

if (!function_exists('dns_build_m3u_url')) {
    function dns_build_m3u_url(string $base, string $username, string $password, string $output = 'ts'): string
    {
        $base = rtrim($base, '/');
        return $base . '/get.php?username=' . rawurlencode($username) .
            '&password=' . rawurlencode($password) .
            '&type=m3u_plus&output=' . rawurlencode($output);
    }
}

if (!function_exists('dns_fetch_servers')) {
    function dns_fetch_servers(SQLite3 $db, bool $onlyActive = false): array
    {
        $sql = $onlyActive
            ? "SELECT * FROM dns_servers WHERE active = 1 ORDER BY is_default DESC, id ASC"
            : "SELECT * FROM dns_servers ORDER BY is_default DESC, id ASC";
        $res = $db->query($sql);
        $servers = [];
        while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
            $row['base_url'] = dns_build_server_base_from_row($row);
            $servers[] = $row;
        }
        return $servers;
    }
}

if (!function_exists('dns_find_server_by_code')) {
    function dns_find_server_by_code(array $servers, string $code): ?array
    {
        foreach ($servers as $server) {
            if (strcasecmp((string) ($server['codigo'] ?? ''), $code) === 0) {
                return $server;
            }
        }
        return null;
    }
}

if (!function_exists('dns_ensure_schema')) {
    function dns_ensure_schema(SQLite3 $db): void
    {
        $db->exec("CREATE TABLE IF NOT EXISTS ibo(
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            mac_address VARCHAR(100),
            key VARCHAR(100),
            username VARCHAR(100),
            password VARCHAR(100),
            expire_date VARCHAR(100),
            dns VARCHAR(255),
            epg_url VARCHAR(255),
            title VARCHAR(255),
            url VARCHAR(500),
            type VARCHAR(100),
            id_user INT,
            playlistpassword VARCHAR(100),
            active INT DEFAULT 1,
            dns_codigo VARCHAR(50) DEFAULT ''
        )");

        dns_add_column_if_missing($db, 'ibo', 'dns', "VARCHAR(255) DEFAULT ''");
        dns_add_column_if_missing($db, 'ibo', 'epg_url', "VARCHAR(255) DEFAULT ''");
        dns_add_column_if_missing($db, 'ibo', 'title', "VARCHAR(255) DEFAULT ''");
        dns_add_column_if_missing($db, 'ibo', 'url', "VARCHAR(500) DEFAULT ''");
        dns_add_column_if_missing($db, 'ibo', 'type', "VARCHAR(100) DEFAULT '0'");
        dns_add_column_if_missing($db, 'ibo', 'id_user', "INT DEFAULT 1");
        dns_add_column_if_missing($db, 'ibo', 'playlistpassword', "VARCHAR(100) DEFAULT ''");
        dns_add_column_if_missing($db, 'ibo', 'active', "INT DEFAULT 1");
        dns_add_column_if_missing($db, 'ibo', 'dns_codigo', "VARCHAR(50) DEFAULT ''");

        $db->exec("CREATE TABLE IF NOT EXISTS dns_servers (
            id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
            codigo VARCHAR(50) UNIQUE NOT NULL,
            name VARCHAR(100) NOT NULL,
            dns_url VARCHAR(255) NOT NULL,
            dns_port VARCHAR(10) DEFAULT '',
            default_username VARCHAR(100) DEFAULT '',
            default_password VARCHAR(100) DEFAULT '',
            epg_url VARCHAR(255) DEFAULT '',
            max_connections INT DEFAULT 1,
            trial_days INT DEFAULT 365,
            active INT DEFAULT 1,
            is_default INT DEFAULT 0,
            created_at DATETIME DEFAULT CURRENT_TIMESTAMP
        )");

        dns_add_column_if_missing($db, 'dns_servers', 'dns_port', "VARCHAR(10) DEFAULT ''");
        dns_add_column_if_missing($db, 'dns_servers', 'default_username', "VARCHAR(100) DEFAULT ''");
        dns_add_column_if_missing($db, 'dns_servers', 'default_password', "VARCHAR(100) DEFAULT ''");
        dns_add_column_if_missing($db, 'dns_servers', 'epg_url', "VARCHAR(255) DEFAULT ''");
        dns_add_column_if_missing($db, 'dns_servers', 'max_connections', "INT DEFAULT 1");
        dns_add_column_if_missing($db, 'dns_servers', 'trial_days', "INT DEFAULT 365");
        dns_add_column_if_missing($db, 'dns_servers', 'active', "INT DEFAULT 1");
        dns_add_column_if_missing($db, 'dns_servers', 'is_default', "INT DEFAULT 0");
        dns_add_column_if_missing($db, 'dns_servers', 'created_at', "DATETIME DEFAULT CURRENT_TIMESTAMP");
        dns_add_column_if_missing($db, 'dns_servers', 'owner_user_id', "INTEGER DEFAULT 1");

        $db->exec("UPDATE dns_servers SET max_connections = 0 WHERE max_connections IS NULL");
        $db->exec("UPDATE dns_servers SET trial_days = 365 WHERE trial_days IS NULL OR trial_days < 1");
        $db->exec("UPDATE dns_servers SET active = 1 WHERE active IS NULL");
        $db->exec("UPDATE dns_servers SET is_default = 0 WHERE is_default IS NULL");
        $db->exec("UPDATE ibo SET active = 1 WHERE active IS NULL");
        $db->exec("UPDATE ibo SET dns_codigo = '' WHERE dns_codigo IS NULL");

        $activeDefaultCount = (int) $db->querySingle("SELECT COUNT(*) FROM dns_servers WHERE active = 1 AND is_default = 1");
        if ($activeDefaultCount === 0) {
            $firstActiveId = (int) $db->querySingle("SELECT id FROM dns_servers WHERE active = 1 ORDER BY id ASC LIMIT 1");
            if ($firstActiveId > 0) {
                $db->exec("UPDATE dns_servers SET is_default = 0");
                $db->exec("UPDATE dns_servers SET is_default = 1 WHERE id = $firstActiveId");
            }
        }

        $servers = dns_fetch_servers($db, false);
        foreach ($servers as $server) {
            $code = (string) ($server['codigo'] ?? '');
            $base = (string) ($server['base_url'] ?? '');
            $rawDnsUrl = rtrim((string) ($server['dns_url'] ?? ''), '/');
            if ($code === '' || $base === '') {
                continue;
            }

            $stmt = $db->prepare("
                UPDATE ibo
                SET dns_codigo = :codigo,
                    dns = CASE WHEN dns IS NULL OR dns = '' THEN :base ELSE dns END
                WHERE (dns_codigo IS NULL OR dns_codigo = '')
                  AND (
                    dns = :base
                    OR dns = :raw_dns
                    OR url LIKE :base_like
                    OR url LIKE :raw_like
                  )
            ");
            $stmt->bindValue(':codigo', $code, SQLITE3_TEXT);
            $stmt->bindValue(':base', $base, SQLITE3_TEXT);
            $stmt->bindValue(':raw_dns', $rawDnsUrl, SQLITE3_TEXT);
            $stmt->bindValue(':base_like', $base . '/%', SQLITE3_TEXT);
            $stmt->bindValue(':raw_like', $rawDnsUrl . '/%', SQLITE3_TEXT);
            $stmt->execute();
        }
    }
}

