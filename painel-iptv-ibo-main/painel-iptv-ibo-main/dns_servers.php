<?php
session_start();
if (!isset($_SESSION['id']) || empty($_SESSION['admin'])) {
    header("Location: login.php");
    exit();
}

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

$db = new SQLite3("./api/.ansdb.db");
require_once __DIR__ . "/includes/dns_schema.php";
dns_ensure_schema($db);

$message = '';

if (isset($_GET["set_default"])) {
    $setDefaultId = (int) $_GET["set_default"];
    if ($setDefaultId > 0) {
        $db->exec("UPDATE dns_servers SET is_default = 0");
        $db->exec("UPDATE dns_servers SET is_default = 1 WHERE id = $setDefaultId");
        $message = "DNS principal atualizado.";
    }
}

if (isset($_GET["delete"])) {
    $deleteId = (int) $_GET["delete"];
    if ($deleteId > 0) {
        $isDefault = (int) $db->querySingle("SELECT is_default FROM dns_servers WHERE id = $deleteId");
        $db->exec("DELETE FROM dns_servers WHERE id = $deleteId");
        if ($isDefault === 1) {
            $newDefault = (int) $db->querySingle("SELECT id FROM dns_servers WHERE active = 1 ORDER BY id ASC LIMIT 1");
            if ($newDefault > 0) {
                $db->exec("UPDATE dns_servers SET is_default = 0");
                $db->exec("UPDATE dns_servers SET is_default = 1 WHERE id = $newDefault");
            }
        }
        header("Location: dns_servers.php");
        exit();
    }
}

$servers = dns_fetch_servers($db, false);

include "includes/header.php";
?>

<div class="modal fade" id="confirm-delete" tabindex="-1" role="dialog" aria-hidden="true">
    <div class="modal-dialog">
        <div class="modal-content">
            <div class="modal-header"><h2>Confirmar</h2></div>
            <div class="modal-body">Tem certeza de que deseja excluir este servidor DNS?</div>
            <div class="modal-footer">
                <button type="button" class="btn btn-default" data-dismiss="modal">Cancelar</button>
                <a class="btn btn-danger btn-ok">Excluir</a>
            </div>
        </div>
    </div>
</div>

<main role="main" class="col-15 pt-4 px-5">
    <br>
    <h2>Servidores DNS / Xtream</h2>
    <p class="text-muted">
        Cadastre todos os servidores, defina um principal e use a tela "Migrar DNS" para trocar em massa.
    </p>

    <?php if ($message !== ''): ?>
        <div class="alert alert-success"><?= htmlspecialchars($message) ?></div>
    <?php endif; ?>

    <div class="input-group mb-3">
        <a class="btn btn-success btn-icon-split" href="dns_create.php">
            <span class="icon text-white-50"><i class="fas fa-plus"></i></span>
            <span class="text">Adicionar DNS</span>
        </a>
        &nbsp;&nbsp;
        <a class="btn btn-primary btn-icon-split" href="dnsmax.php">
            <span class="icon text-white-50"><i class="fas fa-random"></i></span>
            <span class="text">Migrar DNS</span>
        </a>
        &nbsp;&nbsp;&nbsp;&nbsp;
        <div class="input-group-prepend">
            <span class="input-group-text" style="font-size:24px;color:#1cc88a"><i class="fas fa-search"></i></span>
        </div>
        <input class="form-control" type="text" id="search" placeholder="Pesquisar..." name="search_value">
    </div>

    <div class="table-responsive">
        <table id="myTable" class="table table-striped table-sm">
            <thead class="text-primary">
                <tr>
                    <th>ID</th>
                    <th>Codigo</th>
                    <th>Nome</th>
                    <th>DNS URL Base</th>
                    <th>Usuarios Vinculados</th>
                    <th>Trial</th>
                    <th>Status</th>
                    <th>Principal</th>
                    <th>Acoes</th>
                </tr>
            </thead>
            <tbody class="text-primary">
            <?php foreach ($servers as $row): ?>
                <?php
                $dnsId = (int) $row['id'];
                $codigo = (string) $row['codigo'];
                $name = (string) $row['name'];
                $baseUrl = (string) ($row['base_url'] ?? '');
                $trialDays = max(1, (int) ($row['trial_days'] ?? 365));
                $active = !empty($row['active']) ? 1 : 0;
                $isDefault = !empty($row['is_default']) ? 1 : 0;

                $stmtCount = $db->prepare("
                    SELECT COUNT(*) as count
                    FROM ibo
                    WHERE dns_codigo = :codigo
                       OR dns = :base
                       OR url LIKE :base_like
                ");
                $stmtCount->bindValue(':codigo', $codigo, SQLITE3_TEXT);
                $stmtCount->bindValue(':base', $baseUrl, SQLITE3_TEXT);
                $stmtCount->bindValue(':base_like', $baseUrl . '/%', SQLITE3_TEXT);
                $countRes = $stmtCount->execute();
                $countRow = $countRes ? $countRes->fetchArray(SQLITE3_ASSOC) : ['count' => 0];
                $userCount = (int) ($countRow['count'] ?? 0);
                ?>
                <tr>
                    <td><?= $dnsId ?></td>
                    <td><strong><?= htmlspecialchars($codigo) ?></strong></td>
                    <td><?= htmlspecialchars($name) ?></td>
                    <td><?= htmlspecialchars($baseUrl) ?></td>
                    <td><?= $userCount ?></td>
                    <td><?= $trialDays ?> dias</td>
                    <td>
                        <?= $active
                            ? '<span class="badge badge-success">Ativo</span>'
                            : '<span class="badge badge-danger">Inativo</span>' ?>
                    </td>
                    <td>
                        <?= $isDefault
                            ? '<span class="badge badge-warning">Padrao</span>'
                            : '<a class="btn btn-sm btn-secondary" href="dns_servers.php?set_default=' . $dnsId . '">Definir</a>' ?>
                    </td>
                    <td>
                        <a class="btn btn-sm btn-primary" href="dns_update.php?id=<?= $dnsId ?>">Editar</a>
                        <a class="btn btn-sm btn-info" href="dnsmax.php?from=<?= urlencode($codigo) ?>">Migrar</a>
                        <a class="btn btn-sm btn-danger" href="#" data-href="dns_servers.php?delete=<?= $dnsId ?>" data-toggle="modal" data-target="#confirm-delete">Excluir</a>
                    </td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</main>

<br><br><br>

<?php include "includes/footer.php"; ?>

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
