<?php
// Inicia a sessão apenas se ainda não estiver ativa
if (session_status() !== PHP_SESSION_ACTIVE) {
    session_start();
}
require_once __DIR__ . '/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

ini_set("display_errors", "0");
ini_set("display_startup_errors", "0");
error_reporting(E_ERROR | E_PARSE);
if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id = $_SESSION['id'];
$isAdmin = $_SESSION['admin'];

$dbans = new SQLite3("./api/.ansdb.db");
$adb = new SQLite3('./api/.adb.db');
$dbans->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100), type VARCHAR(100), id_user INT)");
$dbans->exec("CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),url VARCHAR(100),name VARCHAR(100))");
$dbans->exec("CREATE TABLE IF NOT EXISTS theme(id INTEGER PRIMARY KEY  AUTOINCREMENT  NOT NULL, name VARCHAR(100), url VARCHAR(100))");
$res = $dbans->query("SELECT * FROM theme");
$rows = $dbans->query("SELECT COUNT(*) as count FROM theme");
$themeRow = $rows->fetchArray();
$numRows = $themeRow["count"];
$mac_count = $dbans->query("SELECT COUNT(*) as count FROM ibo WHERE id_user = $id");
$mac_count = $mac_count->fetchArray()["count"];

$expired_mac_count = $dbans->query("SELECT COUNT(*) as count FROM ibo WHERE id_user = $id AND (active = 0 OR expire_date < date('today'))");
$expired_mac_count = $expired_mac_count->fetchArray()["count"];

$dbpans = new SQLite3("./api/.anspanel.db");
$resans = $dbpans->query("SELECT * FROM USERS WHERE ID='1'");
$rowans = $resans->fetchArray();
$nameans = $rowans["NAME"];
$logoans = $rowans["LOGO"];

$currentUserRow = $dbpans->querySingle("SELECT NAME, parent_user_id, store_type, ADMIN FROM USERS WHERE id = $id", true);
$canManageSubresellers = false;
$currentUserName = htmlspecialchars((string)($currentUserRow['NAME'] ?? $nameans ?: 'Usuário'));
if ($currentUserRow && empty($currentUserRow['ADMIN'])) {
    $parentUserId = (int) ($currentUserRow['parent_user_id'] ?? 0);
    $canManageSubresellers = ($parentUserId === 0);
}

$jsondata111 = file_get_contents("./includes/ansibo.json");
$json111 = json_decode($jsondata111, true);
$col1 = $json111["info"];
$col2 = $col1["aa"];

// Detecta página atual para menu ativo
$current_page = basename($_SERVER['PHP_SELF']);
?>
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta http-equiv="X-UA-Compatible" content="IE=edge">
<meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no">
<meta name="description" content="">
<meta name="author" content="">
<meta name="google" content="notranslate">
<title>Admin AlphaX</title>
<link rel="shortcut icon" href="./img/logo-alphax.png" type="image/png">
<link rel="icon" href="./img/logo-alphax.png" type="image/png">

<!-- Google Fonts: Syne + DM Sans (tema.html) -->
<link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;500;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet">

<!-- Bootstrap base -->
<link href="css/sb-admin-<?= $col2 ?>.css" rel="stylesheet">
<link rel="stylesheet" type="text/css" href="css/jquery.datetimepicker.min.css">

<!-- FontAwesome -->
<link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css" rel="stylesheet">

<!-- AlphaX dark theme override (tema.html) -->
<link href="css/alphax-override.css" rel="stylesheet">

<style>
.no-margin { margin-top:0; margin-left:5px; margin-bottom:10px; padding:0; }
</style>
</head>
<body id="page-top">

<div id="wrapper">

