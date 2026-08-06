<?php
/**
 * Legacy shim — playlist flow (mac_address session). Preserves $id,
 * $mac_address, $dbans, $dbpans, $playlist_count, $nameans, $col2,
 * $current_page and renders the new shell with playlist-focused nav.
 */

if (session_status() !== PHP_SESSION_ACTIVE) { session_start(); }

require_once __DIR__ . '/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id          = (int) $_SESSION['id'];
$mac_address = strtoupper((string) ($_SESSION['mac_address'] ?? ''));

$dbans = new SQLite3("./api/.ansdb.db");
$dbans->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100),type VARCHAR(100),id_user INT)");
$dbans->exec("CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),url VARCHAR(100),name VARCHAR(100))");
$dbans->exec("CREATE TABLE IF NOT EXISTS theme(id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,name VARCHAR(100),url VARCHAR(100))");

$playlist_count = 0;
if ($mac_address !== '') {
    $needsFallback = true;
    $stmt = $dbans->prepare("SELECT COUNT(*) AS total FROM ibo WHERE mac_address = :mac AND store_type = 2");
    if ($stmt) {
        $stmt->bindValue(':mac', $mac_address, SQLITE3_TEXT);
        $exec = $stmt->execute();
        if ($exec) {
            $row            = $exec->fetchArray(SQLITE3_ASSOC);
            $playlist_count = (int) ($row['total'] ?? 0);
            $needsFallback  = false;
        }
    }
    if ($needsFallback) {
        $fallback = $dbans->prepare("SELECT COUNT(*) AS total FROM ibo WHERE mac_address = :mac");
        if ($fallback) {
            $fallback->bindValue(':mac', $mac_address, SQLITE3_TEXT);
            $fallbackExec = $fallback->execute();
            if ($fallbackExec) {
                $fallbackRow    = $fallbackExec->fetchArray(SQLITE3_ASSOC);
                $playlist_count = (int) ($fallbackRow['total'] ?? 0);
            }
        }
    }
}

$dbpans  = new SQLite3("./api/.anspanel.db");
$rowans  = $dbpans->querySingle("SELECT NAME, LOGO FROM USERS WHERE ID='1'", true);
$nameans = $rowans["NAME"] ?? "Administrador";

$json111 = json_decode((string) file_get_contents("./includes/ansibo.json"), true);
$col2    = $json111["info"]["aa"] ?? "2";

$current_page = basename($_SERVER['PHP_SELF']);

require_once __DIR__ . '/layout.php';

$active = '';
if ($current_page === 'users_mac.php') {
    $active = 'macs_active';
} elseif (in_array($current_page, ['playlists_mac.php', 'playlists_create.php', 'playlists_update.php'], true)) {
    $active = 'playlists';
}

$sections = [
    ['title' => t('shell.nav.section_store'), 'items' => [
        ['key' => 'macs_active', 'href' => 'users_mac.php',     'icon' => 'tv',              'label' => t('shell.nav.macs_active', ['count' => 0])],
        ['key' => 'playlists',   'href' => 'playlists_mac.php', 'icon' => 'rectangle.stack', 'label' => t('shell.nav.playlists_count', ['count' => $playlist_count])],
    ]],
];

$store_name    = htmlspecialchars($nameans ?: 'Loja');
$user_initials = mb_strtoupper(mb_substr($nameans ?: 'L', 0, 1));

ob_start(); ?>
<link href="css/sb-admin-<?= htmlspecialchars($col2) ?>.css" rel="stylesheet">
<link rel="stylesheet" type="text/css" href="css/jquery.datetimepicker.min.css">
<link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">
<link href="css/onbr-compat.css" rel="stylesheet">
<style>.no-margin{margin-top:0;margin-left:5px;margin-bottom:10px;padding:0;}</style>
<?php $extra_head = ob_get_clean();

layout_start([
    'active'        => $active,
    'title'         => t('page.title_dashboard'),
    'is_admin'      => false,
    'user'          => ['name' => $store_name, 'initials' => $user_initials],
    'brand_title'   => 'ALPHAX',
    'brand_subtitle'=> t('shell.nav.playlists'),
    'home_href'     => 'playlists_mac.php',
    'logout_href'   => 'logout_playlist.php',
    'sections'      => $sections,
    'extra_head'    => $extra_head,
]);
