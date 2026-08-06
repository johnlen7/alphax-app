<?php
/**
 * AlphaX iOS — pair an iPhone to an existing user account.
 *
 * Workflow:
 *   1. Customer opens "Entrar" in the AlphaX iOS app and reads the device MAC.
 *   2. Admin opens this page, enters that MAC, picks the AlphaX user account,
 *      and clicks "Confirmar pareamento".
 *   3. The iOS app's polling picks up the bearer token within ~3 s and the
 *      paywall closes.
 */

ini_set('display_errors', 0);
if (session_status() !== PHP_SESSION_ACTIVE) { session_start(); }
require_once __DIR__ . '/includes/i18n.php';
require_once __DIR__ . '/includes/sf-symbols.php';

if (empty($_SESSION['id']) || empty($_SESSION['admin'])) {
    header('Location: admin.php');
    exit;
}

require __DIR__ . '/api/alphax/_lib.php';
$db = alphax_db();

$tablesExist = $db->querySingle("SELECT name FROM sqlite_master WHERE type='table' AND name='alphax_pair_codes'");
if (!$tablesExist) {
    require __DIR__ . '/api/migrate-alphax.php';
}

$flash = '';
$flashKind = 'success';

if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    $mac    = strtoupper(trim($_POST['mac_address'] ?? ''));
    $userId = (int) ($_POST['user_id'] ?? 0);

    if (!preg_match('/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/', $mac)) {
        $flash = 'MAC inválido. Formato: 02:1A:2B:3C:4D:5E';
        $flashKind = 'error';
    } elseif ($userId <= 0) {
        $flash = 'Selecione um usuário.';
        $flashKind = 'error';
    } else {
        $pair = $db->prepare('SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1');
        $pair->bindValue(':mac', $mac, SQLITE3_TEXT);
        $pairRow = $pair->execute()->fetchArray(SQLITE3_ASSOC);

        if (!$pairRow) {
            $flash = 'Esse MAC não fez pareamento. Peça pro cliente abrir "Entrar" no app.';
            $flashKind = 'error';
        } elseif (strtotime($pairRow['expires_at']) < time()) {
            $flash = 'Pareamento expirou. Peça pro cliente abrir "Entrar" novamente.';
            $flashKind = 'error';
        } else {
            $token = alphax_random_token();

            $db->exec('BEGIN');
            try {
                $upd = $db->prepare(
                    'UPDATE alphax_pair_codes SET status="claimed", claimed_user_id=:uid, pair_token=:tok WHERE mac_address=:mac'
                );
                $upd->bindValue(':uid', $userId, SQLITE3_INTEGER);
                $upd->bindValue(':tok', $token,  SQLITE3_TEXT);
                $upd->bindValue(':mac', $mac,    SQLITE3_TEXT);
                $upd->execute();

                $ent = $db->prepare(
                    'INSERT INTO alphax_entitlements (mac_address, user_id, source, pair_token, status)
                     VALUES (:mac, :uid, "panel", :tok, "active")
                     ON CONFLICT(mac_address, source) DO UPDATE SET
                         user_id = :uid, pair_token = :tok, status = "active",
                         updated_at = datetime("now")'
                );
                $ent->bindValue(':mac', $mac,    SQLITE3_TEXT);
                $ent->bindValue(':uid', $userId, SQLITE3_INTEGER);
                $ent->bindValue(':tok', $token,  SQLITE3_TEXT);
                $ent->execute();

                $db->exec('COMMIT');
                $flash = "Dispositivo $mac pareado. O app vai liberar em alguns segundos.";
            } catch (Throwable $e) {
                $db->exec('ROLLBACK');
                $flash = 'Erro: ' . $e->getMessage();
                $flashKind = 'error';
            }
        }
    }
}

// Fetch pending pair codes for the dashboard table.
$pending = [];
$res = $db->query('SELECT * FROM alphax_pair_codes WHERE status = "pending" AND datetime(expires_at) > datetime("now") ORDER BY created_at DESC');
while ($row = $res->fetchArray(SQLITE3_ASSOC)) { $pending[] = $row; }

