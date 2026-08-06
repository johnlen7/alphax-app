<?php
session_start();
if (!isset($_SESSION['id']) || empty($_SESSION['admin'])) {
    header("Location: login.php");
    exit();
}

ini_set("display_errors", "0");
ini_set("display_startup_errors", "0");
error_reporting(E_ERROR | E_PARSE);

$db = new SQLite3("./api/.ansdb.db");
require_once __DIR__ . "/includes/dns_schema.php";
dns_ensure_schema($db);

$id = isset($_GET['id']) ? (int) $_GET['id'] : 0;
if ($id <= 0) {
    header("Location: dns_servers.php");
    exit();
}

$error = '';
$success = '';

$stmt = $db->prepare("SELECT * FROM dns_servers WHERE id = :id");
$stmt->bindValue(':id', $id, SQLITE3_INTEGER);
$res = $stmt->execute();
$row = $res ? $res->fetchArray(SQLITE3_ASSOC) : null;

if (!$row) {
    header("Location: dns_servers.php");
    exit();
}

$row = array_merge([
    'codigo' => '',
    'name' => '',
    'dns_url' => '',
    'dns_port' => '',
    'default_username' => '',
    'default_password' => '',
    'epg_url' => '',
    'max_connections' => 0,
    'trial_days' => 365,
    'active' => 1,
    'is_default' => 0
], $row);

