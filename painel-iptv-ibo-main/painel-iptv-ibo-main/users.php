<?php
ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);
session_start();

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id_store = (int) $_SESSION['id'];
$isAdmin = !empty($_SESSION['admin']);
$storeType = (int) ($_SESSION['store_type'] ?? 1);

if ($storeType === 2) {
    header("Location: users_mac.php");
    exit();
}

$db = new SQLite3("./api/.ansdb.db");
$db->exec("CREATE TABLE IF NOT EXISTS ibo(id INTEGER PRIMARY KEY NOT NULL,mac_address VARCHAR(100),key VARCHAR(100),username VARCHAR(100),password VARCHAR(100),expire_date VARCHAR(100),dns VARCHAR(100),epg_url VARCHAR(100),title VARCHAR(100),url VARCHAR(100),type VARCHAR(100),id_user INT)");

if (isset($_GET["delete"])) {
    $deleteId = (int) $_GET["delete"];
    if ($deleteId > 0) {
        $db->exec("DELETE FROM ibo WHERE id = $deleteId");
    }
    $db->close();
    header("Location: users.php");
    exit();
}

$dbUsers = new SQLite3("./api/.anspanel.db");
$macCountRes = $dbUsers->querySingle("SELECT mac_amount FROM USERS WHERE id = $id_store", true);
$macCount = (int) ($macCountRes['mac_amount'] ?? 0);
$dbUsers->close();

$totalUsers = (int) $db->querySingle("SELECT COUNT(*) FROM ibo WHERE id_user = $id_store");
$activeUsers = (int) $db->querySingle("SELECT COUNT(*) FROM ibo WHERE id_user = $id_store AND active = 1 AND expire_date >= date('now')");
$available = $macCount - $activeUsers;
$activePercent = $totalUsers > 0 ? (int) round(($activeUsers / $totalUsers) * 100) : 0;

$revendaCount = 0;
if ($isAdmin) {
    $dbReseller = new SQLite3("./api/.anspanel.db");
    $revendaCount = (int) $dbReseller->querySingle("SELECT COUNT(*) FROM USERS WHERE (ADMIN != 1 OR ADMIN IS NULL) AND store_type = 1");
    $dbReseller->close();
}

$dnsCount = 0;
$dnsTableExists = (int) $db->querySingle("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='dns_servers'");
if ($dnsTableExists > 0) {
    $dnsCount = (int) $db->querySingle("SELECT COUNT(*) FROM dns_servers");
}

$usersResult = $db->query("SELECT * FROM ibo WHERE id_user = $id_store ORDER BY id DESC");

include "includes/header.php";
?>

<div class="modal fade" id="confirm-delete" tabindex="-1" role="dialog" aria-hidden="true">
    <div class="modal-dialog">
        <div class="modal-content">
            <div class="modal-header">
                <h2>Confirmar</h2>
            </div>
            <div class="modal-body">
                Tem certeza de que deseja excluir este usuário?
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-default" data-dismiss="modal">Cancelar</button>
                <a class="btn btn-danger btn-ok">Excluir</a>
            </div>
        </div>
    </div>
</div>

