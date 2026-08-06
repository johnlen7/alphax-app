<?php
/**
 * Legacy shim — variant of header.php for store_type=2 (MAC-only) flow.
 * Preserves $id, $isAdmin, $mac_count, $dbans, $dbpans, $currentUserName,
 * $canManageSubresellers, $col2, $current_page, then renders the new shell.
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

$id      = (int) $_SESSION['id'];
$isAdmin = !empty($_SESSION['admin']);

$dbans = new SQLite3("./api/.ansdb.db");
$dbans->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100),type VARCHAR(100),id_user INT)");
$dbans->exec("CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),url VARCHAR(100),name VARCHAR(100))");
$dbans->exec("CREATE TABLE IF NOT EXISTS theme(id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,name VARCHAR(100),url VARCHAR(100))");

$mac_count = (int) $dbans->querySingle("SELECT COUNT(*) FROM ibo WHERE id_user = $id");

$dbpans  = new SQLite3("./api/.anspanel.db");
$rowans  = $dbpans->querySingle("SELECT NAME, LOGO FROM USERS WHERE ID='1'", true);
$nameans = $rowans["NAME"] ?? "Administrador";

$currentUserRow        = $dbpans->querySingle("SELECT NAME, parent_user_id, store_type, ADMIN FROM USERS WHERE id = $id", true);
$canManageSubresellers = false;
$currentUserName       = htmlspecialchars((string) ($currentUserRow['NAME'] ?? $nameans ?: 'Usuário'));
if ($currentUserRow) {
    $userParentId          = (int) ($currentUserRow['parent_user_id'] ?? 0);
    $userStoreType         = (int) ($currentUserRow['store_type'] ?? 0);
    $userAdmin             = !empty($currentUserRow['ADMIN']);
    $canManageSubresellers = (!$userAdmin && $userStoreType === 2 && $userParentId === 0);
}

$json111 = json_decode((string) file_get_contents("./includes/ansibo.json"), true);
$col2    = $json111["info"]["aa"] ?? "2";

$current_page = basename($_SERVER['PHP_SELF']);

require_once __DIR__ . '/layout.php';

$active_map = [
    'users_mac.php'       => 'macs_active',
    'subresellers.php'    => 'subresellers',
    'reseller_dnsmax.php' => 'dns_migrate',
];
$active = $active_map[$current_page] ?? '';

$sec_store = [
    ['key' => 'macs_active', 'href' => 'users_mac.php', 'icon' => 'tv', 'label' => t('shell.nav.macs_active', ['count' => $mac_count])],
];
if ($canManageSubresellers) {
    $sec_store[] = ['key' => 'subresellers', 'href' => 'subresellers.php', 'icon' => 'person.2', 'label' => t('shell.nav.subresellers')];
}

$sections = [
    ['title' => t('shell.nav.section_store'), 'items' => $sec_store],
    ['title' => t('shell.nav.section_dns'), 'items' => [
        ['key' => 'dns_migrate', 'href' => 'reseller_dnsmax.php', 'icon' => 'network', 'label' => t('shell.nav.dns_migrate')],
    ]],
];

$user_initials = mb_strtoupper(mb_substr($currentUserName ?: 'U', 0, 1));

ob_start(); ?>
<link href="css/sb-admin-<?= htmlspecialchars($col2) ?>.css" rel="stylesheet">
<link rel="stylesheet" type="text/css" href="css/jquery.datetimepicker.min.css">
<link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">
<link href="css/onbr-compat.css" rel="stylesheet">
<style>.no-margin{margin-top:0;margin-left:5px;margin-bottom:10px;padding:0;}</style>
<?php $extra_head = ob_get_clean();

layout_start([
    'active'       => $active,
    'title'        => t('page.title_dashboard'),
    'is_admin'     => $isAdmin,
    'user'         => ['name' => $currentUserName, 'initials' => $user_initials],
    'brand_title'  => 'ALPHAX',
    'home_href'    => 'users_mac.php',
    'logout_href'  => 'logout.php',
    'sections'     => $sections,
    'extra_head'   => $extra_head,
]);