if (isset($_POST['submit'])) {
    $codigo = strtoupper(trim((string) ($_POST['codigo'] ?? '')));
    $name = trim((string) ($_POST['name'] ?? ''));
    $dnsUrl = trim((string) ($_POST['dns_url'] ?? ''));
    $dnsPort = trim((string) ($_POST['dns_port'] ?? ''));
    $defaultUser = trim((string) ($_POST['default_username'] ?? ''));
    $defaultPass = trim((string) ($_POST['default_password'] ?? ''));
    $epgUrl = trim((string) ($_POST['epg_url'] ?? ''));
    $maxConn = max(0, (int) ($_POST['max_connections'] ?? 0));
    $trialDays = max(1, min(3650, (int) ($_POST['trial_days'] ?? 365)));
    $active = isset($_POST['active']) ? (int) $_POST['active'] : 1;
    $active = $active === 0 ? 0 : 1;
    $isDefault = isset($_POST['is_default']) ? 1 : 0;
    $migrateLinked = isset($_POST['migrate_linked']) ? 1 : 0;

    if ($codigo === '' || $name === '' || $dnsUrl === '') {
        $error = 'Codigo, Nome e DNS URL sao obrigatorios.';
    } else {
        $stmtCheck = $db->prepare("SELECT COUNT(*) as count FROM dns_servers WHERE codigo = :codigo AND id != :id");
        $stmtCheck->bindValue(':codigo', $codigo, SQLITE3_TEXT);
        $stmtCheck->bindValue(':id', $id, SQLITE3_INTEGER);
        $checkRes = $stmtCheck->execute();
        $exists = (int) ($checkRes->fetchArray(SQLITE3_ASSOC)['count'] ?? 0) > 0;

        if ($exists) {
            $error = 'Este codigo ja esta em uso por outro servidor.';
        } else {
            $oldCodigo = (string) $row['codigo'];
            $oldBase = dns_build_server_base_from_row($row);
            $oldDnsUrlRaw = rtrim((string) $row['dns_url'], '/');

            if ($isDefault) {
                $db->exec("UPDATE dns_servers SET is_default = 0");
            }

            $stmtUpdate = $db->prepare("
                UPDATE dns_servers
                SET codigo = :codigo,
                    name = :name,
                    dns_url = :dns_url,
                    dns_port = :dns_port,
                    default_username = :default_username,
                    default_password = :default_password,
                    epg_url = :epg_url,
                    max_connections = :max_conn,
                    trial_days = :trial_days,
                    active = :active,
                    is_default = :is_default
                WHERE id = :id
            ");
            $stmtUpdate->bindValue(':codigo', $codigo, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':name', $name, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':dns_url', $dnsUrl, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':dns_port', $dnsPort, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':default_username', $defaultUser, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':default_password', $defaultPass, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':epg_url', $epgUrl, SQLITE3_TEXT);
            $stmtUpdate->bindValue(':max_conn', $maxConn, SQLITE3_INTEGER);
            $stmtUpdate->bindValue(':trial_days', $trialDays, SQLITE3_INTEGER);
            $stmtUpdate->bindValue(':active', $active, SQLITE3_INTEGER);
            $stmtUpdate->bindValue(':is_default', $isDefault, SQLITE3_INTEGER);
            $stmtUpdate->bindValue(':id', $id, SQLITE3_INTEGER);
            $stmtUpdate->execute();

            $newRow = [
                'dns_url' => $dnsUrl,
                'dns_port' => $dnsPort
            ];
            $newBase = dns_build_server_base_from_row($newRow);

            if ($oldCodigo !== $codigo) {
                $stmtSyncCode = $db->prepare("UPDATE ibo SET dns_codigo = :new WHERE dns_codigo = :old");
                $stmtSyncCode->bindValue(':new', $codigo, SQLITE3_TEXT);
                $stmtSyncCode->bindValue(':old', $oldCodigo, SQLITE3_TEXT);
                $stmtSyncCode->execute();
            }

            if ($migrateLinked) {
                $stmtMigrate = $db->prepare("
                    UPDATE ibo
                    SET dns = :new_dns,
                        dns_codigo = :new_codigo,
                        epg_url = CASE WHEN :new_epg <> '' THEN :new_epg ELSE epg_url END,
                        url = CASE
                            WHEN url IS NOT NULL AND url <> '' THEN REPLACE(REPLACE(url, :old_dns, :new_dns), :old_dns_raw, :new_dns)
                            ELSE url
                        END
                    WHERE dns_codigo = :old_codigo
                       OR dns = :old_dns
                       OR dns = :old_dns_raw
                       OR url LIKE :old_like
                       OR url LIKE :old_like_raw
                ");
                $stmtMigrate->bindValue(':new_dns', $newBase, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':new_codigo', $codigo, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':new_epg', $epgUrl, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':old_dns', $oldBase, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':old_dns_raw', $oldDnsUrlRaw, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':old_codigo', $oldCodigo, SQLITE3_TEXT);
                $stmtMigrate->bindValue(':old_like', $oldBase . '/%', SQLITE3_TEXT);
                $stmtMigrate->bindValue(':old_like_raw', $oldDnsUrlRaw . '/%', SQLITE3_TEXT);
                $stmtMigrate->execute();
                $affected = (int) $db->querySingle("SELECT changes()");
                $success = "Servidor atualizado e $affected usuario(s) migrado(s).";
            } else {
                $success = "Servidor DNS atualizado com sucesso.";
            }

            if ($isDefault === 0) {
                $defaultCount = (int) $db->querySingle("SELECT COUNT(*) FROM dns_servers WHERE active = 1 AND is_default = 1");
                if ($defaultCount === 0 && $active === 1) {
                    $db->exec("UPDATE dns_servers SET is_default = 1 WHERE id = $id");
                }
            }

            $row = [
                'codigo' => $codigo,
                'name' => $name,
                'dns_url' => $dnsUrl,
                'dns_port' => $dnsPort,
                'default_username' => $defaultUser,
                'default_password' => $defaultPass,
                'epg_url' => $epgUrl,
                'max_connections' => $maxConn,
                'trial_days' => $trialDays,
                'active' => $active,
                'is_default' => $isDefault
            ];
        }
    }
}

include "includes/header.php";
?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800">Editar Servidor DNS</h1>

    <?php if ($error !== ''): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error) ?></div>
    <?php endif; ?>
    <?php if ($success !== ''): ?>
        <div class="alert alert-success"><?= htmlspecialchars($success) ?></div>
    <?php endif; ?>

    <div class="card border-left-primary shadow h-100 card shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-server"></i> Dados do Servidor #<?= $id ?></h6>
        </div>
        <div class="card-body">
            <form method="post">
                <div class="row">
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Codigo de Ativacao *</strong></label>
                            <input type="text" name="codigo" class="form-control" value="<?= htmlspecialchars((string) ($row['codigo'] ?? '')) ?>" required style="text-transform: uppercase;">
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Nome do Servidor *</strong></label>
                            <input type="text" name="name" class="form-control" value="<?= htmlspecialchars((string) ($row['name'] ?? '')) ?>" required>
                        </div>
                    </div>
                </div>

                <div class="row">
                    <div class="col-md-8">
                        <div class="form-group">
                            <label><strong>DNS / URL do Servidor Xtream *</strong></label>
                            <input type="text" name="dns_url" class="form-control" value="<?= htmlspecialchars((string) ($row['dns_url'] ?? '')) ?>" required>
                        </div>
                    </div>
                    <div class="col-md-4">
                        <div class="form-group">
                            <label><strong>Porta</strong></label>
                            <input type="text" name="dns_port" class="form-control" value="<?= htmlspecialchars((string) ($row['dns_port'] ?? '')) ?>">
                        </div>
                    </div>
                </div>

                <div class="row">
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Usuario Padrao (Xtream)</strong></label>
                            <input type="text" name="default_username" class="form-control" value="<?= htmlspecialchars((string) ($row['default_username'] ?? '')) ?>">
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Senha Padrao (Xtream)</strong></label>
                            <input type="text" name="default_password" class="form-control" value="<?= htmlspecialchars((string) ($row['default_password'] ?? '')) ?>">
                        </div>
                    </div>
                </div>

                <div class="form-group">
                    <label><strong>EPG URL</strong></label>
                    <input type="text" name="epg_url" class="form-control" value="<?= htmlspecialchars((string) ($row['epg_url'] ?? '')) ?>">
                </div>

                <div class="row">
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Max Conexoes</strong></label>
                            <input type="number" name="max_connections" class="form-control" value="<?= max(0, (int) ($row['max_connections'] ?? 0)) ?>" min="0">
                            <small class="text-muted">0 = Ilimitado</small>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Dias de Ativacao</strong></label>
                            <input type="number" name="trial_days" class="form-control" value="<?= max(1, (int) ($row['trial_days'] ?? 365)) ?>" min="1" max="3650">
                            <small class="text-muted">365 = 1 ano</small>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Status</strong></label>
                            <select name="active" class="form-control">
                                <option value="1" <?= !empty($row['active']) ? 'selected' : '' ?>>Ativo</option>
                                <option value="0" <?= empty($row['active']) ? 'selected' : '' ?>>Inativo</option>
                            </select>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>DNS Padrao</strong></label>
                            <div class="custom-control custom-switch mt-2">
                                <input type="checkbox" class="custom-control-input" id="isDefault" name="is_default" value="1" <?= !empty($row['is_default']) ? 'checked' : '' ?>>
                                <label class="custom-control-label" for="isDefault">Padrao</label>
                            </div>
                        </div>
                    </div>
                </div>

                <div class="form-group">
                    <div class="custom-control custom-switch">
                        <input type="checkbox" class="custom-control-input" id="migrateLinked" name="migrate_linked" value="1">
                        <label class="custom-control-label" for="migrateLinked">Migrar usuarios vinculados para este DNS (codigo, dns e url)</label>
                    </div>
                </div>

                <button class="btn btn-primary btn-icon-split" name="submit" type="submit">
                    <span class="icon text-white-50"><i class="fas fa-save"></i></span>
                    <span class="text">Salvar Alteracoes</span>
                </button>
                &nbsp;
                <a class="btn btn-secondary" href="dns_servers.php">Cancelar</a>
            </form>
        </div>
    </div>
</div>

<br><br><br>
<?php include "includes/footer.php"; ?>
</body>
</html>
