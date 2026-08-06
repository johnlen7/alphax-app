<?php
/**
 * Add device (create MAC / playlist) — redesigned with ONBR components.
 * Server-side logic unchanged: same POST contract, MAC normalization,
 * M3U auto-parse, payment_links upsert, mac_amount limit.
 */

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);
session_start();
require_once __DIR__ . "/includes/i18n.php";
require_once __DIR__ . "/includes/sf-symbols.php";
require_once __DIR__ . "/includes/dns_schema.php";
require_once __DIR__ . "/includes/settings.php";
require_once __DIR__ . "/api/alphax/_lib.php";

if (!isset($_SESSION['id'])) {
    header("Location: login.php");
    exit();
}

$id        = (int) $_SESSION['id'];
$isAdmin   = !empty($_SESSION['admin']);
$storeType = (int) ($_SESSION['store_type'] ?? 1);

$limited = false;
$flash = '';
$flashKind = 'success';
$activationMode = $_POST['activation_mode'] ?? 'legacy';

function users_create_normalize_device(string $rawMac, bool $forceRoku): array
{
    $cleanMac = preg_replace('/[^A-Za-z0-9]/', '', $rawMac);
    $deviceType = 'unknown';

    if (stripos($cleanMac, 'ROKU') === 0) {
        return [strtoupper($cleanMac), 'roku'];
    }

    $hexOnly = preg_replace('/[^A-F0-9]/', '', strtoupper($cleanMac));
    if (strlen($hexOnly) === 32) {
        return [
            strtoupper(sprintf(
                '%s-%s-%s-%s-%s',
                substr($hexOnly, 0, 8),
                substr($hexOnly, 8, 4),
                substr($hexOnly, 12, 4),
                substr($hexOnly, 16, 4),
                substr($hexOnly, 20, 12)
            )),
            'ios',
        ];
    }

    if (strlen($hexOnly) >= 12) {
        if ($forceRoku) {
            return ['ROKU' . substr($hexOnly, 0, 12), 'roku'];
        }
        return [implode(':', str_split(substr($hexOnly, 0, 12), 2)), 'mac'];
    }

    return [strtoupper($cleanMac), $deviceType];
}

function users_create_normalize_ios_mac(string $rawMac): string
{
    $hexOnly = preg_replace('/[^A-F0-9]/', '', strtoupper($rawMac));
    if (strlen($hexOnly) !== 12) {
        throw new Exception('Para iOS AlphaX, use o MAC de 12 caracteres mostrado no app.');
    }
    return implode(':', str_split($hexOnly, 2));
}

function users_create_parse_xtream_url(string $line, string $username = '', string $password = '', string $dns = ''): array
{
    $line = trim($line);
    $username = trim($username);
    $password = trim($password);
    $dns = trim($dns);

    $parsedUrl = parse_url($line);
    if ($parsedUrl && isset($parsedUrl['host'])) {
        if ($dns === '') {
            $scheme = $parsedUrl['scheme'] ?? 'http';
            $port = isset($parsedUrl['port']) ? ':' . $parsedUrl['port'] : '';
            $dns = $scheme . '://' . $parsedUrl['host'] . $port;
        }
        if (isset($parsedUrl['query'])) {
            parse_str($parsedUrl['query'], $qp);
            if ($username === '' && !empty($qp['username'])) {
                $username = (string) $qp['username'];
            }
            if ($password === '' && !empty($qp['password'])) {
                $password = (string) $qp['password'];
            }
        }
    }

    return [
        'line' => $line,
        'base_url' => dns_normalize_base($dns),
        'username' => $username,
        'password' => $password,
    ];
}

function users_create_find_dns_row(SQLite3 $db, string $baseUrl): ?array
{
    dns_ensure_schema($db);
    $baseUrl = rtrim(dns_normalize_base($baseUrl), '/');
    foreach (dns_fetch_servers($db, true) as $server) {
        if (rtrim((string) ($server['base_url'] ?? ''), '/') === $baseUrl) {
            return $server;
        }
    }
    return null;
}

