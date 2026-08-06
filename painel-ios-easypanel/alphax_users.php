<?php
/**
 * AlphaX iOS — manage users (create / edit / suspend) with feature flags.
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
require_once __DIR__ . '/includes/settings.php';
$db = alphax_db();

// Run the migration on first hit so the operator does not have to remember it.
$tablesExist = $db->querySingle("SELECT name FROM sqlite_master WHERE type='table' AND name='alphax_users'");
if (!$tablesExist) {
    require __DIR__ . '/api/migrate-alphax.php';
}

$flash = '';
$flashKind = 'success';

if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    $action = $_POST['action'] ?? '';
    try {
        if ($action === 'create' || $action === 'update') {
            $id           = isset($_POST['id']) ? (int) $_POST['id'] : 0;
            $username     = trim($_POST['username'] ?? '');
            $displayName  = trim($_POST['display_name'] ?? '');
            $expiresAt    = trim($_POST['expires_at'] ?? '');
            $maxDevices   = max(1, (int)($_POST['max_devices'] ?? 1));
            $features = [
                'allowM3UUpload'   => !empty($_POST['allow_m3u_upload']),
                'allowM3UURL'      => !empty($_POST['allow_m3u_url']),
                'allowXtreamLogin' => !empty($_POST['allow_xtream']),
            ];
            $featuresJson = json_encode($features, JSON_UNESCAPED_UNICODE);
            $presetX_url  = trim($_POST['preset_xtream_url'] ?? '');
            $presetX_user = trim($_POST['preset_xtream_user'] ?? '');
            $presetX_pass = trim($_POST['preset_xtream_pass'] ?? '');
            $presetM3U    = trim($_POST['preset_m3u_url'] ?? '');

            if ($username === '') {
                throw new Exception('Username is required');
            }

            if ($action === 'create') {
                $stmt = $db->prepare(
                    'INSERT INTO alphax_users
                     (username, display_name, expires_at, features_json, max_devices,
                      preset_xtream_url, preset_xtream_user, preset_xtream_pass, preset_m3u_url)
                     VALUES (:u, :d, :e, :f, :md, :px, :pu, :pp, :pm)'
                );
            } else {
                $stmt = $db->prepare(
                    'UPDATE alphax_users SET
                       username = :u, display_name = :d, expires_at = :e, features_json = :f,
                       max_devices = :md,
                       preset_xtream_url = :px, preset_xtream_user = :pu,
                       preset_xtream_pass = :pp, preset_m3u_url = :pm
                     WHERE id = :id'
                );
                $stmt->bindValue(':id', $id, SQLITE3_INTEGER);
            }
            $stmt->bindValue(':u',  $username,    SQLITE3_TEXT);
            $stmt->bindValue(':d',  $displayName, SQLITE3_TEXT);
            $stmt->bindValue(':e',  $expiresAt ?: null, SQLITE3_TEXT);
            $stmt->bindValue(':f',  $featuresJson, SQLITE3_TEXT);
            $stmt->bindValue(':md', $maxDevices,  SQLITE3_INTEGER);
            $stmt->bindValue(':px', $presetX_url,  SQLITE3_TEXT);
            $stmt->bindValue(':pu', $presetX_user, SQLITE3_TEXT);
            $stmt->bindValue(':pp', $presetX_pass, SQLITE3_TEXT);
            $stmt->bindValue(':pm', $presetM3U,    SQLITE3_TEXT);
            $stmt->execute();
            $flash = $action === 'create' ? 'Usuário criado.' : 'Usuário atualizado.';

        } elseif ($action === 'suspend' || $action === 'activate' || $action === 'approve') {
            $id = (int) ($_POST['id'] ?? 0);
            $newStatus = $action === 'suspend' ? 'suspended' : 'active';
            $stmt = $db->prepare('UPDATE alphax_users SET status = :s WHERE id = :id');
            $stmt->bindValue(':s',  $newStatus, SQLITE3_TEXT);
            $stmt->bindValue(':id', $id,        SQLITE3_INTEGER);
            $stmt->execute();
            if ($action === 'approve') {
                $entUpd = $db->prepare(
                    'UPDATE alphax_entitlements SET status = "active", updated_at = datetime("now")
                     WHERE user_id = :id'
                );
                $entUpd->bindValue(':id', $id, SQLITE3_INTEGER);
                $entUpd->execute();
                $flash = 'Ativação aprovada. O app iOS vai liberar na próxima verificação.';
            } else {
                $flash = "Usuário $newStatus.";
            }

        } elseif ($action === 'deactivate_device') {
            $id  = (int)($_POST['id'] ?? 0);
            $mac = strtoupper(trim($_POST['mac_address'] ?? ''));
            if (!$id || !$mac) throw new Exception('Dados inválidos');
            $revoke = $db->prepare(
                "UPDATE alphax_entitlements SET status='revoked', updated_at=datetime('now')
                 WHERE user_id=:id AND mac_address=:mac AND status='active'"
            );
            $revoke->bindValue(':id',  $id,  SQLITE3_INTEGER);
            $revoke->bindValue(':mac', $mac, SQLITE3_TEXT);
            $revoke->execute();
            $expire = $db->prepare(
                "UPDATE alphax_pair_codes SET status='expired', pair_token=NULL WHERE mac_address=:mac"
            );
            $expire->bindValue(':mac', $mac, SQLITE3_TEXT);
            $expire->execute();
            $flash = 'Aparelho desativado. O app vai exigir nova ativação.';

        } elseif ($action === 'set_approval_mode') {
            $value = !empty($_POST['require_approval']) ? '1' : '0';
            set_setting('alphax_require_approval', $value);
            $flash = $value === '1'
                ? 'Modo aprovação ATIVADO — novas ativações ficam aguardando aprovação.'
                : 'Modo aprovação DESLIGADO — ativações são liberadas automaticamente.';

        } elseif ($action === 'claim_pair') {
            // Admin activates a pending pair code and links to a user
            $mac    = strtoupper(trim($_POST['mac_address'] ?? ''));
            $userId = (int)($_POST['user_id'] ?? 0);
            if (!$mac || !$userId) throw new Exception('MAC e usuário são obrigatórios');

            $pairStmt = $db->prepare('SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1');
            $pairStmt->bindValue(':mac', $mac, SQLITE3_TEXT);
            $pairRow = $pairStmt->execute()->fetchArray(SQLITE3_ASSOC);
            if (!$pairRow) throw new Exception('Par não encontrado para esse MAC');

            $token = alphax_random_token();
            $db->exec('BEGIN IMMEDIATE');
            $upd = $db->prepare("UPDATE alphax_pair_codes SET status='claimed', claimed_user_id=:uid, pair_token=:tok WHERE mac_address=:mac");
            $upd->bindValue(':uid', $userId, SQLITE3_INTEGER);
            $upd->bindValue(':tok', $token,  SQLITE3_TEXT);
            $upd->bindValue(':mac', $mac,    SQLITE3_TEXT);
            $upd->execute();

            $ent = $db->prepare(
                "INSERT INTO alphax_entitlements (mac_address, user_id, source, pair_token, status, last_validated_at)
                 VALUES (:mac, :uid, 'panel', :tok, 'active', datetime('now'))
                 ON CONFLICT(mac_address, source) DO UPDATE SET
                    user_id=:uid, pair_token=:tok, status='active', last_validated_at=datetime('now'), updated_at=datetime('now')"
            );
            $ent->bindValue(':mac', $mac,    SQLITE3_TEXT);
            $ent->bindValue(':uid', $userId, SQLITE3_INTEGER);
            $ent->bindValue(':tok', $token,  SQLITE3_TEXT);
            $ent->execute();

            $db->exec('COMMIT');
            $flash = "Aparelho $mac vinculado ao usuário #$userId. O app vai liberar na próxima verificação (polling ou ao abrir).";

        } elseif ($action === 'delete') {
            $id = (int) ($_POST['id'] ?? 0);
            $db->exec("DELETE FROM alphax_entitlements WHERE user_id = $id");
            $db->exec("UPDATE alphax_pair_codes SET status='expired', claimed_user_id=NULL WHERE claimed_user_id = $id");
            $db->exec("DELETE FROM alphax_users WHERE id = $id");
            $flash = 'Usuário excluído.';
        }
    } catch (Throwable $e) {
        $flash = 'Erro: ' . $e->getMessage();
        $flashKind = 'error';
    }
}

// Pending pair codes (apps waiting to be activated)
$pendingPairs = [];
$pendingResult = $db->query(
    "SELECT mac_address, device_key, expires_at, created_at
     FROM alphax_pair_codes
     WHERE status = 'pending' AND datetime(expires_at) > datetime('now')
     ORDER BY created_at DESC"
);
if ($pendingResult) {
    while ($row = $pendingResult->fetchArray(SQLITE3_ASSOC)) {
        $pendingPairs[] = $row;
    }
}

// Query includes active device count and most recent active MAC
$result = $db->query(
    'SELECT u.*,
        (SELECT COUNT(*) FROM alphax_entitlements ae WHERE ae.user_id = u.id AND ae.status = "active") AS active_device_count,
        (SELECT ae2.mac_address FROM alphax_entitlements ae2
          WHERE ae2.user_id = u.id AND ae2.source = "panel" AND ae2.status = "active"
          ORDER BY ae2.updated_at DESC LIMIT 1) AS bound_mac
     FROM alphax_users u
     ORDER BY u.created_at DESC'
);
$users = [];
while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
    $users[] = $row;
}

$editing = null;
if (isset($_GET['edit'])) {
    $eid = (int) $_GET['edit'];
    foreach ($users as $u) {
        if ((int)$u['id'] === $eid) { $editing = $u; break; }
    }
}

$features = $editing
    ? (json_decode($editing['features_json'] ?? '', true) ?: [])
    : ['allowM3UUpload' => true, 'allowM3UURL' => true, 'allowXtreamLogin' => true];

$showEditor = $editing !== null || isset($_GET['new']);
$activeUsersCount = 0;
$activeDevicesCount = 0;
foreach ($users as $u) {
    if (($u['status'] ?? '') === 'active') { $activeUsersCount++; }
    $activeDevicesCount += (int) ($u['active_device_count'] ?? 0);
}

$page_heading  = 'AlphaX iOS';
$page_subtitle = 'Ativações por código DNS cadastrado, aparelhos vinculados e aprovação.';
$page_action   = '<div style="display:flex; gap: var(--space-2); flex-wrap:wrap;">'
               . '<a class="onbr-btn onbr-btn--secondary" href="activate.php" target="_blank" rel="noopener">'
               . sf_icon('arrow.up.right', 16)
               . '<span>Página de ativação</span></a>'
               . '<a class="onbr-btn onbr-btn--primary" href="alphax_users.php?new=1">'
               . sf_icon('plus', 16)
               . '<span>Usuário manual</span></a>'
               . '</div>';

include "includes/header.php";
?>

<?php if ($flash): ?>
<div class="onbr-card" style="margin-bottom: 16px; border-left: 4px solid <?= $flashKind === 'error' ? '#FF3B30' : '#34C759' ?>;">
    <p class="onbr-body" style="margin:0;"><?= htmlspecialchars($flash) ?></p>
</div>
<?php endif; ?>

<div class="onbr-stats" style="margin-bottom: var(--space-5);">
    <div class="onbr-card">
        <div class="onbr-caption">Clientes iOS</div>
        <div class="onbr-display" style="margin-top:6px;"><?= count($users) ?></div>
        <div class="onbr-caption onbr-muted">Contas AlphaX cadastradas</div>
    </div>
    <div class="onbr-card">
        <div class="onbr-caption">Ativos</div>
        <div class="onbr-display" style="margin-top:6px; color:var(--success);"><?= $activeUsersCount ?></div>
        <div class="onbr-caption onbr-muted">Liberados no app</div>
    </div>
    <div class="onbr-card">
        <div class="onbr-caption">Aparelhos vinculados</div>
        <div class="onbr-display" style="margin-top:6px; color:var(--accent);"><?= $activeDevicesCount ?></div>
        <div class="onbr-caption onbr-muted">Entitlements ativos</div>
    </div>
    <div class="onbr-card">
        <div class="onbr-caption">Pendentes</div>
        <div class="onbr-display" style="margin-top:6px; color:<?= count($pendingPairs) > 0 ? 'var(--warning)' : 'var(--label)' ?>;"><?= count($pendingPairs) ?></div>
        <div class="onbr-caption onbr-muted">Aguardando ativação</div>
    </div>
</div>

<?php if (!empty($pendingPairs)): ?>
<div id="pending-activations" class="onbr-card" style="margin-bottom: 16px; border-left: 4px solid var(--warning);">
    <h2 class="onbr-title-2">Aparelhos aguardando ativação (<?= count($pendingPairs) ?>)</h2>
    <p class="onbr-caption" style="margin: 8px 0 12px;">Estes apps estão na tela de login aguardando o admin ativar. Clique em "Ativar" para vincular ao usuário correto — o app libera automaticamente em segundos.</p>
    <div style="overflow-x:auto;">
    <table class="onbr-table" style="width:100%; min-width:700px;">
        <thead><tr>
            <th>MAC do aparelho</th>
            <th>Código do aparelho</th>
            <th>Expira em</th>
            <th>Ativar para usuário</th>
        </tr></thead>
        <tbody>
        <?php foreach ($pendingPairs as $pp):
            $expiresIn = max(0, strtotime($pp['expires_at']) - time());
            $mins = (int)($expiresIn / 60);
            $secs = $expiresIn % 60;
        ?>
            <tr>
                <td class="onbr-mono" style="font-size:13px; font-weight:600; color:#FFD700;"><?= htmlspecialchars($pp['mac_address']) ?></td>
                <td class="onbr-mono" style="font-size:14px; letter-spacing:2px; color:#FFD700;"><?= htmlspecialchars($pp['device_key'] ?? '—') ?></td>
                <td style="font-size:12px; color:#FF9500;"><?= $mins ?>m <?= $secs ?>s</td>
                <td>
                    <form method="POST" style="display:flex; gap:8px; align-items:center; flex-wrap:wrap;">
                        <input type="hidden" name="action" value="claim_pair">
                        <input type="hidden" name="mac_address" value="<?= htmlspecialchars($pp['mac_address']) ?>">
                        <select name="user_id" class="onbr-input" style="width:auto; padding:6px 10px; font-size:13px;" required>
                            <option value="">— Selecionar usuário —</option>
                            <?php foreach ($users as $u): ?>
                                <option value="<?= (int)$u['id'] ?>"><?= htmlspecialchars($u['username']) ?> (<?= htmlspecialchars($u['dns_codigo'] ?? 'sem DNS') ?>)</option>
                            <?php endforeach; ?>
                        </select>
                        <button type="submit" class="onbr-btn onbr-btn--primary onbr-btn--sm">Ativar agora</button>
                    </form>
                </td>
            </tr>
        <?php endforeach; ?>
        </tbody>
    </table>
    </div>
</div>
<?php endif; ?>

<?php $requireApproval = get_setting('alphax_require_approval', '0') === '1'; ?>
<div class="onbr-card" style="margin-bottom: 16px;">
    <h2 class="onbr-title-2">Configuração de ativação</h2>
    <form method="POST" style="display:flex; align-items:center; gap:16px; margin-top:12px; flex-wrap:wrap;">
        <input type="hidden" name="action" value="set_approval_mode">
        <label style="display:flex; align-items:center; gap:10px; cursor:pointer;">
            <input type="checkbox" name="require_approval" value="1" <?= $requireApproval ? 'checked' : '' ?>>
            <span class="onbr-body">Exigir aprovação do admin para novas ativações</span>
        </label>
        <button type="submit" class="onbr-btn onbr-btn--secondary onbr-btn--sm">Salvar</button>
    </form>
    <p class="onbr-caption" style="margin-top:8px;">
        <?= $requireApproval
            ? '🔒 <strong>Ligado:</strong> ativações novas via /activate.php ficam pendentes até você aprovar nesta página.'
            : '✅ <strong>Desligado:</strong> ativações via /activate.php liberam o app imediatamente.' ?>
    </p>
</div>

<?php if ($showEditor): ?>
<div class="onbr-card">
    <h2 class="onbr-title-2"><?= $editing ? 'Editar usuário' : 'Adicionar usuário' ?></h2>
    <form method="POST" style="display:grid; grid-template-columns: 1fr 1fr; gap:16px; margin-top:16px;">
        <input type="hidden" name="action" value="<?= $editing ? 'update' : 'create' ?>">
        <?php if ($editing): ?>
            <input type="hidden" name="id" value="<?= (int)$editing['id'] ?>">
        <?php endif; ?>

        <div class="onbr-field">
            <label>Username (login no app)</label>
            <input class="onbr-input" name="username" required value="<?= htmlspecialchars($editing['username'] ?? '') ?>">
        </div>
        <div class="onbr-field">
            <label>Nome para exibição</label>
            <input class="onbr-input" name="display_name" value="<?= htmlspecialchars($editing['display_name'] ?? '') ?>">
        </div>
        <div class="onbr-field">
            <label>Expira em (YYYY-MM-DD ou em branco)</label>
            <input class="onbr-input" type="date" name="expires_at" value="<?= htmlspecialchars(substr($editing['expires_at'] ?? '', 0, 10)) ?>">
        </div>
        <div class="onbr-field">
            <label>Máx. aparelhos simultâneos</label>
            <input class="onbr-input" type="number" name="max_devices" min="1" max="99" value="<?= (int)($editing['max_devices'] ?? 1) ?>">
        </div>
        <div class="onbr-field" style="grid-column: 1 / -1;">
            <label class="onbr-headline">Métodos de entrada permitidos</label>
            <div style="display:flex; gap:24px; margin-top:8px; flex-wrap:wrap;">
                <label><input type="checkbox" name="allow_m3u_upload" <?= !empty($features['allowM3UUpload']) ? 'checked' : '' ?>> Upload de arquivo M3U</label>
                <label><input type="checkbox" name="allow_m3u_url" <?= !empty($features['allowM3UURL']) ? 'checked' : '' ?>> URL M3U</label>
                <label><input type="checkbox" name="allow_xtream" <?= !empty($features['allowXtreamLogin']) ? 'checked' : '' ?>> Servidor (Xtream)</label>
            </div>
            <p class="onbr-caption" style="margin-top:6px;">Desmarque o que o cliente NÃO deve poder usar no app.</p>
        </div>

        <div class="onbr-field" style="grid-column: 1 / -1;">
            <label class="onbr-headline">Pré-configurar (opcional)</label>
            <p class="onbr-caption">Se preencher Xtream OU M3U abaixo, o app conecta sozinho sem o usuário digitar nada. Preenchido automaticamente ao ativar via /activate.php.</p>
        </div>
        <div class="onbr-field">
            <label>URL servidor Xtream</label>
            <input class="onbr-input" name="preset_xtream_url" value="<?= htmlspecialchars($editing['preset_xtream_url'] ?? '') ?>" placeholder="http://server.com:8080">
        </div>
        <div class="onbr-field">
            <label>Usuário Xtream</label>
            <input class="onbr-input" name="preset_xtream_user" value="<?= htmlspecialchars($editing['preset_xtream_user'] ?? '') ?>">
        </div>
        <div class="onbr-field">
            <label>Senha Xtream</label>
            <input class="onbr-input" name="preset_xtream_pass" value="<?= htmlspecialchars($editing['preset_xtream_pass'] ?? '') ?>">
        </div>
        <div class="onbr-field">
            <label>URL M3U pronta</label>
            <input class="onbr-input" name="preset_m3u_url" value="<?= htmlspecialchars($editing['preset_m3u_url'] ?? '') ?>" placeholder="http://server.com/get.php?...">
        </div>

        <div style="grid-column: 1 / -1; display:flex; gap:8px;">
            <button type="submit" class="onbr-btn onbr-btn--primary"><?= $editing ? 'Salvar alterações' : 'Adicionar usuário' ?></button>
            <?php if ($editing): ?>
                <a class="onbr-btn" href="alphax_users.php">Cancelar</a>
            <?php endif; ?>
        </div>
    </form>
</div>
<?php endif; ?>

<div class="onbr-card" style="margin-top: 24px; overflow-x: auto;">
    <h2 class="onbr-title-2">Usuários cadastrados (<?= count($users) ?>)</h2>
    <?php if (empty($users)): ?>
        <div class="onbr-empty">
            <div class="onbr-empty__icon"><?= sf_icon('iphone', 32) ?></div>
            <div class="onbr-empty__title">Nenhum usuário ainda</div>
            <div class="onbr-empty__desc">Ativações feitas pelo cliente aparecem aqui automaticamente.</div>
            <a class="onbr-btn onbr-btn--primary" href="alphax_users.php?new=1"><?= sf_icon('plus', 16) ?><span>Adicionar manualmente</span></a>
        </div>
    <?php else: ?>
    <table class="onbr-table" style="width:100%; margin-top:16px; min-width:800px;">
        <thead>
            <tr>
                <th>Username</th>
                <th>Código DNS</th>
                <th>Status</th>
                <th>Aparelhos</th>
                <th>MAC ativo</th>
                <th>Expira</th>
                <th>Ações</th>
            </tr>
        </thead>
        <tbody>
        <?php foreach ($users as $u): ?>
            <tr>
                <td>
                    <span class="onbr-mono" style="font-size:13px;"><?= htmlspecialchars($u['username']) ?></span>
                    <?php if (!empty($u['display_name'])): ?>
                        <br><span style="font-size:12px;opacity:.6;"><?= htmlspecialchars($u['display_name']) ?></span>
                    <?php endif; ?>
                </td>
                <td class="onbr-mono" style="font-size:13px;"><?= htmlspecialchars($u['dns_codigo'] ?? '—') ?></td>
                <td>
                    <?php
                        $st = $u['status'];
                        $stClass = ($st === 'active') ? 'onbr-badge--success'
                                 : (($st === 'pending') ? 'onbr-badge--info' : 'onbr-badge--warning');
                    ?>
                    <span class="onbr-badge <?= $stClass ?>"><?= htmlspecialchars($st) ?></span>
                </td>
                <td style="text-align:center;">
                    <span style="font-weight:600;"><?= (int)($u['active_device_count'] ?? 0) ?></span>
                    <span style="opacity:.5;"> / <?= (int)($u['max_devices'] ?? 1) ?></span>
                </td>
                <td class="onbr-mono" style="font-size:12px;"><?= htmlspecialchars($u['bound_mac'] ?? '—') ?></td>
                <td><?= htmlspecialchars(substr($u['expires_at'] ?? '', 0, 10) ?: '∞') ?></td>
                <td style="display:flex; gap:6px; flex-wrap:wrap;">
                    <a class="onbr-btn onbr-btn--sm" href="?edit=<?= (int)$u['id'] ?>">Editar</a>
                    <?php if ($u['status'] === 'pending'): ?>
                        <form method="POST" style="display:inline;">
                            <input type="hidden" name="id" value="<?= (int)$u['id'] ?>">
                            <input type="hidden" name="action" value="approve">
                            <button class="onbr-btn onbr-btn--sm onbr-btn--primary">Aprovar</button>
                        </form>
                    <?php endif; ?>
                    <?php if (!empty($u['bound_mac'])): ?>
                        <form method="POST" style="display:inline;" onsubmit="return confirm('Desativar aparelho <?= htmlspecialchars(addslashes($u['bound_mac'])) ?>?');">
                            <input type="hidden" name="id" value="<?= (int)$u['id'] ?>">
                            <input type="hidden" name="action" value="deactivate_device">
                            <input type="hidden" name="mac_address" value="<?= htmlspecialchars($u['bound_mac']) ?>">
                            <button class="onbr-btn onbr-btn--sm onbr-btn--secondary">Desativar aparelho</button>
                        </form>
                    <?php endif; ?>
                    <form method="POST" style="display:inline;">
                        <input type="hidden" name="id" value="<?= (int)$u['id'] ?>">
                        <input type="hidden" name="action" value="<?= $u['status'] === 'active' ? 'suspend' : 'activate' ?>">
                        <button class="onbr-btn onbr-btn--sm"><?= $u['status'] === 'active' ? 'Suspender' : 'Reativar' ?></button>
                    </form>
                    <form method="POST" style="display:inline;" onsubmit="return confirm('Excluir esse usuário?');">
                        <input type="hidden" name="id" value="<?= (int)$u['id'] ?>">
                        <input type="hidden" name="action" value="delete">
                        <button class="onbr-btn onbr-btn--sm onbr-btn--destructive">Excluir</button>
                    </form>
                </td>
            </tr>
        <?php endforeach; ?>
        </tbody>
    </table>
    <?php endif; ?>
</div>

<?php include "includes/footer.php"; ?>
