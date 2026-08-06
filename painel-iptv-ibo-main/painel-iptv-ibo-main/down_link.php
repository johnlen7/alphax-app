<?php
session_start();
if (!isset($_SESSION['id']) || !$_SESSION['admin']) {
    header("Location: login.php");
    exit();
}

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

if (!empty($_SESSION['store_type']) && (int) $_SESSION['store_type'] === 2) {
    header("Location: users_mac.php");
    exit();
}

include "includes/header.php";
?>

<style>
.iframe-container {
    position: relative;
    width: 100%;
    overflow: hidden;
    border-radius: 14px;
    border: 1px solid var(--border);
    background: var(--bg-card-inner);
    padding-top: 56.25%;
}

.responsive-iframe {
    position: absolute;
    top: 0;
    left: 0;
    width: 100%;
    height: 100%;
    border: 0;
}
</style>

<div class="container-fluid">
    <h1 class="h3 mb-4 text-gray-800">Noticias e Conteudos</h1>
    <div class="card border-left-primary shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-link"></i> AFTV News</h6>
        </div>
        <div class="card-body p-3">
            <div class="iframe-container">
                <iframe class="responsive-iframe" src="https://go.aftvnews.com" allowfullscreen></iframe>
            </div>
        </div>
    </div>
</div>

<?php include "includes/footer.php"; ?>