$db = new SQLite3("./api/.ansdb.db");
$db->exec("CREATE TABLE IF NOT EXISTS ibo(
    id INTEGER PRIMARY KEY NOT NULL,
    mac_address VARCHAR(100),
    key VARCHAR(100),
    username VARCHAR(100),
    password VARCHAR(100),
    expire_date VARCHAR(100),
    epg_url VARCHAR(100),
    title VARCHAR(100),
    url VARCHAR(100),
    type VARCHAR(100),
    id_user INTEGER,
    playlistpassword VARCHAR(100),
    active INTEGER,
    device_type VARCHAR(20)
)");
dns_ensure_schema($db);
require_once __DIR__ . "/includes/panel_bootstrap.php";
panel_add_column_if_missing($db, 'ibo', 'device_type', "VARCHAR(20)");

$db3 = new SQLite3('./api/.payment_links.db');
$db3->exec("CREATE TABLE IF NOT EXISTS payment_links (
    id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    mac_address VARCHAR(100) NOT NULL,
    payment_link VARCHAR(255) NOT NULL
)");

if (isset($_POST["submit"])) {
    $rawMac   = $_POST["mac_address"] ?? '';
    $forceRoku = !empty($_POST["is_roku"]);
    [$address1, $deviceType] = users_create_normalize_device($rawMac, $forceRoku);

    $ne = date("2050-12-20");
    if ($storeType === 2) {
        $ne = date('2050-12-20', strtotime('+1 year'));
    }

    $line             = $_POST["url"] ?? "";
    $playlistpassword = $_POST["playlistpassword"] ?? "";
    $postPassword     = $_POST["password"] ?? "";
    $postDns          = $_POST["dns"] ?? "";
    $postUsername     = $_POST["username"] ?? "";

    $parsedXtream = users_create_parse_xtream_url($line, $postUsername, $postPassword, $postDns);
    $postDns = $parsedXtream['base_url'];
    $postUsername = $parsedXtream['username'];
    $postPassword = $parsedXtream['password'];

    if ($activationMode !== 'ios' && !$isAdmin) {
        $dbUsers = new SQLite3("./api/.anspanel.db");
        $res     = $dbUsers->query("SELECT mac_amount FROM USERS WHERE id = '$id'");
        $macCount = (int) ($res->fetchArray()['mac_amount'] ?? 0);
        $dbUsers->close();

        $res          = $db->query("SELECT COUNT(*) as count FROM ibo WHERE id_user = '$id' AND active = 1 AND expire_date > date('now')");
        $macCountInUse = (int) ($res->fetchArray()['count'] ?? 0);

        if ($macCountInUse >= $macCount) {
            $limited = true;
        }
    }

    if (!$limited && $activationMode === 'ios') {
        try {
            $mac = users_create_normalize_ios_mac($rawMac);
            $deviceKey = strtoupper(preg_replace('/[^A-Z0-9]/', '', trim($_POST['device_key'] ?? '')));
            if (strlen($deviceKey) < 8 || strlen($deviceKey) > 32) {
                throw new Exception('A chave do aparelho iOS deve ter entre 8 e 32 caracteres.');
            }
            if ($postDns === '' || $postUsername === '' || $postPassword === '') {
                throw new Exception('Informe uma URL M3U Xtream completa com username e password.');
            }

            $dnsRow = users_create_find_dns_row($db, $postDns);
            $dnsCode = $dnsRow ? (string) ($dnsRow['codigo'] ?? '') : '';
            $host = parse_url($postDns, PHP_URL_HOST) ?: 'manual';
            $logicalPrefix = $dnsCode !== '' ? strtolower($dnsCode) : strtolower($host);
            $usernameLogico = $logicalPrefix . ':' . $postUsername;
            $displayName = $postUsername . ' (' . strtoupper($dnsCode !== '' ? $dnsCode : $host) . ')';
            $trialDays = max(1, (int) ($dnsRow['trial_days'] ?? 365));
            $expDate = date('Y-m-d', strtotime('+' . $trialDays . ' days'));
            $requireApproval = get_setting('alphax_require_approval', '0') === '1';
            $userStatus = $requireApproval ? 'pending' : 'active';
            $entStatus = $requireApproval ? 'pending' : 'active';
            $featuresJson = json_encode([
                'allowM3UUpload' => true,
                'allowM3UURL' => true,
                'allowXtreamLogin' => true,
            ]);

            $axDb = alphax_db();
            $tablesExist = $axDb->querySingle("SELECT name FROM sqlite_master WHERE type='table' AND name='alphax_users'");
            if (!$tablesExist) {
                require __DIR__ . '/api/migrate-alphax.php';
                $axDb = alphax_db();
            }

            $axDb->exec('BEGIN IMMEDIATE');
            try {
                $existStmt = $axDb->prepare('SELECT id, max_devices FROM alphax_users WHERE username = :u LIMIT 1');
                $existStmt->bindValue(':u', $usernameLogico, SQLITE3_TEXT);
                $existRow = $existStmt->execute()->fetchArray(SQLITE3_ASSOC);

                if ($existRow) {
                    $userId = (int) $existRow['id'];
                    $maxDevices = max(1, (int) ($existRow['max_devices'] ?? 1));
                    $upd = $axDb->prepare(
                        'UPDATE alphax_users SET
                            display_name = :d,
                            expires_at = :e,
                            features_json = :f,
                            status = :s,
                            dns_codigo = :cod,
                            preset_xtream_url = :url,
                            preset_xtream_user = :user,
                            preset_xtream_pass = :pass
                         WHERE id = :id'
                    );
                    $upd->bindValue(':id', $userId, SQLITE3_INTEGER);
                } else {
                    $maxDevices = 1;
                    $upd = $axDb->prepare(
                        'INSERT INTO alphax_users
                            (username, display_name, expires_at, features_json, status, dns_codigo,
                             preset_xtream_url, preset_xtream_user, preset_xtream_pass, max_devices)
                         VALUES (:u, :d, :e, :f, :s, :cod, :url, :user, :pass, :md)'
                    );
                    $upd->bindValue(':u', $usernameLogico, SQLITE3_TEXT);
                    $upd->bindValue(':md', $maxDevices, SQLITE3_INTEGER);
                }
                $upd->bindValue(':d', $displayName, SQLITE3_TEXT);
                $upd->bindValue(':e', $expDate, SQLITE3_TEXT);
                $upd->bindValue(':f', $featuresJson, SQLITE3_TEXT);
                $upd->bindValue(':s', $userStatus, SQLITE3_TEXT);
                $upd->bindValue(':cod', $dnsCode, SQLITE3_TEXT);
                $upd->bindValue(':url', $postDns, SQLITE3_TEXT);
                $upd->bindValue(':user', $postUsername, SQLITE3_TEXT);
                $upd->bindValue(':pass', $postPassword, SQLITE3_TEXT);
                $upd->execute();

                if (!$existRow) {
                    $userId = (int) $axDb->lastInsertRowID();
                }

                $cntStmt = $axDb->prepare(
                    "SELECT COUNT(*) FROM alphax_entitlements
                     WHERE user_id=:uid AND status='active' AND mac_address!=:mac"
                );
                $cntStmt->bindValue(':uid', $userId, SQLITE3_INTEGER);
                $cntStmt->bindValue(':mac', $mac, SQLITE3_TEXT);
                $activeCount = (int) $cntStmt->execute()->fetchArray()[0];
                if ($activeCount >= $maxDevices) {
                    throw new Exception('Limite de aparelhos iOS atingido para este cliente.');
                }

                $token = alphax_random_token();
                $pair = $axDb->prepare(
                    "INSERT INTO alphax_pair_codes
                        (mac_address, device_key, status, claimed_user_id, pair_token, expires_at)
                     VALUES (:mac, :key, 'claimed', :uid, :tok, datetime('now', '+30 days'))
                     ON CONFLICT(mac_address) DO UPDATE SET
                        device_key=:key,
                        status='claimed',
                        claimed_user_id=:uid,
                        pair_token=:tok,
                        expires_at=datetime('now', '+30 days')"
                );
                $pair->bindValue(':mac', $mac, SQLITE3_TEXT);
                $pair->bindValue(':key', $deviceKey, SQLITE3_TEXT);
                $pair->bindValue(':uid', $userId, SQLITE3_INTEGER);
                $pair->bindValue(':tok', $token, SQLITE3_TEXT);
                $pair->execute();

                $ent = $axDb->prepare(
                    "INSERT INTO alphax_entitlements
                        (mac_address, user_id, source, pair_token, status, last_validated_at)
                     VALUES (:mac, :uid, 'panel', :tok, :s, datetime('now'))
                     ON CONFLICT(mac_address, source) DO UPDATE SET
                        user_id=:uid,
                        pair_token=:tok,
                        status=:s,
                        last_validated_at=datetime('now'),
                        updated_at=datetime('now')"
                );
                $ent->bindValue(':mac', $mac, SQLITE3_TEXT);
                $ent->bindValue(':uid', $userId, SQLITE3_INTEGER);
                $ent->bindValue(':tok', $token, SQLITE3_TEXT);
                $ent->bindValue(':s', $entStatus, SQLITE3_TEXT);
                $ent->execute();

                $axDb->exec('COMMIT');
                $flash = $requireApproval
                    ? 'iOS AlphaX cadastrado e aguardando aprovacao.'
                    : 'iOS AlphaX ativado. O app vai liberar no proximo polling.';
                $flashKind = 'success';
                $activationMode = 'ios';
            } catch (Throwable $e) {
                $axDb->exec('ROLLBACK');
                throw $e;
            }
        } catch (Throwable $e) {
            $flash = 'Erro na ativacao iOS AlphaX: ' . $e->getMessage();
            $flashKind = 'error';
            $activationMode = 'ios';
        }
    } elseif (!$limited) {
        if ($deviceType === 'ios') {
            $flash = 'Este ID parece ser iOS. Use o modo iOS AlphaX para criar o pareamento correto.';
            $flashKind = 'error';
        } else {
        $postKey   = $_POST["key"] ?? "";
        $postEpg   = $_POST["epg_url"] ?? "";
        $postTitle = $_POST["title"] ?? "";
        $postType  = $_POST["type"] ?? "0";

        $stmtIns = $db->prepare("INSERT INTO ibo (
            mac_address, key, username, password, expire_date, dns, epg_url, title, url, type, id_user, playlistpassword, active, device_type
        ) VALUES (
            :mac, :key, :username, :password, :expire, :dns, :epg, :title, :url, :type, :id_user, :plpass, 1, :dtype
        )");
        $stmtIns->bindValue(':mac',      $address1,         SQLITE3_TEXT);
        $stmtIns->bindValue(':key',      $postKey,          SQLITE3_TEXT);
        $stmtIns->bindValue(':username', $postUsername,     SQLITE3_TEXT);
        $stmtIns->bindValue(':password', $postPassword,     SQLITE3_TEXT);
        $stmtIns->bindValue(':expire',   $ne,               SQLITE3_TEXT);
        $stmtIns->bindValue(':dns',      $postDns,          SQLITE3_TEXT);
        $stmtIns->bindValue(':epg',      $postEpg,          SQLITE3_TEXT);
        $stmtIns->bindValue(':title',    $postTitle,        SQLITE3_TEXT);
        $stmtIns->bindValue(':url',      $line,             SQLITE3_TEXT);
        $stmtIns->bindValue(':type',     $postType,         SQLITE3_TEXT);
        $stmtIns->bindValue(':id_user',  $id,               SQLITE3_TEXT);
        $stmtIns->bindValue(':plpass',   $playlistpassword, SQLITE3_TEXT);
        $stmtIns->bindValue(':dtype',    $deviceType,       SQLITE3_TEXT);
        $stmtIns->execute();

        $paymentLink = $_POST["payment_link"] ?? '';
        $stmtCount   = $db3->prepare("SELECT COUNT(*) as count FROM payment_links WHERE mac_address = :mac");
        $stmtCount->bindValue(':mac', $address1, SQLITE3_TEXT);
        $countPaymentLink = (int) ($stmtCount->execute()->fetchArray()['count'] ?? 0);

        if ($countPaymentLink > 0) {
            $stmtUp = $db3->prepare("UPDATE payment_links SET payment_link = :link WHERE mac_address = :mac");
            $stmtUp->bindValue(':link', $paymentLink, SQLITE3_TEXT);
            $stmtUp->bindValue(':mac',  $address1,    SQLITE3_TEXT);
            $stmtUp->execute();
        } else {
            $stmtInsPay = $db3->prepare("INSERT INTO payment_links (mac_address, payment_link) VALUES (:mac, :link)");
            $stmtInsPay->bindValue(':mac',  $address1,    SQLITE3_TEXT);
            $stmtInsPay->bindValue(':link', $paymentLink, SQLITE3_TEXT);
            $stmtInsPay->execute();
        }

        header("Location: users.php");
        exit;
        }
    }
}