<!-- ── SIDEBAR ── -->
<ul class="navbar-nav bg-gradient-header-adm-rev sidebar sidebar-dark accordion" id="accordionSidebar">

  <!-- Logo / Brand -->
  <a class="sidebar-brand d-flex align-items-center" href="users.php" style="text-decoration:none!important;">
    <div class="sidebar-brand-icon" style="display:flex;align-items:center;gap:12px;padding:4px 8px;">
      <img src="img/logo-alphax.png" alt="AlphaX" width="38" height="38"
           style="border-radius:10px;filter:drop-shadow(0 0 10px rgba(124,58,237,0.6));">
      <div>
        <div style="font-family:'Syne',sans-serif;font-weight:700;font-size:16px;
                    background:linear-gradient(90deg,#fff 0%,#9B8DB5 100%);
                    -webkit-background-clip:text;-webkit-text-fill-color:transparent;
                    line-height:1.2;">AlphaX</div>
        <div style="font-size:9px;color:#6B607F;letter-spacing:2px;text-transform:uppercase;">Admin Panel</div>
      </div>
    </div>
  </a>

  <hr class="sidebar-divider my-0">

  <!-- ── Usuários ── -->
  <span class="text-menu-header">Usuários</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'users.php') ? 'active' : '' ?>" href="users.php">
      <i class="fas fa-user-plus"></i>
      <span>Meus (<?= $mac_count ?>)</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'buscar.php') ? 'active' : '' ?>" href="buscar.php">
      <i class="fa-solid fa-shuffle"></i>
      <span>Ativar Usuário</span>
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

  <?php if (!$isAdmin): ?>
  <span class="text-menu-header">DNS</span>
  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'reseller_dnsmax.php') ? 'active' : '' ?>" href="reseller_dnsmax.php">
      <i class="fa-solid fa-shuffle"></i>
      <span>Migrar DNS</span>
    </a>
  </li>
  <?php endif; ?>

<?php if ($isAdmin): ?>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'all_users.php') ? 'active' : '' ?>" href="all_users.php">
      <i class="fas fa-users"></i>
      <span>Todos</span>
    </a>
  </li>

  <!-- ── DNS ── -->
  <span class="text-menu-header">DNS</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'dnsmax.php') ? 'active' : '' ?>" href="dnsmax.php">
      <i class="fa-solid fa-shuffle"></i>
      <span>Migrar DNS</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'dns_servers.php') ? 'active' : '' ?>" href="dns_servers.php">
      <i class="fas fa-server"></i>
      <span>Servidores DNS</span>
    </a>
  </li>

  <!-- ── Área do Revenda ── -->
  <span class="text-menu-header">Área do Revenda</span>

  <li class="nav-item no-margin">
    <a class="nav-link collapsed <?= ($current_page === 'stores.php') ? 'active' : '' ?>"
       href="#" data-toggle="collapse" data-target="#collapsePages1"
       aria-expanded="false" aria-controls="collapsePages1">
      <i class="fa-solid fa-id-card"></i>
      <span>Revendas</span>
    </a>
    <div id="collapsePages1" class="collapse" aria-labelledby="headingPages" data-parent="#accordionSidebar">
      <div class="bg-white py-2 collapse-inner rounded">
        <h6 class="collapse-header">Área do Revenda:</h6>
        <a class="collapse-item" href="stores.php">
          <i class="fas fa-infinity"></i> Revendas Premium
        </a>
      </div>
    </div>
  </li>

  <!-- ── AlphaX ── -->
  <span class="text-menu-header">AlphaX</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'alphax_users.php') ? 'active' : '' ?>" href="alphax_users.php">
      <i class="fas fa-mobile-alt"></i>
      <span>Clientes AlphaX</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'alphax_pair.php') ? 'active' : '' ?>" href="alphax_pair.php">
      <i class="fas fa-qrcode"></i>
      <span>Códigos de Pareamento</span>
    </a>
  </li>

  <!-- ── API Revendedor ── -->
  <span class="text-menu-header">API Revendedor</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'reseller_api_keys.php') ? 'active' : '' ?>" href="reseller_api_keys.php">
      <i class="fas fa-key"></i>
      <span>Chaves API</span>
    </a>
  </li>

  <!-- ── Personalização ── -->
  <span class="text-menu-header">Personalização</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'Image.php') ? 'active' : '' ?>" href="Image.php">
      <i class="fa-solid fa-image"></i>
      <span>Papel de Parede</span>
    </a>
  </li>

  <!-- ── Administrador ── -->
  <span class="text-menu-header">Área Administrador</span>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'backup.php') ? 'active' : '' ?>" href="backup.php">
      <i class="fas fa-database"></i>
      <span>Backup do Banco</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link <?= ($current_page === 'profile.php') ? 'active' : '' ?>" href="profile.php">
      <i class="fas fa-user"></i>
      <span>Perfil</span>
    </a>
  </li>

  <li class="nav-item no-margin">
    <a class="nav-link" href="logout.php">
      <i class="fas fa-sign-out-alt"></i>
      <span>Sair</span>
    </a>
  </li>

