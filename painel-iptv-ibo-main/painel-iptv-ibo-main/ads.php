<?php
session_start();
if (!isset($_SESSION['id']) || !$_SESSION['admin']) {
    header("Location: login.php");
    exit();
}
include 'includes/header.php';

$table_name = "ads";
$base_file  = basename($_SERVER["SCRIPT_NAME"]);

$adb->exec("CREATE TABLE IF NOT EXISTS {$table_name}(
    id    INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    title VARCHAR(100),
    url   TEXT
)");

$res = $adb->query("SELECT * FROM {$table_name}");

// Update
@$resU = $adb->query("SELECT * FROM {$table_name} WHERE id='{$_GET['update']}'");
@$rowU = $resU->fetchArray();
if (isset($_POST['submitU'])) {
    $adb->exec("UPDATE {$table_name} SET title='{$_POST['title']}', url='{$_POST['url']}' WHERE id='{$_POST['id']}'");
    echo "<script>window.location.href='ads.php';</script>"; exit;
}

// Insert
if (isset($_POST['submit'])) {
    $adb->exec("INSERT INTO {$table_name}(title, url) VALUES('{$_POST['title']}', '{$_POST['url']}')");
    echo "<script>window.location.href='ads.php';</script>"; exit;
}

// Delete
if (isset($_GET['delete'])) {
    $adb->exec("DELETE FROM {$table_name} WHERE id={$_GET['delete']}");
    echo "<script>window.location.href='ads.php';</script>"; exit;
}
?>

<!-- Modal Confirmar Exclusão -->
<div class="modal fade" id="confirm-delete" tabindex="-1" role="dialog" aria-hidden="true">
    <div class="modal-dialog">
        <div class="modal-content">
            <div class="modal-header">
                <h2>Confirmar Exclusão</h2>
            </div>
            <div class="modal-body">
                Você realmente deseja apagar este banner?
            </div>
            <div class="modal-footer">
                <button type="button" class="btn btn-secondary" data-dismiss="modal">Cancelar</button>
                <a class="btn btn-danger btn-ok">Apagar</a>
            </div>
        </div>
    </div>
</div>

<div class="container-fluid">

<?php if (isset($_GET['create'])): ?>

    <!-- ── Formulário: Novo Banner ── -->
    <h1 class="h3 mb-4">
        <i class="fas fa-images mr-2" style="color:var(--accent-violet);"></i>Banners
    </h1>

    <div class="card shadow mb-4">
        <div class="card-header">
            <h6 class="m-0 font-weight-bold">
                <i class="fas fa-plus-circle mr-2"></i>Adicionar novo Banner
            </h6>
        </div>
        <div class="card-body">
            <form method="post">
                <div class="form-group">
                    <label>Nome do Banner</label>
                    <input class="form-control" type="text" name="title" placeholder="Ex: Promoção Especial" required>
                </div>
                <div class="form-group">
                    <label>Link da Imagem <small style="color:var(--text-muted);">(GIF, PNG, JPG, SVG, MP4)</small></label>
                    <input class="form-control" type="url" name="url" placeholder="https://exemplo.com/banner.jpg" required>
                </div>
                <div class="d-flex gap-2" style="gap:10px;">
                    <button type="submit" name="submit" class="btn btn-primary btn-icon-split">
                        <span class="icon"><i class="fas fa-save"></i></span>
                        <span class="text">Salvar Banner</span>
                    </button>
                    <a href="ads.php" class="btn btn-secondary" style="margin-left:8px;">Cancelar</a>
                </div>
            </form>
        </div>
    </div>

<?php elseif (isset($_GET['update'])): ?>

    <!-- ── Formulário: Editar Banner ── -->
    <h1 class="h3 mb-4">
        <i class="fas fa-edit mr-2" style="color:var(--accent-violet);"></i>Editar Banner
    </h1>

    <div class="card shadow mb-4">
        <div class="card-header">
            <h6 class="m-0 font-weight-bold">
                <i class="fas fa-pencil-alt mr-2"></i>Editar Banner #<?= (int)$_GET['update'] ?>
            </h6>
        </div>
        <div class="card-body">
            <form method="post">
                <input type="hidden" name="id" value="<?= (int)$_GET['update'] ?>">
                <div class="form-group">
                    <label>Nome do Banner</label>
                    <input type="text" name="title" class="form-control"
                           value="<?= htmlspecialchars($rowU['title'] ?? '') ?>" required>
                </div>
                <div class="form-group">
                    <label>Link da Imagem <small style="color:var(--text-muted);">(GIF, PNG, JPG, SVG, MP4)</small></label>
                    <input type="url" class="form-control" name="url"
                           value="<?= htmlspecialchars($rowU['url'] ?? '') ?>" required>
                </div>
                <?php
                $previewUrl = $rowU['url'] ?? '';
                if ($previewUrl): ?>
                <div class="form-group">
                    <label>Pré-visualização atual</label><br>
                    <?php $ext = strtolower(pathinfo($previewUrl, PATHINFO_EXTENSION));
                    if (in_array($ext, ['mp4', 'webm', 'ogg'])): ?>
                        <video src="<?= htmlspecialchars($previewUrl) ?>" width="180" controls muted loop
                               style="border-radius:8px;border:1px solid var(--border);"></video>
                    <?php else: ?>
                        <img src="<?= htmlspecialchars($previewUrl) ?>" width="180"
                             style="border-radius:8px;border:1px solid var(--border);">
                    <?php endif; ?>
                </div>
                <?php endif; ?>
                <div style="display:flex;gap:10px;">
                    <button type="submit" name="submitU" class="btn btn-primary btn-icon-split">
                        <span class="icon"><i class="fas fa-save"></i></span>
                        <span class="text">Salvar Alterações</span>
                    </button>
                    <a href="ads.php" class="btn btn-secondary" style="margin-left:8px;">Cancelar</a>
                </div>
            </form>
        </div>
    </div>

