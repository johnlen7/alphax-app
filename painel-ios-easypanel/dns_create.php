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

$error = '';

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

    if ($codigo === '' || $name === '' || $dnsUrl === '') {
        $error = 'Codigo, Nome e DNS URL sao obrigatorios.';
    } else {
        $stmt = $db->prepare("SELECT COUNT(*) as count FROM dns_servers WHERE codigo = :codigo");
        $stmt->bindValue(':codigo', $codigo, SQLITE3_TEXT);
        $res = $stmt->execute();
        $exists = (int) ($res->fetchArray(SQLITE3_ASSOC)['count'] ?? 0) > 0;

        if ($exists) {
            $error = 'Este codigo ja esta em uso. Escolha outro.';
        } else {
            if ($isDefault) {
                $db->exec("UPDATE dns_servers SET is_default = 0");
            }

            $stmt = $db->prepare("
                INSERT INTO dns_servers
                (codigo, name, dns_url, dns_port, default_username, default_password, epg_url, max_connections, trial_days, active, is_default)
                VALUES
                (:codigo, :name, :dns_url, :dns_port, :default_username, :default_password, :epg_url, :max_conn, :trial_days, :active, :is_default)
            ");
            $stmt->bindValue(':codigo', $codigo, SQLITE3_TEXT);
            $stmt->bindValue(':name', $name, SQLITE3_TEXT);
            $stmt->bindValue(':dns_url', $dnsUrl, SQLITE3_TEXT);
            $stmt->bindValue(':dns_port', $dnsPort, SQLITE3_TEXT);
            $stmt->bindValue(':default_username', $defaultUser, SQLITE3_TEXT);
            $stmt->bindValue(':default_password', $defaultPass, SQLITE3_TEXT);
            $stmt->bindValue(':epg_url', $epgUrl, SQLITE3_TEXT);
            $stmt->bindValue(':max_conn', $maxConn, SQLITE3_INTEGER);
            $stmt->bindValue(':trial_days', $trialDays, SQLITE3_INTEGER);
            $stmt->bindValue(':active', $active, SQLITE3_INTEGER);
            $stmt->bindValue(':is_default', $isDefault, SQLITE3_INTEGER);
            $stmt->execute();

            if ($isDefault === 0) {
                $defaultCount = (int) $db->querySingle("SELECT COUNT(*) FROM dns_servers WHERE active = 1 AND is_default = 1");
                if ($defaultCount === 0 && $active === 1) {
                    $newId = (int) $db->querySingle("SELECT last_insert_rowid()");
                    if ($newId > 0) {
                        $db->exec("UPDATE dns_servers SET is_default = 1 WHERE id = $newId");
                    }
                }
            }

            header("Location: dns_servers.php");
            exit();
        }
    }
}

$suggestedCode = strtoupper(substr(md5(uniqid((string) rand(), true)), 0, 6));

include "includes/header.php";
?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800">Adicionar Servidor DNS</h1>

    <?php if ($error !== ''): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error) ?></div>
    <?php endif; ?>

    <div class="card border-left-primary shadow h-100 card shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-server"></i> Dados do Servidor</h6>
        </div>
        <div class="card-body">
            <form method="post">
                <div class="row">
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Codigo de Ativacao *</strong></label>
                            <input
                                type="text"
                                name="codigo"
                                class="form-control"
                                value="<?= isset($_POST['codigo']) ? htmlspecialchars((string) $_POST['codigo']) : $suggestedCode ?>"
                                placeholder="Ex: ABC123"
                                required
                                style="text-transform: uppercase;"
                            >
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Nome do Servidor *</strong></label>
                            <input
                                type="text"
                                name="name"
                                class="form-control"
                                value="<?= isset($_POST['name']) ? htmlspecialchars((string) $_POST['name']) : '' ?>"
                                placeholder="Ex: Servidor Principal"
                                required
                            >
                        </div>
                    </div>
                </div>

                <div class="row">
                    <div class="col-md-8">
                        <div class="form-group">
                            <label><strong>DNS / URL do Servidor Xtream *</strong></label>
                            <input
                                type="text"
                                name="dns_url"
                                class="form-control"
                                value="<?= isset($_POST['dns_url']) ? htmlspecialchars((string) $_POST['dns_url']) : '' ?>"
                                placeholder="Ex: http://seuservidor.com"
                                required
                            >
                        </div>
                    </div>
                    <div class="col-md-4">
                        <div class="form-group">
                            <label><strong>Porta</strong></label>
                            <input
                                type="text"
                                name="dns_port"
                                class="form-control"
                                value="<?= isset($_POST['dns_port']) ? htmlspecialchars((string) $_POST['dns_port']) : '' ?>"
                                placeholder="Ex: 8080"
                            >
                        </div>
                    </div>
                </div>

                <div class="row">
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Usuario Padrao (Xtream)</strong></label>
                            <input
                                type="text"
                                name="default_username"
                                class="form-control"
                                value="<?= isset($_POST['default_username']) ? htmlspecialchars((string) $_POST['default_username']) : '' ?>"
                            >
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="form-group">
                            <label><strong>Senha Padrao (Xtream)</strong></label>
                            <input
                                type="text"
                                name="default_password"
                                class="form-control"
                                value="<?= isset($_POST['default_password']) ? htmlspecialchars((string) $_POST['default_password']) : '' ?>"
                            >
                        </div>
                    </div>
                </div>

                <div class="form-group">
                    <label><strong>EPG URL</strong></label>
                    <input
                        type="text"
                        name="epg_url"
                        class="form-control"
                        value="<?= isset($_POST['epg_url']) ? htmlspecialchars((string) $_POST['epg_url']) : '' ?>"
                    >
                </div>

                <div class="row">
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Max Conexoes</strong></label>
                            <input
                                type="number"
                                name="max_connections"
                                class="form-control"
                                value="<?= isset($_POST['max_connections']) ? max(0, (int) $_POST['max_connections']) : 0 ?>"
                                min="0"
                            >
                            <small class="text-muted">0 = Ilimitado</small>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Dias de Ativacao</strong></label>
                            <input
                                type="number"
                                name="trial_days"
                                class="form-control"
                                value="<?= isset($_POST['trial_days']) ? max(1, (int) $_POST['trial_days']) : 365 ?>"
                                min="1"
                                max="3650"
                            >
                            <small class="text-muted">365 = 1 ano</small>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>Status</strong></label>
                            <select name="active" class="form-control">
                                <?php $statusPost = isset($_POST['active']) ? (int) $_POST['active'] : 1; ?>
                                <option value="1" <?= $statusPost === 1 ? 'selected' : '' ?>>Ativo</option>
                                <option value="0" <?= $statusPost === 0 ? 'selected' : '' ?>>Inativo</option>
                            </select>
                        </div>
                    </div>
                    <div class="col-md-3">
                        <div class="form-group">
                            <label><strong>DNS Padrao</strong></label>
                            <div class="custom-control custom-switch mt-2">
                                <input
                                    type="checkbox"
                                    class="custom-control-input"
                                    id="isDefault"
                                    name="is_default"
                                    value="1"
                                    <?= isset($_POST['is_default']) ? 'checked' : '' ?>
                                >
                                <label class="custom-control-label" for="isDefault">Padrao</label>
                            </div>
                        </div>
                    </div>
                </div>

                <button class="btn btn-success btn-icon-split" name="submit" type="submit">
                    <span class="icon text-white-50"><i class="fas fa-check"></i></span>
                    <span class="text">Salvar DNS</span>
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
