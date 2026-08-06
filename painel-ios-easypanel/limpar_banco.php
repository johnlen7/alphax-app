<?php
session_start();
if (!isset($_SESSION['id']) || !$_SESSION['admin']) {
    header("Location: login.php");
    exit();
}

$db    = new SQLite3("./api/.ansdb.db");
$dbPay = new SQLite3("./api/.payment_links.db");

$message = '';
$messageType = '';

if (isset($_POST['confirmar']) && $_POST['confirmar'] === 'LIMPAR') {

    $tables = [];

    if (!empty($_POST['limpar_ibo'])) {
        $db->exec("DELETE FROM ibo");
        $db->exec("DELETE FROM sqlite_sequence WHERE name='ibo'");
        $tables[] = 'Usuarios/MACs';
    }
    if (!empty($_POST['limpar_dns'])) {
        $db->exec("DELETE FROM dns_servers");
        $db->exec("DELETE FROM sqlite_sequence WHERE name='dns_servers'");
        $tables[] = 'Servidores DNS';
    }
    if (!empty($_POST['limpar_payment'])) {
        $dbPay->exec("DELETE FROM payment_links");
        $tables[] = 'Links de Pagamento';
    }

    if (empty($tables)) {
        $message = 'Nenhuma tabela selecionada.';
        $messageType = 'warning';
    } else {
        $message = 'Limpeza realizada: ' . implode(', ', $tables) . '. Admin preservado.';
        $messageType = 'success';
    }
}

// Contagens atuais
$cIbo  = $db->query("SELECT COUNT(*) as c FROM ibo")->fetchArray()['c'];
$cDns  = $db->query("SELECT COUNT(*) as c FROM dns_servers")->fetchArray()['c'];
$cPay  = $dbPay->query("SELECT COUNT(*) as c FROM payment_links")->fetchArray()['c'];

