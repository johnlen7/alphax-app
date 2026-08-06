<?php
/**
 * reseller_api_keys.php — Manage reseller API keys.
 *
 * Admin: sees and can revoke all resellers' keys.
 * Reseller: sees and can revoke only their own keys.
 */

ini_set('display_errors', 0);
ini_set('display_startup_errors', 0);
error_reporting(32767);

session_start();

if (!isset($_SESSION['id'])) {
    header('Location: login.php');
    exit;
}

require_once __DIR__ . '/includes/i18n.php';
require_once __DIR__ . '/includes/sf-symbols.php';
require_once __DIR__ . '/includes/panel_bootstrap.php';
panel_bootstrap(__DIR__);

$currentUserId = (int) $_SESSION['id'];
$isAdmin       = (int) ($_SESSION['admin'] ?? 0) === 1;

// ─── Database ────────────────────────────────────────────────────────────────
$resellerDb = new SQLite3(__DIR__ . '/api/.reseller_keys.db');
$resellerDb->exec("PRAGMA journal_mode=WAL");
$resellerDb->exec("PRAGMA busy_timeout=5000");

// ─── POST Actions (before any output — PRG pattern) ──────────────────────────

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $action = $_GET['action'] ?? '';

    if ($action === 'generate') {
        $label    = trim((string) ($_POST['label'] ?? ''));
        $plainKey = 'alphax_' . bin2hex(random_bytes(20));  // 47 chars total
        $keyHash  = hash('sha256', $plainKey);
        $keyPrefix = substr($plainKey, 0, 12);

        $stmt = $resellerDb->prepare(
            "INSERT INTO reseller_api_keys (user_id, key_hash, key_prefix, label, active)
             VALUES (:uid, :hash, :prefix, :label, 1)"
        );
        $stmt->bindValue(':uid',    $currentUserId, SQLITE3_INTEGER);
        $stmt->bindValue(':hash',   $keyHash,       SQLITE3_TEXT);
        $stmt->bindValue(':prefix', $keyPrefix,     SQLITE3_TEXT);
        $stmt->bindValue(':label',  $label !== '' ? $label : null, $label !== '' ? SQLITE3_TEXT : SQLITE3_NULL);
        $stmt->execute();

        // Flash: show the full key once after redirect
        $_SESSION['flash_key']       = $plainKey;
        $_SESSION['flash_key_label'] = $label;

        $resellerDb->close();
        header('Location: reseller_api_keys.php');
        exit;
    }

    if ($action === 'revoke') {
        $keyId = (int) ($_POST['key_id'] ?? 0);
        if ($keyId > 0) {
            // Verify ownership
            $chkStmt = $resellerDb->prepare("SELECT user_id FROM reseller_api_keys WHERE id = :id");
            $chkStmt->bindValue(':id', $keyId, SQLITE3_INTEGER);
            $chkRes  = $chkStmt->execute();
            $chkRow  = $chkRes ? $chkRes->fetchArray(SQLITE3_ASSOC) : null;

            if ($chkRow && ($isAdmin || (int) $chkRow['user_id'] === $currentUserId)) {
                $revokeStmt = $resellerDb->prepare(
                    "UPDATE reseller_api_keys SET active = 0, revoked_at = datetime('now') WHERE id = :id"
                );
                $revokeStmt->bindValue(':id', $keyId, SQLITE3_INTEGER);
                $revokeStmt->execute();
            }
        }

        $resellerDb->close();
        header('Location: reseller_api_keys.php');
        exit;
    }
}

// ─── Flash key (shown once) ───────────────────────────────────────────────────
$flashKey      = null;
$flashKeyLabel = null;
if (isset($_SESSION['flash_key'])) {
    $flashKey      = $_SESSION['flash_key'];
    $flashKeyLabel = $_SESSION['flash_key_label'] ?? '';
    unset($_SESSION['flash_key'], $_SESSION['flash_key_label']);
}

