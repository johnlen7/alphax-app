<?php

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);
session_start();

require_once __DIR__ . '/includes/panel_bootstrap.php';
panel_bootstrap(__DIR__);

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id_store = (int) $_SESSION['id'];
$isAdmin = !empty($_SESSION['admin']);

if ($isAdmin) {
    header("Location: users.php");
    exit();
}

$dbUsers = new SQLite3("./api/.anspanel.db");
$dbAns = new SQLite3("./api/.ansdb.db");

function active_mac_count(SQLite3 $dbAns, int $userId): int
{
    return (int) $dbAns->querySingle(
        "SELECT COUNT(*) FROM ibo WHERE id_user = $userId AND active = 1 AND expire_date > date('now')"
    );
}

function get_top_reseller_row(SQLite3 $dbUsers, int $userId): ?array
{
    $row = $dbUsers->querySingle(
        "SELECT id, NAME, USERNAME, mac_amount, parent_user_id, store_type, ADMIN FROM USERS WHERE id = $userId",
        true
    );
    return $row ?: null;
}

$currentUser = get_top_reseller_row($dbUsers, $id_store);
if (!$currentUser) {
    header("Location: logout.php");
    exit();
}

$parentUserId = (int) ($currentUser['parent_user_id'] ?? 0);
if ($parentUserId > 0 || !empty($currentUser['ADMIN'])) {
    header("Location: users.php");
    exit();
}

