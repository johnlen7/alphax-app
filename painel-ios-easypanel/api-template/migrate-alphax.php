<?php
/**
 * AlphaX — schema migration.
 *
 * Idempotent. Run once after cloning the panel:
 *   php api/migrate-alphax.php
 * or open in browser. Subsequent runs are no-ops thanks to
 * "CREATE TABLE IF NOT EXISTS".
 */

header('Content-Type: text/plain; charset=UTF-8');

$dbPath = __DIR__ . '/.alphaxdb.db';
$db = new SQLite3($dbPath);
$db->exec('PRAGMA foreign_keys = ON;');

$db->exec(<<<SQL
CREATE TABLE IF NOT EXISTS alphax_users (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    username        TEXT UNIQUE NOT NULL,
    display_name    TEXT,
    expires_at      TEXT,
    status          TEXT DEFAULT 'active',
    created_at      TEXT DEFAULT (datetime('now')),
    features_json   TEXT NOT NULL DEFAULT '{"allowM3UUpload":true,"allowM3UURL":true,"allowXtreamLogin":true}',
    preset_xtream_url   TEXT,
    preset_xtream_user  TEXT,
    preset_xtream_pass  TEXT,
    preset_m3u_url      TEXT
);
SQL);

$db->exec(<<<SQL
CREATE TABLE IF NOT EXISTS alphax_pair_codes (
    mac_address    TEXT PRIMARY KEY,
    device_key     TEXT,
    status         TEXT DEFAULT 'pending',
    claimed_user_id INTEGER,
    pair_token     TEXT,
    created_at     TEXT DEFAULT (datetime('now')),
    expires_at     TEXT,
    FOREIGN KEY (claimed_user_id) REFERENCES alphax_users(id)
);
SQL);

// Idempotent column additions — no-op if already present
function _alphax_add_col(SQLite3 $db, string $table, string $col, string $def): void {
    $cols = [];
    $r = $db->query("PRAGMA table_info($table)");
    while ($row = $r->fetchArray(SQLITE3_ASSOC)) { $cols[] = $row['name']; }
    if (!in_array($col, $cols, true)) {
        $db->exec("ALTER TABLE $table ADD COLUMN $col $def");
    }
}

// alphax_pair_codes
_alphax_add_col($db, 'alphax_pair_codes', 'device_key', 'TEXT');

// alphax_users — new columns for Xtream-validated activation
_alphax_add_col($db, 'alphax_users', 'max_devices', 'INTEGER DEFAULT 1');
_alphax_add_col($db, 'alphax_users', 'dns_codigo',  'TEXT');

$db->exec(<<<SQL
CREATE TABLE IF NOT EXISTS alphax_entitlements (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    mac_address    TEXT NOT NULL,
    user_id        INTEGER,
    source         TEXT NOT NULL,
    iap_transaction_id           TEXT,
    iap_original_transaction_id  TEXT,
    pair_token     TEXT,
    status         TEXT DEFAULT 'active',
    created_at     TEXT DEFAULT (datetime('now')),
    updated_at     TEXT DEFAULT (datetime('now')),
    UNIQUE(mac_address, source),
    FOREIGN KEY (user_id) REFERENCES alphax_users(id)
);
SQL);

// alphax_entitlements — track last validation time (add after table exists)
_alphax_add_col($db, 'alphax_entitlements', 'last_validated_at', 'TEXT');

$db->exec("CREATE INDEX IF NOT EXISTS idx_alphax_pair_status ON alphax_pair_codes(status);");
$db->exec("CREATE INDEX IF NOT EXISTS idx_alphax_entitlement_token ON alphax_entitlements(pair_token);");
$db->exec("CREATE INDEX IF NOT EXISTS idx_alphax_entitlement_iap ON alphax_entitlements(iap_original_transaction_id);");

echo "AlphaX migration complete.\n";
echo "Database: $dbPath\n";

$tables = ['alphax_users', 'alphax_pair_codes', 'alphax_entitlements'];
foreach ($tables as $table) {
    $count = $db->querySingle("SELECT COUNT(*) FROM $table");
    echo "  $table: $count rows\n";
}