<main role="main" class="col-15 pt-4 px-5">
    <br>
    <h2>Meus Usuários</h2>

    <?php if (!$isAdmin): ?>
        <div class="alert alert-warning"><b>Você pode registrar mais <?= $available ?> MACs (Limite de <?= $macCount ?>)</b></div>
    <?php endif; ?>

    <div class="row mb-4">
        <div class="col-xl-3 col-md-6 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Total Usuários</div>
                    <div class="h5 mb-1"><?= $totalUsers ?></div>
                    <small class="text-muted"><?= $totalUsers > 0 ? 'Usuários cadastrados' : 'Nenhum usuário ainda' ?></small>
                </div>
            </div>
        </div>

        <div class="col-xl-3 col-md-6 mb-4">
            <div class="card border-left-success shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Ativos</div>
                    <div class="h5 mb-1"><?= $activeUsers ?></div>
                    <small class="text-muted"><b><?= $activePercent ?>%</b> do total</small>
                </div>
            </div>
        </div>

        <div class="col-xl-3 col-md-6 mb-4">
            <div class="card border-left-warning shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Revendas</div>
                    <div class="h5 mb-1"><?= $revendaCount > 0 ? $revendaCount : '0' ?></div>
                    <small class="text-muted"><?= $revendaCount > 0 ? 'Revendas cadastradas' : 'Nenhuma revenda' ?></small>
                </div>
            </div>
        </div>

        <div class="col-xl-3 col-md-6 mb-4">
            <div class="card border-left-info shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Servidores DNS</div>
                    <div class="h5 mb-1"><?= $dnsCount > 0 ? $dnsCount : '-' ?></div>
                    <small class="text-muted"><?= $dnsCount > 0 ? 'Servidores disponíveis' : 'Configurar agora' ?></small>
                </div>
            </div>
        </div>
    </div>

    <div class="input-group mb-3">
        <a class="btn btn-success btn-icon-split" id="button" href="./users_create.php">
            <span class="icon text-white-50"><i class="fas fa-check"></i></span>
            <span class="text">Novo</span>
        </a>
        &nbsp;&nbsp;&nbsp;&nbsp;
        <div class="input-group-prepend">
            <span class="input-group-text" style="font-size:24px;color:#1cc88a"><i class="fas fa-search"></i></span>
        </div>
        <input class="form-control" type="text" id="search" placeholder="MAC, Nome, Usuário" name="search_value">
    </div>

    <div class="table-responsive">
        <table id="myTable" class="table table-striped table-sm">
            <thead class="text-primary">
                <tr>
                    <th>ID</th>
                    <th>MAC</th>
                    <th>Usuário</th>
                    <th>Nome</th>
                    <th>Editar</th>
                    <th>Excluir</th>
                </tr>
            </thead>
            <tbody class="text-primary">
            <?php while ($row = $usersResult->fetchArray(SQLITE3_ASSOC)): ?>
                <?php
                $iid = (int) $row["id"];
                $imac = (string) $row["mac_address"];
                $playlistPassword = (string) ($row['playlistpassword'] ?? '');

                if (($row["dns"] ?? null) === null || $row["dns"] === '') {
                    $iusername = "listm3u-id" . $row["id"];
                } else {
                    $iusername = (string) $row["username"];
                }

                $ititle = (string) $row["title"];
                if ($playlistPassword !== '') {
                    $ititle = "****";
                }
                ?>
                <tr>
                    <td><?= htmlspecialchars((string) $iid) ?></td>
                    <td><?= htmlspecialchars($imac) ?></td>
                    <td><?= htmlspecialchars($iusername) ?></td>
                    <td><?= htmlspecialchars($ititle) ?></td>
                    <td>
                        <a class="btn btn-icon" href="./users_update.php?update=<?= $iid ?>">
                            <span class="icon text-white-50"><i class="fa fa-pencil" style="font-size:24px;color:blue"></i></span>
                        </a>
                    </td>
                    <td>
                        <a class="btn btn-icon" href="#" data-href="./users.php?delete=<?= $iid ?>" data-toggle="modal" data-target="#confirm-delete">
                            <span class="icon text-white-50"><i class="fa fa-trash" style="font-size:24px;color:red"></i></span>
                        </a>
                    </td>
                </tr>
            <?php endwhile; ?>
            </tbody>
        </table>
    </div>
</main>

<br><br><br>

<?php
$db->close();
include "includes/footer.php";
?>

<script>
$("#search").keyup(function () {
    var value = this.value.toLowerCase().trim();

    $("#myTable tbody tr").each(function () {
        var rowText = $(this).text().toLowerCase().trim();
        $(this).toggle(rowText.indexOf(value) !== -1);
    });
});

$('#confirm-delete').on('show.bs.modal', function(e) {
    $(this).find('.btn-ok').attr('href', $(e.relatedTarget).data('href'));
});
</script>
</body>
</html>