// ─── Page-level overrides consumed by includes/header.php ─────────
$page_heading  = t('devices.create.title');
$page_subtitle = t('devices.create.subtitle');
$page_action   = '<a class="onbr-btn onbr-btn--ghost" href="users.php">'
               . sf_icon('chevron.left', 16)
               . '<span>' . htmlspecialchars(t('devices.create.back')) . '</span></a>';

include "includes/header.php";
?>

<?php if ($limited): ?>
<div class="onbr-card" style="margin-bottom: var(--space-5); border-left: 3px solid var(--danger);">
    <div class="onbr-card__header" style="border: 0;">
        <div style="display: flex; gap: var(--space-3); align-items: flex-start;">
            <div style="color: var(--danger);"><?= sf_icon('exclamationmark.triangle', 20) ?></div>
            <div>
                <div class="onbr-headline"><?= htmlspecialchars(t('devices.create.limit_reached')) ?></div>
            </div>
        </div>
    </div>
</div>
<?php endif; ?>

<?php if ($flash): ?>
<div class="onbr-card" style="margin-bottom: var(--space-5); border-left: 3px solid <?= $flashKind === 'error' ? 'var(--danger)' : 'var(--success)' ?>;">
    <div class="onbr-card__header" style="border: 0;">
        <div style="display: flex; gap: var(--space-3); align-items: flex-start;">
            <div style="color: <?= $flashKind === 'error' ? 'var(--danger)' : 'var(--success)' ?>;">
                <?= sf_icon($flashKind === 'error' ? 'exclamationmark.triangle' : 'checkmark.circle', 20) ?>
            </div>
            <div>
                <div class="onbr-headline"><?= htmlspecialchars($flash) ?></div>
                <?php if ($flashKind === 'success' && $activationMode === 'ios'): ?>
                    <div style="margin-top: var(--space-3);">
                        <a class="onbr-btn onbr-btn--secondary" href="alphax_users.php">
                            <?= sf_icon('iphone', 16) ?><span>Ver clientes iOS</span>
                        </a>
                    </div>
                <?php endif; ?>
            </div>
        </div>
    </div>
