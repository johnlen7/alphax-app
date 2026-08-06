<?php
if (session_status() !== PHP_SESSION_ACTIVE) {
    session_start();
}

require_once __DIR__ . '/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id = (int) $_SESSION['id'];
$isAdmin = !empty($_SESSION['admin']);

$dbans = new SQLite3("./api/.ansdb.db");
$dbans->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100),type VARCHAR(100),id_user INT)");
$dbans->exec("CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),url VARCHAR(100),name VARCHAR(100))");
$dbans->exec("CREATE TABLE IF NOT EXISTS theme(id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,name VARCHAR(100),url VARCHAR(100))");

$mac_count = (int) $dbans->querySingle("SELECT COUNT(*) FROM ibo WHERE id_user = $id");

$dbpans = new SQLite3("./api/.anspanel.db");
$rowans = $dbpans->querySingle("SELECT NAME, LOGO FROM USERS WHERE ID='1'", true);
$nameans = $rowans["NAME"] ?? "Administrador";
$currentUserRow = $dbpans->querySingle("SELECT NAME, parent_user_id, store_type, ADMIN FROM USERS WHERE id = $id", true);
$canManageSubresellers = false;
$currentUserName = htmlspecialchars((string)($currentUserRow['NAME'] ?? $nameans ?: 'Usuário'));
if ($currentUserRow) {
    $userParentId = (int) ($currentUserRow['parent_user_id'] ?? 0);
    $userStoreType = (int) ($currentUserRow['store_type'] ?? 0);
    $userAdmin = !empty($currentUserRow['ADMIN']);
    $canManageSubresellers = (!$userAdmin && $userStoreType === 2 && $userParentId === 0);
}

$json111 = json_decode((string) file_get_contents("./includes/ansibo.json"), true);
$col2 = $json111["info"]["aa"] ?? "2";

$current_page = basename($_SERVER['PHP_SELF']);
?>
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta http-equiv="X-UA-Compatible" content="IE=edge">
<meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no">
<meta name="google" content="notranslate">
<title>Admin AlphaX</title>
<link rel="shortcut icon" href="./img/logo-alphax.png" type="image/png">
<link rel="icon" href="./img/logo-alphax.png" type="image/png">
<link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;500;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet">
<link href="css/sb-admin-<?= htmlspecialchars($col2) ?>.css" rel="stylesheet">
<link rel="stylesheet" type="text/css" href="css/jquery.datetimepicker.min.css">
<link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">
<link href="css/alphax-override.css" rel="stylesheet">
<style>.no-margin{margin-top:0;margin-left:5px;margin-bottom:10px;padding:0;}</style>
</head>
<body id="page-top">

<div id="wrapper">

<ul class="navbar-nav bg-gradient-header-adm-rev sidebar sidebar-dark accordion" id="accordionSidebar">
  <a class="sidebar-brand d-flex align-items-center" href="users_mac.php" style="text-decoration:none!important;">
    <div class="sidebar-brand-icon" style="display:flex;align-items:center;gap:12px;padding:4px 8px;">
      <img src="img/logo-alphax.png" alt="AlphaX" width="38" height="38" style="border-radius:10px;filter:drop-shadow(0 0 10px rgba(124,58,237,0.6));">
      <div>
        <div style="font-family:'Syne',sans-serif;font-weight:700;font-size:16px;background:linear-gradient(90deg,#fff 0%,#9B8DB5 100%);-webkit-background-clip:text;-webkit-text-fill-color:transparent;">AlphaX</div>
        <div style="font-size:9px;color:#6B607F;letter-spacing:2px;text-transform:uppercase;">Admin Panel</div>
      </div>
    </div>
  </a>

  <hr class="sidebar-divider my-0">

  <span class="text-menu-header">Usuarios</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'users_mac.php') ? 'active' : '' ?>" href="users_mac.php">
      <i class="fas fa-user-plus"></i>
      <span>MACs Ativos (<?= $mac_count ?>)</span>
    </a>
  </li>

  <?php if ($canManageSubresellers): ?>
  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'subresellers.php') ? 'active' : '' ?>" href="subresellers.php">
      <i class="fas fa-users-cog"></i>
      <span>Subrevendedores</span>
    </a>
  </li>
  <?php endif; ?>

  <span class="text-menu-header">DNS</span>
  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'reseller_dnsmax.php') ? 'active' : '' ?>" href="reseller_dnsmax.php">
      <i class="fa-solid fa-shuffle"></i>
      <span>Migrar DNS</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link" href="logout.php">
      <i class="fas fa-sign-out-alt"></i>
      <span>Sair</span>
    </a>
  </li>

  <li class="nav-item2">
    <a class="nav-link2">
      <span style="color:#6B607F;font-size:11px;">Codigo da Loja: <b style="color:#9B8DB5;"><?= $id ?></b></span>
    </a>
  </li>

  <hr class="sidebar-divider d-none d-md-block">

  <div class="text-center d-none d-md-inline">
    <button class="rounded-circle border-0" id="sidebarToggle"></button>
  </div>

  <footer class="sticky-footer">
    <div style="padding:14px 12px;border-top:1px solid rgba(255,255,255,0.06);">
      <div style="display:flex;align-items:center;gap:10px;padding:10px 12px;border-radius:12px;background:rgba(255,255,255,0.04);border:1px solid rgba(255,255,255,0.06);">
        <div style="width:32px;height:32px;border-radius:50%;background:linear-gradient(135deg,#7C3AED,#C026D3);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:13px;color:#fff;">
          <?= strtoupper(substr($currentUserName ?: 'A', 0, 1)) ?>
        </div>
        <div style="flex:1;min-width:0;">
          <div style="font-size:12px;font-weight:600;color:#F1EDFF;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">
            <?= $currentUserName ?>
          </div>
          <div style="font-size:10px;color:#6B607F;">Loja</div>
        </div>
        <a href="logout.php" style="color:#6B607F;font-size:14px;text-decoration:none!important;" onmouseover="this.style.color='#EF4444'" onmouseout="this.style.color='#6B607F'">
          <i class="fas fa-sign-out-alt"></i>
        </a>
      </div>
    </div>
  </footer>
</ul>

<div id="content-wrapper" class="d-flex flex-column">
<div id="content">

<nav class="navbar navbar-expand navbar-light topbar mb-4 static-top">
  <button id="sidebarToggleTop" class="btn btn-link d-md-none rounded-circle mr-3">
    <i class="fa fa-bars" style="color:var(--text-muted,#6B607F);"></i>
  </button>

  <div>
    <div style="font-family:'Syne',sans-serif;font-weight:700;font-size:17px;color:#F1EDFF;line-height:1.2;">Admin AlphaX</div>
    <div style="font-size:11px;color:#6B607F;">Olá, <?= $currentUserName ?></div>
  </div>

  <ul class="navbar-nav ml-auto align-items-center">
    <div class="topbar-divider d-none d-sm-block"></div>
    <li class="nav-item dropdown no-arrow mx-1">
      <a class="nav-link dropdown-toggle" href="logout.php" style="text-decoration:none!important;">
        <span class="badge badge-danger" style="display:flex;align-items:center;gap:6px;padding:6px 14px;font-size:12px;font-weight:600;border-radius:8px;">
          <i class="fas fa-sign-out-alt"></i> Sair
        </span>
      </a>
    </li>
  </ul>
</nav>
