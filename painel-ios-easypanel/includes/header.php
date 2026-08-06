<?php
/**
 * Legacy shim — preserves the public contract of the old header.php
 * (session check, DB handles $dbans/$adb/$dbpans, sidebar/topbar HTML)
 * but renders the new ONBR shell via includes/layout.php.
 *
 * Pages that still `include 'includes/header.php';` at the top and
 * `include 'includes/footer.php';` at the bottom keep rendering.
 */

if (session_status() !== PHP_SESSION_ACTIVE) { session_start(); }
require_once __DIR__ . '/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

ini_set("display_errors", "0");
ini_set("display_startup_errors", "0");
error_reporting(E_ERROR | E_PARSE);

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id      = $_SESSION['id'];
$isAdmin = !empty($_SESSION['admin']);

// ─── DB connections + schema bootstrap (contract preserved) ──────
$dbans = new SQLite3("./api/.ansdb.db");
$adb   = new SQLite3('./api/.adb.db');
$dbans->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100), type VARCHAR(100), id_user INT)");
$dbans->exec("CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),url VARCHAR(100),name VARCHAR(100))");
$dbans->exec("CREATE TABLE IF NOT EXISTS theme(id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, name VARCHAR(100), url VARCHAR(100))");

$res      = $dbans->query("SELECT * FROM theme");
$themeRow = $dbans->query("SELECT COUNT(*) as count FROM theme")->fetchArray();
$numRows  = (int) ($themeRow["count"] ?? 0);

// Navigation counters
$legacyWhere = $isAdmin ? '' : " WHERE id_user = " . (int) $id;
$legacyDeviceCount = (int) $dbans->querySingle("SELECT COUNT(*) FROM ibo" . $legacyWhere);

$dbax_nav = new SQLite3('./api/.alphaxdb.db');
$iosUserCount = (int) $dbax_nav->querySingle("SELECT COUNT(*) FROM alphax_users");
$iosActiveCount = (int) $dbax_nav->querySingle(
    "SELECT COUNT(DISTINCT mac_address) FROM alphax_entitlements WHERE status = 'active'"
);
$expired_mac_count = (int) $dbax_nav->querySingle(
    "SELECT COUNT(*) FROM alphax_users WHERE status = 'active' AND expires_at < date('now')"
);
$dbax_nav->close();
$mac_count = $legacyDeviceCount;

$dbpans  = new SQLite3("./api/.anspanel.db");
$rowans  = $dbpans->querySingle("SELECT NAME, LOGO FROM USERS WHERE ID='1'", true);
$nameans = $rowans["NAME"] ?? "Administrador";
$logoans = $rowans["LOGO"] ?? "";

$currentUserRow        = $dbpans->querySingle("SELECT NAME, parent_user_id, store_type, ADMIN FROM USERS WHERE id = $id", true);
$canManageSubresellers = false;
$currentUserName       = htmlspecialchars((string) ($currentUserRow['NAME'] ?? $nameans ?: 'Usuário'));
if ($currentUserRow && empty($currentUserRow['ADMIN'])) {
    $parentUserId          = (int) ($currentUserRow['parent_user_id'] ?? 0);
    $canManageSubresellers = ($parentUserId === 0);
}

$json111 = json_decode((string) file_get_contents("./includes/ansibo.json"), true);
$col2    = $json111["info"]["aa"] ?? "2";

$current_page = basename($_SERVER['PHP_SELF']);

// ─── New shell rendering ─────────────────────────────────────────
require_once __DIR__ . '/layout.php';

// Map current_page → active nav key
$active_map = [
    'admin_home.php'       => 'admin_home',
    'alphax_users.php'     => 'alphax_devices',
    'alphax_pair.php'      => 'alphax_pair',
    'users.php'            => 'mine',
    'users_create.php'     => 'mine',
    'users_update.php'     => 'mine',
    'buscar.php'           => 'activate',
    'pending_users.php'    => 'pending',
    'subresellers.php'     => 'subresellers',
    'reseller_dnsmax.php'  => 'dns_migrate',
    'all_users.php'        => 'all_users',
    'monetization.php'     => 'monetization',
    'dnsmax.php'           => 'dns_migrate_admin',
    'dns_servers.php'      => 'dns_servers',
    'stores.php'           => 'resellers',
    'Image.php'            => 'wallpaper',
    'backup.php'           => 'backup',
    'profile.php'          => 'profile',
];
$active = $active_map[$current_page] ?? '';

// Pareamentos iOS pendentes — badge no nav
$pending_count = 0;
if ($isAdmin) {
    $_dbax_pending = new SQLite3('./api/.alphaxdb.db');
    $pending_count = (int) $_dbax_pending->querySingle(
        "SELECT COUNT(*) FROM alphax_pair_codes WHERE status = 'pending' AND expires_at > datetime('now')"
    );
    $_dbax_pending->close();
}