</div>
<?php endif; ?>

<form method="post" id="onbrCreateForm" autocomplete="off">
    <div class="onbr-card" style="margin-bottom: var(--space-5);">
        <div class="onbr-card__header">
            <div>
                <div class="onbr-card__title">Tipo de ativacao</div>
            </div>
            <div style="color: var(--label-tertiary);"><?= sf_icon('switch.2', 20) ?></div>
        </div>
        <div class="onbr-card__body">
            <div style="display:grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: var(--space-3);">
                <label class="onbr-card" style="cursor:pointer; margin:0; border-color: var(--separator);">
                    <div class="onbr-card__body" style="display:flex; gap:var(--space-3); align-items:flex-start;">
                        <input type="radio" name="activation_mode" value="legacy" <?= $activationMode === 'ios' ? '' : 'checked' ?> style="margin-top:4px; accent-color: var(--accent);">
                        <div>
                            <div class="onbr-headline">IPTV/MAC legado</div>
                            <div class="onbr-caption onbr-muted">Grava em ibo para Roku, MAC e apps legados.</div>
                        </div>
                    </div>
                </label>
                <label class="onbr-card" style="cursor:pointer; margin:0; border-color: var(--separator);">
                    <div class="onbr-card__body" style="display:flex; gap:var(--space-3); align-items:flex-start;">
                        <input type="radio" name="activation_mode" value="ios" <?= $activationMode === 'ios' ? 'checked' : '' ?> style="margin-top:4px; accent-color: var(--accent);">
                        <div>
                            <div class="onbr-headline">iOS AlphaX</div>
                            <div class="onbr-caption onbr-muted">Cria usuario AlphaX, entitlement, token e pareamento do app iOS.</div>
                        </div>
                    </div>
                </label>
            </div>
        </div>
    </div>

    <!-- ─── Seção: Dispositivo ─────────────────────────────────────── -->
    <div class="onbr-card" style="margin-bottom: var(--space-5);">
        <div class="onbr-card__header">
            <div>
                <div class="onbr-card__title"><?= htmlspecialchars(t('devices.create.section_device')) ?></div>
            </div>
            <div style="color: var(--label-tertiary);"><?= sf_icon('tv', 20) ?></div>
        </div>
        <div class="onbr-card__body">
            <div class="onbr-field">
                <label class="onbr-field__label" for="mac_address"><?= htmlspecialchars(t('devices.create.field_mac')) ?></label>
                <input type="text" name="mac_address" id="mac_address"
                       class="onbr-input"
                       placeholder="EDC29C68-9428-4A24-A265-68DD031ACA50"
                       required>
                <div class="onbr-field__hint"><?= htmlspecialchars(t('devices.create.hint_mac')) ?></div>

                <div style="display: flex; align-items: center; gap: var(--space-2); margin-top: var(--space-3);">
                    <span class="onbr-caption onbr-muted"><?= htmlspecialchars(t('devices.create.type_label')) ?>:</span>
                    <span id="device_type_badge" class="onbr-badge onbr-badge--neutral">
                        <span class="onbr-badge__dot"></span>
                        <span id="device_type_label"><?= htmlspecialchars(t('devices.create.type_auto')) ?></span>
                    </span>
                </div>

                <label style="display: flex; align-items: center; gap: var(--space-2); margin-top: var(--space-3); cursor: pointer;">
                    <input type="checkbox" name="is_roku" id="is_roku" value="1"
                           style="width: 18px; height: 18px; accent-color: var(--accent);">
                    <span class="onbr-body"><?= htmlspecialchars(t('devices.create.is_roku')) ?></span>
                    <span class="onbr-caption onbr-muted"><?= htmlspecialchars(t('devices.create.is_roku_hint')) ?></span>
                </label>

                <div id="mac_preview" class="onbr-caption onbr-muted onbr-mono" style="margin-top: var(--space-2); min-height: 20px;"></div>
            </div>

            <div class="onbr-field" id="ios_key_field" style="margin-top: var(--space-4); display:none;">
                <label class="onbr-field__label" for="device_key">Chave do aparelho iOS</label>
                <input type="text" name="device_key" id="device_key"
                       class="onbr-input onbr-mono"
                       placeholder="Ex: ABCD1234"
                       autocomplete="off">
                <div class="onbr-field__hint">Use a chave exibida pelo app AlphaX na tela de ativacao. Ela tambem deve existir no pareamento pendente criado pelo app.</div>
            </div>
        </div>
    </div>

    <!-- ─── Seção: Fonte da playlist ──────────────────────────────── -->
    <div class="onbr-card" style="margin-bottom: var(--space-5);">
        <div class="onbr-card__header">
            <div>
                <div class="onbr-card__title"><?= htmlspecialchars(t('devices.create.section_source')) ?></div>
            </div>
            <div style="color: var(--label-tertiary);"><?= sf_icon('network', 20) ?></div>
        </div>
        <div class="onbr-card__body">
            <div class="onbr-field">
                <label class="onbr-field__label" for="url"><?= htmlspecialchars(t('devices.create.field_url')) ?></label>
                <input type="url" name="url" id="url"
                       class="onbr-input"
                       placeholder="http://servidor.com/get.php?username=X&password=Y&type=m3u_plus&output=m3u8"
                       required>
                <div class="onbr-field__hint"><?= htmlspecialchars(t('devices.create.hint_url')) ?></div>
            </div>

            <div style="display: grid; grid-template-columns: 1fr 1fr; gap: var(--space-4); margin-top: var(--space-4);">
                <div class="onbr-field">
                    <label class="onbr-field__label" for="username"><?= htmlspecialchars(t('devices.create.field_username')) ?></label>
                    <input type="text" name="username" id="username" class="onbr-input" autocomplete="off">
                    <div class="onbr-field__hint"><?= htmlspecialchars(t('devices.create.hint_username')) ?></div>
                </div>
                <div class="onbr-field">
                    <label class="onbr-field__label" for="password"><?= htmlspecialchars(t('devices.create.field_password')) ?></label>
                    <input type="text" name="password" id="password" class="onbr-input" autocomplete="off">
                </div>
            </div>
        </div>
    </div>

    <!-- ─── Seção: Cobrança ───────────────────────────────────────── -->
    <div class="onbr-card" style="margin-bottom: var(--space-5);">
        <div class="onbr-card__header">
            <div>
                <div class="onbr-card__title"><?= htmlspecialchars(t('devices.create.section_billing')) ?></div>
            </div>
            <div style="color: var(--label-tertiary);"><?= sf_icon('creditcard', 20) ?></div>
        </div>
        <div class="onbr-card__body">
            <div class="onbr-field">
                <label class="onbr-field__label" for="payment_link">
                    <?= htmlspecialchars(t('devices.create.field_payment')) ?>
                    <span class="onbr-caption onbr-muted" style="margin-left: 6px;">(<?= htmlspecialchars(t('common.optional')) ?>)</span>
                </label>
                <input type="url" name="payment_link" id="payment_link" class="onbr-input" placeholder="https://">
                <div class="onbr-field__hint"><?= htmlspecialchars(t('devices.create.hint_payment')) ?></div>
            </div>
        </div>
    </div>

    <!-- Hidden fields (contract preserved) ───────────────────────── -->
    <input type="hidden" name="dns" id="dns" value="">
    <input type="hidden" name="key" value="">
    <input type="hidden" name="epg_url" value="">
    <input type="hidden" name="title" id="title" value="">
    <input type="hidden" name="type" value="0">
    <input type="hidden" name="expire_date" value="2050-12-20">
    <input type="hidden" name="playlistpassword" value="">

    <div style="display: flex; justify-content: flex-end; gap: var(--space-3); margin-top: var(--space-5);">
        <a class="onbr-btn onbr-btn--secondary" href="users.php"><?= htmlspecialchars(t('common.cancel')) ?></a>
        <button type="submit" name="submit" class="onbr-btn onbr-btn--primary">
            <?= sf_icon('plus', 16) ?>
            <span><?= htmlspecialchars(t('devices.create.submit')) ?></span>
        </button>
    </div>