// ─── Fetch audit counts per key ───────────────────────────────────────────────
$auditCounts = [];
$auditResult = $resellerDb->query(
    "SELECT key_id, COUNT(*) AS call_count FROM reseller_api_audit GROUP BY key_id"
);
while ($auditResult && ($auditRow = $auditResult->fetchArray(SQLITE3_ASSOC))) {
    $auditCounts[(int) $auditRow['key_id']] = (int) $auditRow['call_count'];
}

// ─── Fetch keys ───────────────────────────────────────────────────────────────
$keys = [];

if ($isAdmin) {
    // Admin: fetch all keys
    $keysResult = $resellerDb->query(
        "SELECT * FROM reseller_api_keys ORDER BY created_at DESC"
    );
    while ($keysResult && ($keyRow = $keysResult->fetchArray(SQLITE3_ASSOC))) {
        $keys[] = $keyRow;
    }

    // Build user_id → USERNAME map from .anspanel.db
    $ownerMap = [];
    if (!empty($keys)) {
        $dbPanel  = new SQLite3(__DIR__ . '/api/.anspanel.db');
        $ownersRes = $dbPanel->query("SELECT id, USERNAME, NAME FROM USERS");
        while ($ownersRes && ($ownerRow = $ownersRes->fetchArray(SQLITE3_ASSOC))) {
            $ownerMap[(int) $ownerRow['id']] = htmlspecialchars(
                (string) ($ownerRow['USERNAME'] ?: $ownerRow['NAME'] ?: '#' . $ownerRow['id'])
            );
        }
        $dbPanel->close();
    }
} else {
    // Reseller: own keys only
    $stmt = $resellerDb->prepare(
        "SELECT * FROM reseller_api_keys WHERE user_id = :uid ORDER BY created_at DESC"
    );
    $stmt->bindValue(':uid', $currentUserId, SQLITE3_INTEGER);
    $keysResult = $stmt->execute();
    while ($keysResult && ($keyRow = $keysResult->fetchArray(SQLITE3_ASSOC))) {
        $keys[] = $keyRow;
    }
    $ownerMap = [];
}

$resellerDb->close();

// ─── Page metadata consumed by includes/header.php ───────────────────────────
$page_title    = 'Chaves de API';
$page_heading  = 'Chaves de API';
$page_subtitle = $isAdmin
    ? 'Gerencie todas as chaves de API dos revendedores'
    : 'Gere e revogue chaves de acesso à API';

include 'includes/header.php';
?>

<?php /* ── Flash: generated key (one-time display) ─────────────────────── */ ?>
<?php if ($flashKey !== null): ?>
<div class="onbr-card" style="margin-bottom: var(--space-5); border-left: 3px solid var(--success, #28a745);">
    <div class="onbr-card__header" style="border: 0; padding-bottom: var(--space-2);">
        <div style="display: flex; gap: var(--space-3); align-items: flex-start;">
            <div style="color: var(--success, #28a745); flex-shrink: 0;">
                <?= sf_icon('checkmark.seal', 22) ?>
            </div>
            <div style="flex: 1; min-width: 0;">
                <div class="onbr-headline" style="margin-bottom: var(--space-2);">
                    Chave gerada com sucesso
                    <?php if ($flashKeyLabel !== ''): ?>
                        — <em><?= htmlspecialchars($flashKeyLabel) ?></em>
                    <?php endif; ?>
                </div>
                <p class="onbr-caption onbr-muted" style="margin-bottom: var(--space-3);">
                    Copie agora. Essa chave <strong>não será exibida novamente</strong>.
                </p>
                <div style="display: flex; gap: var(--space-2); align-items: center; flex-wrap: wrap;">
                    <code id="flashKeyValue" style="
                        font-family: monospace;
                        font-size: 0.85em;
                        background: var(--surface-2, #f4f4f8);
                        padding: 6px 10px;
                        border-radius: 6px;
                        word-break: break-all;
                        flex: 1;
                        min-width: 0;
                    "><?= htmlspecialchars($flashKey) ?></code>
                    <button
                        type="button"
                        class="onbr-btn onbr-btn--secondary"
                        onclick="(function(){
                            var t = document.getElementById('flashKeyValue');
                            navigator.clipboard.writeText(t.innerText).then(function(){
                                var btn = event.currentTarget;
                                var orig = btn.innerText;
                                btn.innerText = 'Copiado!';
                                setTimeout(function(){ btn.innerText = orig; }, 2000);
                            });
                        })()"
                        style="flex-shrink: 0;"
                    >
                        <?= sf_icon('doc.on.doc', 16) ?>
                        <span>Copiar</span>
                    </button>
                </div>
            </div>
        </div>
    </div>