// Build a predictable sidebar: overview, AlphaX iOS, legacy IPTV/MAC devices, then admin tools.
$sections = [];
if ($isAdmin) {
    $sections[] = [
        'title' => 'Painel',
        'items' => [
            ['key' => 'admin_home', 'href' => 'admin_home.php', 'icon' => 'square.grid.2x2', 'label' => t('shell.nav.admin_home')],
        ],
    ];
    $sections[] = [
        'title' => 'AlphaX iOS',
        'class' => 'onbr-nav-section--alphax',
        'items' => [
            ['key' => 'alphax_devices', 'href' => 'alphax_users.php', 'icon' => 'iphone', 'label' => 'Clientes iOS (' . $iosUserCount . ')'],
            [
                'key'   => 'pending',
                'href'  => 'alphax_users.php#pending-activations',
                'icon'  => 'checkmark.circle',
                'label' => $pending_count > 0
                    ? 'Ativações pendentes (' . $pending_count . ')'
                    : 'Ativações pendentes',
            ],
            ['key' => 'alphax_pair', 'href' => 'alphax_pair.php', 'icon' => 'link', 'label' => 'Parear manual'],
        ],
    ];
}

$deviceLabel = $isAdmin
    ? 'Dispositivos IPTV/MAC (' . $legacyDeviceCount . ')'
    : t('shell.nav.users_mine', ['count' => $legacyDeviceCount]);
$sec_users = [
    ['key' => 'mine',     'href' => 'users.php',  'icon' => 'tv',              'label' => $deviceLabel],
    ['key' => 'activate', 'href' => 'buscar.php', 'icon' => 'magnifyingglass', 'label' => 'Buscar/editar MAC'],
];
if ($canManageSubresellers) {
    $sec_users[] = ['key' => 'subresellers', 'href' => 'subresellers.php', 'icon' => 'person.2', 'label' => t('shell.nav.subresellers')];
}

$sections[] = [
    'title' => $isAdmin ? 'Dispositivos IPTV' : t('shell.nav.section_users'),
    'items' => $sec_users,
];

if (!$isAdmin) {
    $sections[] = [
        'title' => t('shell.nav.section_dns'),
        'items' => [
            ['key' => 'dns_migrate', 'href' => 'reseller_dnsmax.php', 'icon' => 'network', 'label' => t('shell.nav.dns_migrate')],
        ],
    ];
}

if ($isAdmin) {
    $sections[count($sections) - 1]['items'][] = ['key' => 'all_users', 'href' => 'all_users.php', 'icon' => 'person.2', 'label' => 'Todos IPTV'];
    $sections[] = [
        'title' => t('shell.nav.section_dns'),
        'items' => [
            ['key' => 'dns_migrate_admin', 'href' => 'dnsmax.php',      'icon' => 'network', 'label' => t('shell.nav.dns_migrate')],
            ['key' => 'dns_servers',       'href' => 'dns_servers.php', 'icon' => 'network', 'label' => t('shell.nav.dns_servers')],
        ],
    ];
    $sections[] = [
        'title' => t('shell.nav.section_reseller'),
        'items' => [
            ['key' => 'resellers', 'href' => 'stores.php', 'icon' => 'storefront', 'label' => t('shell.nav.resellers')],
        ],
    ];
    $sections[] = [
        'title' => t('shell.nav.section_custom'),
        'items' => [
            ['key' => 'wallpaper', 'href' => 'Image.php', 'icon' => 'paintbrush', 'label' => t('shell.nav.wallpaper')],
        ],
    ];
    $sections[] = [
        'title' => t('shell.nav.section_admin'),
        'items' => [
            ['key' => 'monetization', 'href' => 'monetization.php', 'icon' => 'creditcard',      'label' => t('shell.nav.monetization')],
            ['key' => 'backup',       'href' => 'backup.php',       'icon' => 'arrow.up.circle', 'label' => t('shell.nav.backup')],
            ['key' => 'profile',      'href' => 'profile.php',      'icon' => 'person',          'label' => t('shell.nav.profile')],
        ],
    ];
}

$user_initials = mb_strtoupper(mb_substr($currentUserName ?: 'U', 0, 1));

// Legacy stylesheets still needed until individual pages are migrated.
ob_start(); ?>
<link href="css/sb-admin-<?= htmlspecialchars($col2) ?>.css" rel="stylesheet">
<link rel="stylesheet" type="text/css" href="css/jquery.datetimepicker.min.css">
<link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">
<link href="css/onbr-compat.css" rel="stylesheet">
<style>.no-margin { margin-top:0; margin-left:5px; margin-bottom:10px; padding:0; }</style>
<?php $extra_head = ob_get_clean();

// Redesigned pages can override heading/subtitle/action by setting
// these globals before including header.php.
$layout_heading  = isset($page_heading)  ? (string) $page_heading  : '';
$layout_subtitle = isset($page_subtitle) ? (string) $page_subtitle : '';
$layout_action   = isset($page_action)   ? (string) $page_action   : '';

layout_start([
    'active'         => $active,
    'title'          => isset($page_title) ? (string) $page_title : t('page.title_dashboard'),
    'heading'        => $layout_heading,
    'subtitle'       => $layout_subtitle,
    'is_admin'       => $isAdmin,
    'user'           => ['name' => $currentUserName, 'initials' => $user_initials],
    'logo_url'       => 'img/logo-alphax.png',
    'brand_title'    => 'ALPHAX',
    'brand_subtitle' => 'Admin Panel',
    'home_href'      => $isAdmin ? 'admin_home.php' : 'users.php',
    'logout_href'    => 'logout.php',
    'sections'       => $sections,
    'primary_action' => $layout_action,
    'extra_head'     => $extra_head,
]);