// Active users for the dropdown.
$users = [];
$res = $db->query('SELECT id, username, display_name FROM alphax_users WHERE status = "active" ORDER BY username ASC');
while ($row = $res->fetchArray(SQLITE3_ASSOC)) { $users[] = $row; }

$prefillMac = strtoupper(trim($_GET['mac'] ?? ''));

$page_heading  = 'Parear iPhone';
$page_subtitle = 'Vincule um aparelho aberto na tela Entrar a um cliente AlphaX iOS.';
$page_action   = '<a class="onbr-btn onbr-btn--secondary" href="alphax_users.php#pending-activations">'
               . sf_icon('chevron.left', 16)
               . '<span>Voltar para AlphaX iOS</span></a>';

include "includes/header.php";
?>

<?php if ($flash): ?>
<div class="onbr-card" style="margin-bottom: 16px; border-left: 4px solid <?= $flashKind === 'error' ? '#FF3B30' : '#34C759' ?>;">
    <p class="onbr-body" style="margin:0;"><?= htmlspecialchars($flash) ?></p>
</div>
<?php endif; ?>

<div class="onbr-card">
    <h2 class="onbr-title-2">Confirmar pareamento</h2>
    <form method="POST" style="display:grid; grid-template-columns: 1fr 1fr; gap:16px; margin-top:16px;">
        <div class="onbr-field" style="grid-column: 1 / -1;">
            <label>MAC mostrado no app</label>
            <input class="onbr-input onbr-mono" name="mac_address" required
                   placeholder="02:1A:2B:3C:4D:5E"
                   value="<?= htmlspecialchars($prefillMac) ?>"
                   pattern="[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}">
        </div>
        <div class="onbr-field" style="grid-column: 1 / -1;">
            <label>Usuário AlphaX iOS</label>
            <select class="onbr-input" name="user_id" required>
                <option value="">— Selecione —</option>
                <?php foreach ($users as $u): ?>
                    <option value="<?= (int)$u['id'] ?>"><?= htmlspecialchars($u['username']) ?>
                        <?= !empty($u['display_name']) ? ' — ' . htmlspecialchars($u['display_name']) : '' ?>
                    </option>
                <?php endforeach; ?>
            </select>
            <?php if (empty($users)): ?>
                <p class="onbr-caption" style="margin-top:6px;">Nenhum usuário cadastrado. Crie um em <a href="alphax_users.php">AlphaX iOS</a>.</p>
            <?php endif; ?>
        </div>
        <div style="grid-column: 1 / -1;">
            <button type="submit" class="onbr-btn onbr-btn--primary">Confirmar pareamento</button>
        </div>
    </form>
</div>

<div class="onbr-card" style="margin-top: 24px;">
    <h2 class="onbr-title-2">Pareamentos pendentes (<?= count($pending) ?>)</h2>
    <p class="onbr-caption">Esses MACs abriram a tela "Entrar" no app e estão aguardando.</p>
    <?php if (empty($pending)): ?>
        <p class="onbr-body" style="opacity: .6; margin-top:12px;">Nenhum pareamento pendente.</p>
    <?php else: ?>
    <table class="onbr-table" style="width:100%; margin-top:16px;">
        <thead><tr><th>MAC</th><th>Solicitado em</th><th>Expira em</th><th>Ação</th></tr></thead>
        <tbody>
        <?php foreach ($pending as $p): ?>
            <tr>
                <td class="onbr-mono"><?= htmlspecialchars($p['mac_address']) ?></td>
                <td><?= htmlspecialchars($p['created_at']) ?></td>
                <td><?= htmlspecialchars($p['expires_at']) ?></td>
                <td><a class="onbr-btn onbr-btn--sm" href="?mac=<?= urlencode($p['mac_address']) ?>">Parear</a></td>
            </tr>
        <?php endforeach; ?>
        </tbody>
    </table>
    <?php endif; ?>
</div>

<?php include "includes/footer.php"; ?>