</div>
<?php endif; ?>

<?php /* ── Generate form ─────────────────────────────────────────────────── */ ?>
<div class="onbr-card" style="margin-bottom: var(--space-5);">
    <div class="onbr-card__header" style="border-bottom: 1px solid var(--border, #e0e0e0);">
        <div style="display: flex; gap: var(--space-2); align-items: center;">
            <div style="color: var(--accent);"><?= sf_icon('plus.circle', 20) ?></div>
            <span class="onbr-headline">Gerar Nova Chave</span>
        </div>
    </div>
    <div style="padding: var(--space-4);">
        <form method="post" action="?action=generate" style="display: flex; gap: var(--space-3); flex-wrap: wrap; align-items: flex-end;">
            <div style="flex: 1; min-width: 220px;">
                <label for="apiKeyLabel" class="onbr-caption" style="display: block; margin-bottom: var(--space-1);">
                    Label (identificação da chave)
                </label>
                <input
                    type="text"
                    id="apiKeyLabel"
                    name="label"
                    class="form-control"
                    placeholder="Ex: ERP Loja XYZ"
                    maxlength="120"
                    style="width: 100%;"
                >
            </div>
            <div>
                <button type="submit" class="onbr-btn onbr-btn--primary">
                    <?= sf_icon('key', 16) ?>
                    <span>Gerar Nova Chave</span>
                </button>
            </div>
        </form>
    </div>
</div>

