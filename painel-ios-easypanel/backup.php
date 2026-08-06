<?php
session_start();
if (!isset($_SESSION['id']) || empty($_SESSION['admin'])) {
    header("Location: login.php");
    exit();
}

$files = [
    'usuarios'   => './api/.ansdb.db',
    'revendedores' => './api/.anspanel.db',
    'pagamentos' => './api/.payment_links.db',
];

if (isset($_GET['download']) && isset($files[$_GET['download']])) {
    $key  = $_GET['download'];
    $path = $files[$key];

    if (!file_exists($path)) {
        die("Arquivo não encontrado.");
    }

    $filename = 'backup_' . $key . '_' . date('Ymd_His') . '.db';
    header('Content-Type: application/octet-stream');
    header('Content-Disposition: attachment; filename="' . $filename . '"');
    header('Content-Length: ' . filesize($path));
    header('Pragma: no-cache');
    readfile($path);
    exit();
}

include "includes/header.php";
?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800"><i class="fas fa-database"></i> Backup do Banco de Dados</h1>
    <p class="text-muted mb-4">Baixe uma cópia dos bancos de dados do painel.</p>

    <div class="row">

        <div class="col-md-4 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Usuários / MACs</div>
                    <div class="text-muted mb-3" style="font-size:13px;">
                        Contém todos os MACs ativados, playlists e dados de acesso.
                    </div>
                    <a href="backup.php?download=usuarios" class="btn btn-primary btn-icon-split">
                        <span class="icon text-white-50"><i class="fas fa-download"></i></span>
                        <span class="text">Baixar .ansdb.db</span>
                    </a>
                </div>
            </div>
        </div>

        <div class="col-md-4 mb-4">
            <div class="card border-left-success shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Revendedores</div>
                    <div class="text-muted mb-3" style="font-size:13px;">
                        Contém admin, revendedores e subrevendedores com senhas e créditos.
                    </div>
                    <a href="backup.php?download=revendedores" class="btn btn-success btn-icon-split">
                        <span class="icon text-white-50"><i class="fas fa-download"></i></span>
                        <span class="text">Baixar .anspanel.db</span>
                    </a>
                </div>
            </div>
        </div>

        <div class="col-md-4 mb-4">
            <div class="card border-left-warning shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Links de Pagamento</div>
                    <div class="text-muted mb-3" style="font-size:13px;">
                        Contém os links de pagamento vinculados a cada MAC.
                    </div>
                    <a href="backup.php?download=pagamentos" class="btn btn-warning btn-icon-split">
                        <span class="icon text-white-50"><i class="fas fa-download"></i></span>
                        <span class="text">Baixar .payment_links.db</span>
                    </a>
                </div>
            </div>
        </div>

    </div>
</div>

<br><br>
<?php include "includes/footer.php"; ?>