<?php endif; ?>

  <!-- Pagamento: oculto intencionalmente -->

  <li class="nav-item2">
    <a class="nav-link2">
      <span style="color:<?= '#6B607F' ?>;font-size:11px;">Código do vendedor: <b style="color:#9B8DB5;"><?= $id ?></b></span>
    </a>
  </li>

  <hr class="sidebar-divider d-none d-md-block">

  <div class="text-center d-none d-md-inline">
    <button class="rounded-circle border-0" id="sidebarToggle"></button>
  </div>

  <!-- Rodapé da sidebar -->
  <footer class="sticky-footer">
    <div style="padding:14px 12px;border-top:1px solid rgba(255,255,255,0.06);margin-top:auto;">
      <div style="display:flex;align-items:center;gap:10px;padding:10px 12px;
                  border-radius:12px;background:rgba(255,255,255,0.04);
                  border:1px solid rgba(255,255,255,0.06);">
        <div style="width:32px;height:32px;border-radius:50%;
                    background:linear-gradient(135deg,#7C3AED,#C026D3);
                    display:flex;align-items:center;justify-content:center;
                    font-weight:700;font-size:13px;color:#fff;flex-shrink:0;">
          <?= strtoupper(substr($currentUserName ?: 'A', 0, 1)) ?>
        </div>
        <div style="flex:1;min-width:0;">
          <div style="font-size:12.5px;font-weight:600;color:#F1EDFF;
                      white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">
            <?= $currentUserName ?>
          </div>
          <div style="font-size:10.5px;color:#6B607F;">Super Admin</div>
        </div>
        <a href="logout.php" title="Sair"
           style="color:#6B607F;font-size:14px;text-decoration:none!important;
                  transition:color 0.2s;"
           onmouseover="this.style.color='#EF4444'"
           onmouseout="this.style.color='#6B607F'">
          <i class="fas fa-sign-out-alt"></i>
        </a>
      </div>
    </div>
  </footer>

</ul>
<!-- End of Sidebar -->

<!-- Content Wrapper -->
<div id="content-wrapper" class="d-flex flex-column">

  <!-- Main Content -->
  <div id="content">

    <!-- Topbar -->
    <nav class="navbar navbar-expand navbar-light topbar mb-4 static-top">

      <!-- Sidebar Toggle (Mobile) -->
      <button id="sidebarToggleTop" class="btn btn-link d-md-none rounded-circle mr-3">
        <i class="fa fa-bars" style="color:var(--text-muted);"></i>
      </button>

      <!-- Logo + Título -->
      <div style="display:flex;align-items:center;gap:10px;">
        <img src="img/logo-alphax.png" alt="AlphaX" width="34" height="34"
             style="border-radius:8px;filter:drop-shadow(0 0 8px rgba(124,58,237,0.5));">
        <div>
          <div style="font-family:'Syne',sans-serif;font-weight:700;font-size:17px;color:var(--text-primary);line-height:1.2;">
            Admin AlphaX
          </div>
          <div style="font-size:11px;color:var(--text-muted);">
            Olá, <?= $currentUserName ?>
          </div>
        </div>
      </div>

      <!-- Topbar actions -->
      <ul class="navbar-nav ml-auto align-items-center">

        <div class="topbar-divider d-none d-sm-block"></div>

        <!-- Logout -->
        <li class="nav-item no-margin3 dropdown no-arrow mx-1">
          <a class="nav-link dropdown-toggle" href="logout.php"
             style="text-decoration:none!important;">
            <span class="badge badge-danger"
                  style="display:flex;align-items:center;gap:6px;padding:6px 14px;
                         font-size:12px;font-weight:600;border-radius:8px;">
              <i class="fas fa-sign-out-alt"></i> Sair
            </span>
          </a>
        </li>

      </ul>

    </nav>
    <!-- End of Topbar -->