<?php /* ── Keys table ───────────────────────────────────────────────────────── */ ?>
<div class="onbr-card">
    <div class="onbr-card__header" style="border-bottom: 1px solid var(--border, #e0e0e0);">
        <div style="display: flex; gap: var(--space-2); align-items: center;">
            <div style="color: var(--accent);"><?= sf_icon('list.bullet.rectangle', 20) ?></div>
            <span class="onbr-headline">Chaves Cadastradas</span>
            <span class="onbr-caption onbr-muted" style="margin-left: var(--space-2);">
                (<?= count($keys) ?> <?= count($keys) === 1 ? 'chave' : 'chaves' ?>)
            </span>
        </div>
    </div>

    <?php if (empty($keys)): ?>
        <div style="padding: var(--space-6); text-align: center; color: var(--muted);">
            <?= sf_icon('tray', 32) ?>
            <p class="onbr-caption onbr-muted" style="margin-top: var(--space-3);">
                Nenhuma chave cadastrada ainda. Gere sua primeira chave acima.
            </p>
        </div>
    <?php else: ?>
        <div style="overflow-x: auto;">
            <table class="table table-hover" style="margin: 0; min-width: 700px;">
                <thead>
                    <tr>
                        <th style="width: 40px;">#</th>
                        <th>Prefixo</th>
                        <th>Label</th>
                        <?php if ($isAdmin): ?>
                            <th>Revendedor</th>
                        <?php endif; ?>
                        <th>Status</th>
                        <th>Última chamada</th>
                        <th style="text-align: center;">Chamadas</th>
                        <th>Criada em</th>
                        <th style="width: 100px; text-align: center;">Ação</th>
                    </tr>
                </thead>
                <tbody>
                    <?php foreach ($keys as $i => $key):
                        $keyId      = (int)    ($key['id']           ?? 0);
                        $userId     = (int)    ($key['user_id']      ?? 0);
                        $prefix     = (string) ($key['key_prefix']   ?? '');
                        $label      = (string) ($key['label']        ?? '');
                        $active     = (int)    ($key['active']       ?? 0);
                        $revokedAt  = (string) ($key['revoked_at']   ?? '');
                        $lastUsed   = (string) ($key['last_used_at'] ?? '');
                        $createdAt  = (string) ($key['created_at']   ?? '');
                        $callCount  = $auditCounts[$keyId] ?? 0;
                        $isActive   = $active === 1 && $revokedAt === '';
                        $ownerName  = $isAdmin ? ($ownerMap[$userId] ?? htmlspecialchars('#' . $userId)) : '';
                    ?>
                    <tr>
                        <td class="onbr-caption onbr-muted"><?= $keyId ?></td>

                        <td>
                            <code style="font-size: 0.82em; background: var(--surface-2, #f4f4f8); padding: 2px 6px; border-radius: 4px;">
                                <?= htmlspecialchars($prefix) ?>…
                            </code>
                        </td>

                        <td>
                            <?php if ($label !== ''): ?>
                                <span><?= htmlspecialchars($label) ?></span>
                            <?php else: ?>
                                <span class="onbr-caption onbr-muted">—</span>
                            <?php endif; ?>
                        </td>

                        <?php if ($isAdmin): ?>
                            <td>
                                <span class="onbr-caption"><?= $ownerName ?></span>
                            </td>
                        <?php endif; ?>

                        <td>
                            <?php if ($isActive): ?>
                                <span class="badge badge-success" style="font-size: 0.78em; padding: 4px 8px;">Ativa</span>
                            <?php else: ?>
                                <span class="badge badge-danger" style="font-size: 0.78em; padding: 4px 8px;">Revogada</span>
                            <?php endif; ?>
                        </td>

                        <td class="onbr-caption">
                            <?= $lastUsed !== '' ? htmlspecialchars($lastUsed) : '<span class="onbr-muted">Nunca</span>' ?>
                        </td>

                        <td style="text-align: center;" class="onbr-caption">
                            <?= $callCount ?>
                        </td>

                        <td class="onbr-caption onbr-muted">
                            <?= htmlspecialchars($createdAt) ?>
                        </td>

                        <td style="text-align: center;">
                            <?php if ($isActive && ($isAdmin || $userId === $currentUserId)): ?>
                                <form method="post" action="?action=revoke"
                                      onsubmit="return confirm('Revogar esta chave? A ação não pode ser desfeita.');"
                                      style="display: inline;">
                                    <input type="hidden" name="key_id" value="<?= $keyId ?>">
                                    <button type="submit"
                                            class="onbr-btn"
                                            style="
                                                font-size: 0.78em;
                                                padding: 4px 10px;
                                                background: var(--danger, #dc3545);
                                                color: #fff;
                                                border: none;
                                                border-radius: 6px;
                                                cursor: pointer;
                                            ">
                                        <?= sf_icon('xmark.circle', 14) ?>
                                        <span>Revogar</span>
                                    </button>
                                </form>
                            <?php elseif (!$isActive): ?>
                                <span class="onbr-caption onbr-muted" style="font-size: 0.78em;">
                                    <?= $revokedAt !== '' ? htmlspecialchars(substr($revokedAt, 0, 10)) : '—' ?>
                                </span>
                            <?php else: ?>
                                <span class="onbr-muted">—</span>
                            <?php endif; ?>
                        </td>
                    </tr>
                    <?php endforeach; ?>
                </tbody>
            </table>
        </div>
    <?php endif; ?>
</div>

<?php include 'includes/footer.php'; ?>