<?php else: ?>

    <!-- ── Lista de Banners ── -->
    <div class="d-flex align-items-center justify-content-between mb-4">
        <h1 class="h3 m-0">
            <i class="fas fa-images mr-2" style="color:var(--accent-violet);"></i>Banners Manuais
        </h1>
        <a href="ads.php?create" class="btn btn-primary btn-icon-split">
            <span class="icon"><i class="fas fa-plus"></i></span>
            <span class="text">Novo Banner</span>
        </a>
    </div>

    <div class="card shadow mb-4">
        <div class="card-header">
            <h6 class="m-0 font-weight-bold">
                <i class="fas fa-list mr-2"></i>Banners cadastrados
            </h6>
        </div>
        <div class="card-body p-0">
            <div class="table-responsive">
                <table class="table table-striped mb-0">
                    <thead>
                        <tr>
                            <th>ID</th>
                            <th>Nome</th>
                            <th>Link</th>
                            <th>Amostra</th>
                            <th style="text-align:center;">Ações</th>
                        </tr>
                    </thead>
                    <tbody>
                    <?php
                    $hasRows = false;
                    while ($row = $res->fetchArray()):
                        $hasRows = true;
                        $url = $row['url'];
                        $ext = strtolower(pathinfo($url, PATHINFO_EXTENSION));
                        $isVideo = in_array($ext, ['mp4', 'webm', 'ogg']);
                    ?>
                        <tr>
                            <td style="width:50px;"><?= $row['id'] ?></td>
                            <td>
                                <?php if ($isVideo): ?>
                                    <span class="badge badge-warning">VIDEO</span>
                                <?php endif; ?>
                                <?= htmlspecialchars($row['title']) ?>
                            </td>
                            <td style="max-width:220px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">
                                <a href="<?= htmlspecialchars($url) ?>" target="_blank"
                                   style="color:var(--text-muted);font-size:12px;" title="<?= htmlspecialchars($url) ?>">
                                    <?= htmlspecialchars($url) ?>
                                </a>
                            </td>
                            <td style="width:120px;">
                                <?php if ($isVideo): ?>
                                    <video src="<?= htmlspecialchars($url) ?>" width="100" controls muted loop
                                           style="border-radius:6px;"></video>
                                <?php elseif (in_array($ext, ['jpg','jpeg','png','gif','svg','webp'])): ?>
                                    <img src="<?= htmlspecialchars($url) ?>" width="100"
                                         style="border-radius:6px;border:1px solid var(--border);"
                                         onerror="this.style.display='none'">
                                <?php else: ?>
                                    <span style="color:var(--text-muted);font-size:12px;">—</span>
                                <?php endif; ?>
                            </td>
                            <td style="text-align:center;white-space:nowrap;">
                                <a class="btn btn-icon" href="ads.php?update=<?= $row['id'] ?>" title="Editar">
                                    <i class="fas fa-pencil-alt" style="color:#a78bfa;font-size:16px;"></i>
                                </a>
                                <a class="btn btn-icon" href="#"
                                   data-href="ads.php?delete=<?= $row['id'] ?>"
                                   data-toggle="modal" data-target="#confirm-delete" title="Apagar">
                                    <i class="fas fa-trash" style="color:#f87171;font-size:16px;"></i>
                                </a>
                            </td>
                        </tr>
                    <?php endwhile; ?>
                    <?php if (!$hasRows): ?>
                        <tr>
                            <td colspan="5" style="text-align:center;padding:40px;color:var(--text-muted);">
                                <i class="fas fa-images" style="font-size:32px;opacity:0.3;display:block;margin-bottom:10px;"></i>
                                Nenhum banner cadastrado ainda.
                            </td>
                        </tr>
                    <?php endif; ?>
                    </tbody>
                </table>
            </div>
        </div>
    </div>

<?php endif; ?>
</div>

<?php include 'includes/footer.php'; ?>
<script>
$('#confirm-delete').on('show.bs.modal', function(e) {
    $(this).find('.btn-ok').attr('href', $(e.relatedTarget).data('href'));
});
</script>
</body>
</html>