include "includes/header.php";
?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800"><i class="fas fa-trash-alt"></i> Limpar Banco de Dados</h1>
    <p class="text-muted mb-4">Remove todos os registros selecionados. O usuario administrador e preservado.</p>

    <?php if ($message): ?>
        <div class="alert alert-<?= $messageType ?>">
            <i class="fas fa-<?= $messageType === 'success' ? 'check-circle' : 'exclamation-triangle' ?>"></i>
            <?= htmlspecialchars($message) ?>
        </div>
    <?php endif; ?>

    <div class="row">

        <!-- Contadores -->
        <div class="col-md-4">
            <div class="card border-left-primary shadow mb-4">
                <div class="card-body py-3">
                    <div class="d-flex align-items-center">
                        <div class="mr-3"><i class="fas fa-users fa-2x" style="color:#9a49c5"></i></div>
                        <div>
                            <div style="font-size:0.75rem;font-weight:700;color:#9a49c5;text-transform:uppercase;letter-spacing:.08em">Usuarios / MACs</div>
                            <div style="font-size:1.8rem;font-weight:800;color:#1a1a2e"><?= $cIbo ?></div>
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <div class="col-md-4">
            <div class="card border-left-primary shadow mb-4">
                <div class="card-body py-3">
                    <div class="d-flex align-items-center">
                        <div class="mr-3"><i class="fas fa-server fa-2x" style="color:#9a49c5"></i></div>
                        <div>
                            <div style="font-size:0.75rem;font-weight:700;color:#9a49c5;text-transform:uppercase;letter-spacing:.08em">Servidores DNS</div>
                            <div style="font-size:1.8rem;font-weight:800;color:#1a1a2e"><?= $cDns ?></div>
                        </div>
                    </div>
                </div>
            </div>
        </div>

        <div class="col-md-4">
            <div class="card border-left-primary shadow mb-4">
                <div class="card-body py-3">
                    <div class="d-flex align-items-center">
                        <div class="mr-3"><i class="fas fa-link fa-2x" style="color:#9a49c5"></i></div>
                        <div>
                            <div style="font-size:0.75rem;font-weight:700;color:#9a49c5;text-transform:uppercase;letter-spacing:.08em">Links de Pagamento</div>
                            <div style="font-size:1.8rem;font-weight:800;color:#1a1a2e"><?= $cPay ?></div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <div class="card shadow mb-4">
        <div class="card-header">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-exclamation-triangle text-warning"></i> Selecione o que deseja limpar</h6>
        </div>
        <div class="card-body">

            <form method="post" onsubmit="return confirmarLimpeza()">

                <div class="row mb-4">
                    <div class="col-md-4">
                        <div class="custom-control custom-checkbox">
                            <input type="checkbox" class="custom-control-input" id="chk_ibo" name="limpar_ibo" value="1">
                            <label class="custom-control-label" for="chk_ibo" style="font-size:0.95rem;font-weight:600">
                                <i class="fas fa-users mr-1" style="color:#9a49c5"></i> Usuarios / MACs
                                <small class="d-block text-muted"><?= $cIbo ?> registros</small>
                            </label>
                        </div>
                    </div>
                    <div class="col-md-4">
                        <div class="custom-control custom-checkbox">
                            <input type="checkbox" class="custom-control-input" id="chk_dns" name="limpar_dns" value="1">
                            <label class="custom-control-label" for="chk_dns" style="font-size:0.95rem;font-weight:600">
                                <i class="fas fa-server mr-1" style="color:#9a49c5"></i> Servidores DNS
                                <small class="d-block text-muted"><?= $cDns ?> registros</small>
                            </label>
                        </div>
                    </div>
                    <div class="col-md-4">
                        <div class="custom-control custom-checkbox">
                            <input type="checkbox" class="custom-control-input" id="chk_pay" name="limpar_payment" value="1">
                            <label class="custom-control-label" for="chk_pay" style="font-size:0.95rem;font-weight:600">
                                <i class="fas fa-link mr-1" style="color:#9a49c5"></i> Links de Pagamento
                                <small class="d-block text-muted"><?= $cPay ?> registros</small>
                            </label>
                        </div>
                    </div>
                </div>

                <hr>

                <div class="alert alert-danger" style="background:rgba(239,68,68,0.1);border:1px solid rgba(239,68,68,0.3);color:#dc2626;border-radius:10px">
                    <i class="fas fa-exclamation-circle"></i>
                    <strong>Atencao:</strong> Esta acao e irreversivel. Os dados apagados nao poderao ser recuperados.
                    O administrador do painel sera preservado.
                </div>

                <div class="form-group mt-3">
                    <label style="font-weight:700;color:#dc2626">Para confirmar, digite <code>LIMPAR</code> no campo abaixo:</label>
                    <input type="text" name="confirmar" class="form-control" placeholder="Digite LIMPAR para confirmar"
                           style="max-width:320px;font-weight:700;letter-spacing:0.1em" autocomplete="off">
                </div>

                <button type="submit" class="btn btn-danger btn-icon-split mt-2">
                    <span class="icon text-white-50"><i class="fas fa-trash-alt"></i></span>
                    <span class="text">Executar Limpeza</span>
                </button>
                &nbsp;
                <a href="all_users.php" class="btn btn-secondary mt-2">Cancelar</a>
            </form>
        </div>
    </div>
</div>

<script>
function confirmarLimpeza() {
    var val = document.querySelector('[name="confirmar"]').value;
    if (val !== 'LIMPAR') {
        alert('Digite exatamente "LIMPAR" para confirmar.');
        return false;
    }
    var checkboxes = document.querySelectorAll('input[type=checkbox]:checked');
    if (checkboxes.length === 0) {
        alert('Selecione ao menos uma tabela para limpar.');
        return false;
    }
    return true;
}
</script>

<br><br>
<?php include "includes/footer.php"; ?>
</body>
</html>