</form>

<script>
(function(){
    var macInput  = document.getElementById('mac_address');
    var rokuChk   = document.getElementById('is_roku');
    var typeBadge = document.getElementById('device_type_badge');
    var typeLabel = document.getElementById('device_type_label');
    var preview   = document.getElementById('mac_preview');
    var urlInput  = document.getElementById('url');
    var userInp   = document.getElementById('username');
    var passInp   = document.getElementById('password');
    var dnsInp    = document.getElementById('dns');
    var titleInp  = document.getElementById('title');
    var modeInputs = document.querySelectorAll('input[name="activation_mode"]');
    var iosKeyField = document.getElementById('ios_key_field');
    var iosKeyInput = document.getElementById('device_key');
    var submitText = document.querySelector('#onbrCreateForm button[type="submit"] span');

    var T = {
        ios:     <?= json_encode(t('devices.type_ios')) ?>,
        roku:    <?= json_encode(t('devices.type_roku')) ?>,
        mac:     <?= json_encode(t('devices.type_mac')) ?>,
        unknown: <?= json_encode(t('devices.type_unknown')) ?>,
        auto:    <?= json_encode(t('devices.create.type_auto')) ?>,
        preview: <?= json_encode(t('devices.create.mac_preview')) ?>
    };

    function detect(raw) {
        var clean = (raw || '').replace(/[^A-Za-z0-9]/g, '').toUpperCase();
        if (!clean) return { type: 'auto', final: '' };
        if (clean.substring(0, 4) === 'ROKU') {
            return { type: 'roku', final: clean };
        }
        var hex = clean.replace(/[^A-F0-9]/g, '');
        if (hex.length === 32) {
            return {
                type: 'ios',
                final: hex.substr(0,8) + '-' + hex.substr(8,4) + '-' + hex.substr(12,4) + '-' + hex.substr(16,4) + '-' + hex.substr(20,12)
            };
        }
        if (hex.length >= 12) {
            if (rokuChk && rokuChk.checked) {
                return { type: 'roku', final: 'ROKU' + hex.substring(0, 12) };
            }
            return { type: 'mac', final: hex.substring(0, 12).match(/.{2}/g).join(':') };
        }
        return { type: 'unknown', final: clean };
    }

    function setBadgeVariant(type) {
        typeBadge.classList.remove('onbr-badge--accent','onbr-badge--success','onbr-badge--warning','onbr-badge--neutral','onbr-badge--info');
        var cls = 'onbr-badge--neutral';
        if (type === 'ios')  cls = 'onbr-badge--accent';
        if (type === 'roku') cls = 'onbr-badge--warning';
        if (type === 'mac')  cls = 'onbr-badge--info';
        typeBadge.classList.add(cls);
    }

    function update() {
        var r = detect(macInput.value);
        setBadgeVariant(r.type);
        typeLabel.textContent = r.type === 'auto' ? T.auto : (T[r.type] || T.unknown);
        preview.textContent = r.final ? (T.preview + ' ' + r.final) : '';
    }

    function currentMode() {
        var checked = document.querySelector('input[name="activation_mode"]:checked');
        return checked ? checked.value : 'legacy';
    }

    function updateMode() {
        var isIos = currentMode() === 'ios';
        iosKeyField.style.display = isIos ? '' : 'none';
        iosKeyInput.required = isIos;
        if (rokuChk) rokuChk.closest('label').style.display = isIos ? 'none' : 'flex';
        if (submitText) submitText.textContent = isIos ? 'Ativar iOS AlphaX' : <?= json_encode(t('devices.create.submit')) ?>;
    }

    function parseUrl() {
        try {
            var u = new URL(urlInput.value);
            var user = u.searchParams.get('username') || '';
            var pass = u.searchParams.get('password') || '';
            if (user && !userInp.value) userInp.value = user;
            if (pass && !passInp.value) passInp.value = pass;
            dnsInp.value = u.origin;
            if (!titleInp.value) titleInp.value = u.hostname;
        } catch(e) {}
    }

    rokuChk.addEventListener('change', update);
    macInput.addEventListener('input', update);
    urlInput.addEventListener('change', parseUrl);
    urlInput.addEventListener('paste', function(){ setTimeout(parseUrl, 100); });
    modeInputs.forEach(function(input){ input.addEventListener('change', updateMode); });
    updateMode();
    update();
})();
</script>

<?php
$db->close();
$db3->close();
include "includes/footer.php";