$alerts = [];
$success = '';

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (isset($_POST['create_subreseller'])) {
        $name = trim((string) ($_POST['name'] ?? ''));
        $username = trim((string) ($_POST['username'] ?? ''));
        $password = trim((string) ($_POST['password'] ?? ''));
        $macAmount = (int) ($_POST['mac_amount'] ?? 0);

        if ($name === '' || $username === '' || $password === '') {
            $alerts[] = "Preencha nome, usuario e senha.";
        } elseif ($macAmount < 1) {
            $alerts[] = "Informe um credito valido (minimo 1).";
        } else {
            $stmtUserExists = $dbUsers->prepare("SELECT COUNT(*) AS total FROM USERS WHERE lower(USERNAME) = lower(:username)");
            $stmtUserExists->bindValue(':username', $username, SQLITE3_TEXT);
            $existsRes = $stmtUserExists->execute();
            $existsRow = $existsRes ? $existsRes->fetchArray(SQLITE3_ASSOC) : null;
            $usernameExists = (int) ($existsRow['total'] ?? 0) > 0;

            if ($usernameExists) {
                $alerts[] = "Usuario ja existe.";
            } else {
                $dbUsers->exec("BEGIN IMMEDIATE");

                $parentCredits = (int) $dbUsers->querySingle("SELECT mac_amount FROM USERS WHERE id = $id_store");
                $parentActive = active_mac_count($dbAns, $id_store);
                $parentAvailable = max(0, $parentCredits - $parentActive);

                if ($macAmount > $parentAvailable) {
                    $dbUsers->exec("ROLLBACK");
                    $alerts[] = "Creditos insuficientes. Disponivel: $parentAvailable.";
                } else {
                    $ok = true;

                    $stmtDebit = $dbUsers->prepare("UPDATE USERS SET mac_amount = mac_amount - :amount WHERE id = :id");
                    $stmtDebit->bindValue(':amount', $macAmount, SQLITE3_INTEGER);
                    $stmtDebit->bindValue(':id', $id_store, SQLITE3_INTEGER);
                    $debitRes = $stmtDebit->execute();
                    if (!$debitRes) {
                        $ok = false;
                    }

                    if ($ok) {
                        $parentStoreType = (int) ($currentUser['store_type'] ?? 1);
                        $stmtCreate = $dbUsers->prepare("
                            INSERT INTO USERS(NAME, USERNAME, PASSWORD, LOGO, ADMIN, store_type, mac_amount, parent_user_id)
                            VALUES(:name, :username, :password, 'img/logo.png', 0, :store_type, :mac_amount, :parent_user_id)
                        ");
                        $stmtCreate->bindValue(':store_type', $parentStoreType, SQLITE3_INTEGER);
                        $stmtCreate->bindValue(':name', $name, SQLITE3_TEXT);
                        $stmtCreate->bindValue(':username', $username, SQLITE3_TEXT);
                        $stmtCreate->bindValue(':password', $password, SQLITE3_TEXT);
                        $stmtCreate->bindValue(':mac_amount', $macAmount, SQLITE3_INTEGER);
                        $stmtCreate->bindValue(':parent_user_id', $id_store, SQLITE3_INTEGER);
                        $createRes = $stmtCreate->execute();
                        if (!$createRes) {
                            $ok = false;
                        }
                    }

                    if ($ok) {
                        $dbUsers->exec("COMMIT");
                        $success = "Subrevendedor criado com sucesso.";
                    } else {
                        $dbUsers->exec("ROLLBACK");
                        $alerts[] = "Falha ao criar subrevendedor.";
                    }
                }
            }
        }
    } elseif (isset($_POST['transfer_credit'])) {
        $childId = (int) ($_POST['child_id'] ?? 0);
        $amount = (int) ($_POST['transfer_amount'] ?? 0);

        if ($childId < 1 || $amount < 1) {
            $alerts[] = "Selecione o subrevendedor e informe o credito.";
        } else {
            $stmtChild = $dbUsers->prepare("
                SELECT id, NAME
                FROM USERS
                WHERE id = :id
                  AND (ADMIN != 1 OR ADMIN IS NULL)
                  AND parent_user_id = :parent_id
            ");
            $stmtChild->bindValue(':id', $childId, SQLITE3_INTEGER);
            $stmtChild->bindValue(':parent_id', $id_store, SQLITE3_INTEGER);
            $childRes = $stmtChild->execute();
            $childRow = $childRes ? $childRes->fetchArray(SQLITE3_ASSOC) : null;

            if (!$childRow) {
                $alerts[] = "Subrevendedor invalido para esta revenda.";
            } else {
                $dbUsers->exec("BEGIN IMMEDIATE");

                $parentCredits = (int) $dbUsers->querySingle("SELECT mac_amount FROM USERS WHERE id = $id_store");
                $parentActive = active_mac_count($dbAns, $id_store);
                $parentAvailable = max(0, $parentCredits - $parentActive);

                if ($amount > $parentAvailable) {
                    $dbUsers->exec("ROLLBACK");
                    $alerts[] = "Creditos insuficientes. Disponivel: $parentAvailable.";
                } else {
                    $ok = true;

                    $stmtDebit = $dbUsers->prepare("UPDATE USERS SET mac_amount = mac_amount - :amount WHERE id = :id");
                    $stmtDebit->bindValue(':amount', $amount, SQLITE3_INTEGER);
                    $stmtDebit->bindValue(':id', $id_store, SQLITE3_INTEGER);
                    $debitRes = $stmtDebit->execute();
                    if (!$debitRes) {
                        $ok = false;
                    }

                    if ($ok) {
                        $stmtCredit = $dbUsers->prepare("UPDATE USERS SET mac_amount = mac_amount + :amount WHERE id = :id");
                        $stmtCredit->bindValue(':amount', $amount, SQLITE3_INTEGER);
                        $stmtCredit->bindValue(':id', $childId, SQLITE3_INTEGER);
                        $creditRes = $stmtCredit->execute();
                        if (!$creditRes) {
                            $ok = false;
                        }
                    }

                    if ($ok) {
                        $dbUsers->exec("COMMIT");
                        $success = "Credito transferido com sucesso.";
                    } else {
                        $dbUsers->exec("ROLLBACK");
                        $alerts[] = "Falha ao transferir credito.";
                    }
                }
            }
        }
    }
}

$currentUser = get_top_reseller_row($dbUsers, $id_store);
$parentCredits = (int) ($currentUser['mac_amount'] ?? 0);
$parentActive = active_mac_count($dbAns, $id_store);
$parentAvailable = max(0, $parentCredits - $parentActive);

$usageMap = [];
$usageRes = $dbAns->query("SELECT id_user, COUNT(*) AS used_count FROM ibo WHERE active = 1 AND expire_date > date('now') GROUP BY id_user");
while ($usageRes && ($usageRow = $usageRes->fetchArray(SQLITE3_ASSOC))) {
    $usageMap[(int) $usageRow['id_user']] = (int) $usageRow['used_count'];
}

$children = [];
$childrenRes = $dbUsers->query("
    SELECT id, NAME, USERNAME, mac_amount
    FROM USERS
    WHERE (ADMIN != 1 OR ADMIN IS NULL)
      AND parent_user_id = $id_store
    ORDER BY id DESC
");
while ($childrenRes && ($child = $childrenRes->fetchArray(SQLITE3_ASSOC))) {
    $childId = (int) $child['id'];
    $used = (int) ($usageMap[$childId] ?? 0);
    $total = (int) ($child['mac_amount'] ?? 0);
    $child['used_count'] = $used;
    $child['available_count'] = $total - $used;
    $children[] = $child;
}

$storeType = (int) ($currentUser['store_type'] ?? 1);
include ($storeType === 2) ? "includes/header_mac.php" : "includes/header.php";
?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800">Subrevendedores</h1>
    <p class="mb-4">Crie subrevendedores e distribua os creditos que voce recebeu do admin.</p>

    <?php if ($success !== ''): ?>
        <div class="alert alert-success"><?= htmlspecialchars($success) ?></div>
    <?php endif; ?>

    <?php foreach ($alerts as $alert): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($alert) ?></div>
    <?php endforeach; ?>

    <div class="row mb-4">
        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Creditos Totais</div>
                    <div class="h5 mb-1"><?= (int) $parentCredits ?></div>
                </div>
            </div>
        </div>

        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-success shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Creditos Em Uso</div>
                    <div class="h5 mb-1"><?= (int) $parentActive ?></div>
                </div>
            </div>
        </div>

        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-warning shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Creditos Disponiveis</div>
                    <div class="h5 mb-1"><?= (int) $parentAvailable ?></div>
                </div>
            </div>
        </div>
    </div>

    <div class="row">
        <div class="col-xl-6 col-lg-6 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-header py-3">
                    <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-user-plus"></i> Criar Subrevendedor</h6>
                </div>
                <div class="card-body">
                    <form method="post">
                        <div class="form-group">
                            <label for="name"><strong>Nome</strong></label>
                            <input class="form-control" type="text" id="name" name="name" required>
                        </div>
                        <div class="form-group">
                            <label for="username"><strong>Usuario</strong></label>
                            <input class="form-control" type="text" id="username" name="username" required>
                        </div>
                        <div class="form-group">
                            <label for="password"><strong>Senha</strong></label>
                            <input class="form-control" type="password" id="password" name="password" required>
                        </div>
                        <div class="form-group">
                            <label for="mac_amount"><strong>Creditos Iniciais</strong></label>
                            <input class="form-control" type="number" id="mac_amount" name="mac_amount" min="1" value="1" required>
                        </div>
                        <button class="btn btn-success btn-icon-split" type="submit" name="create_subreseller">
                            <span class="icon text-white-50"><i class="fas fa-check"></i></span>
                            <span class="text">Criar</span>
                        </button>
                    </form>
                </div>
            </div>
        </div>

        <div class="col-xl-6 col-lg-6 mb-4">
            <div class="card border-left-info shadow h-100">
                <div class="card-header py-3">
                    <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-coins"></i> Transferir Creditos</h6>
                </div>
                <div class="card-body">
                    <form method="post">
                        <div class="form-group">
                            <label for="child_id"><strong>Subrevendedor</strong></label>
                            <select class="form-control" id="child_id" name="child_id" required>
                                <option value="">Selecione</option>
                                <?php foreach ($children as $child): ?>
                                    <option value="<?= (int) $child['id'] ?>">
                                        <?= htmlspecialchars($child['NAME']) ?> (ID <?= (int) $child['id'] ?>)
                                    </option>
                                <?php endforeach; ?>
                            </select>
                        </div>
                        <div class="form-group">
                            <label for="transfer_amount"><strong>Creditos</strong></label>
                            <input class="form-control" type="number" id="transfer_amount" name="transfer_amount" min="1" value="1" required>
                        </div>
                        <button class="btn btn-primary btn-icon-split" type="submit" name="transfer_credit" <?= count($children) === 0 ? 'disabled' : '' ?>>
                            <span class="icon text-white-50"><i class="fas fa-arrow-right"></i></span>
                            <span class="text">Transferir</span>
                        </button>
                        <?php if (count($children) === 0): ?>
                            <div class="mt-2 text-muted">Crie um subrevendedor antes de transferir.</div>
                        <?php endif; ?>
                    </form>
                </div>
            </div>
        </div>
    </div>

    <div class="card shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-users"></i> Meus Subrevendedores</h6>
        </div>
        <div class="card-body">
            <?php if (count($children) === 0): ?>
                <div class="text-muted">Nenhum subrevendedor cadastrado.</div>
            <?php else: ?>
                <div class="table-responsive">
                    <table class="table table-striped table-sm">
                        <thead class="text-primary">
                            <tr>
                                <th>ID</th>
                                <th>Nome</th>
                                <th>Usuario</th>
                                <th>Creditos Totais</th>
                                <th>Em Uso</th>
                                <th>Disponiveis</th>
                            </tr>
                        </thead>
                        <tbody>
                            <?php foreach ($children as $child): ?>
                                <tr>
                                    <td><?= (int) $child['id'] ?></td>
                                    <td><?= htmlspecialchars((string) $child['NAME']) ?></td>
                                    <td><?= htmlspecialchars((string) $child['USERNAME']) ?></td>
                                    <td><?= (int) $child['mac_amount'] ?></td>
                                    <td><?= (int) $child['used_count'] ?></td>
                                    <td><?= (int) $child['available_count'] ?></td>
                                </tr>
                            <?php endforeach; ?>
                        </tbody>
                    </table>
                </div>
            <?php endif; ?>
        </div>
    </div>
</div>

<?php
$dbUsers->close();
$dbAns->close();
include "includes/footer.php";
?>
