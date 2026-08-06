<?php
/**
 * Public activation page — no admin login required.
 *
 * Fluxo em 3 telas:
 *   1) credentials — Código DNS + usuário + senha  → valida no Xtream
 *   2) device      — MAC + chave do aparelho        → completa ativação
 *   3) done        — Sucesso / aguardando aprovação
 *
 * O código/usuário/senha da tela 1 são salvos automaticamente como
 * playlist Xtream do aparelho — sem tela opcional de playlist.
 */

ini_set('display_errors', 0);

require __DIR__ . '/api/alphax/_lib.php';
require_once __DIR__ . '/api/alphax/_xtream_validate.php';
require_once __DIR__ . '/api/alphax/_log.php';
require __DIR__ . '/includes/alphax_strings.php';
require_once __DIR__ . '/includes/panel_bootstrap.php';
panel_bootstrap(__DIR__);
require __DIR__ . '/includes/settings.php';
require_once __DIR__ . '/includes/dns_schema.php';

$lang = ax_lang();

$db = alphax_db();

// Ensure alphax schema (first-run convenience).
$tablesExist = $db->querySingle("SELECT name FROM sqlite_master WHERE type='table' AND name='alphax_pair_codes'");
if (!$tablesExist) {
    require __DIR__ . '/api/migrate-alphax.php';
    $db = alphax_db();
}

$requireApproval = get_setting('alphax_require_approval', '0') === '1';

if (session_status() !== PHP_SESSION_ACTIVE) { session_start(); }

// $view controls which form is rendered
$view      = 'credentials'; // credentials | device | done
$flash     = '';
$flashKind = '';

// ─── Tela device: ativar aparelho ────────────────────────────────────────
if (
    $_SERVER['REQUEST_METHOD'] === 'POST'
    && ($_POST['step'] ?? '') === 'device'
    && !empty($_SESSION['ax_xtream_validated'])
) {
    $view = 'device';
    $creds = $_SESSION['ax_xtream_validated'];

    $codigo   = $creds['codigo'];
    $usuario  = $creds['usuario'];
    $senha    = $creds['senha'];
    $dnsRow   = $creds['dns_row'];
    $userInfo = $creds['user_info'];

    // Normalize MAC input
    $rawMac  = strtoupper(trim($_POST['mac_address'] ?? ''));
    $compMac = strtoupper(preg_replace('/[^0-9A-F]/', '', $rawMac));
    $mac     = strlen($compMac) === 12 ? implode(':', str_split($compMac, 2)) : $rawMac;

    $key = strtoupper(preg_replace('/[^A-Z0-9]/', '', trim($_POST['device_key'] ?? '')));

    if (!preg_match('/^[0-9A-F]{2}(:[0-9A-F]{2}){5}$/', $mac)) {
        $flash = ax_t('activate.error_mac');
        $flashKind = 'error';
    } elseif (strlen($key) < 8 || strlen($key) > 32) {
        $flash = ax_t('activate.error_key');
        $flashKind = 'error';
    } else {
        // Validate pair code
        $pair = $db->prepare('SELECT * FROM alphax_pair_codes WHERE mac_address = :mac LIMIT 1');
        $pair->bindValue(':mac', $mac, SQLITE3_TEXT);
        $pairRow = $pair->execute()->fetchArray(SQLITE3_ASSOC);

        if (!$pairRow) {
            $flash = ax_t('activate.error_not_found');
            $flashKind = 'error';
        } elseif (strtotime($pairRow['expires_at']) < time()) {
            $flash = ax_t('activate.error_expired');
            $flashKind = 'error';
        } elseif (!hash_equals(strtoupper((string)$pairRow['device_key']), $key)) {
            $flash = ax_t('activate.error_key_mismatch');
            $flashKind = 'error';
        } else {
            $usernameLogico = strtolower($codigo) . ':' . $usuario;
            $displayName    = $usuario . ' (' . strtoupper($codigo) . ')';
            $defaultFeatures = json_encode([
                'allowM3UUpload'   => true,
                'allowM3UURL'      => true,
                'allowXtreamLogin' => true,
            ]);

            $expDate = date('Y-m-d', strtotime('+365 days'));
            if (!empty($userInfo['exp_date']) && (int)$userInfo['exp_date'] > 0) {
                $expDate = date('Y-m-d', (int)$userInfo['exp_date']);
            }

            $userStatus = $requireApproval ? 'pending' : 'active';
            $entStatus  = $requireApproval ? 'pending' : 'active';

            // Check if client already exists (for credit debit logic)
            $existStmt = $db->prepare('SELECT id, max_devices FROM alphax_users WHERE username = :u LIMIT 1');
            $existStmt->bindValue(':u', $usernameLogico, SQLITE3_TEXT);
            $existRow = $existStmt->execute()->fetchArray(SQLITE3_ASSOC);

            $isNewClient = !$existRow;

            if ($isNewClient) {
                $ownerId = (int)($dnsRow['owner_user_id'] ?? 1);
                $panelDb = new SQLite3(__DIR__ . '/api/.anspanel.db');
                $macAmt  = (int)$panelDb->querySingle("SELECT mac_amount FROM USERS WHERE id = $ownerId");
                if ($macAmt < 1) {
                    alphax_log('activate_no_credits', ['dns_codigo' => $codigo, 'owner_id' => $ownerId, 'mac' => $mac]);
                    $flash = 'Revendedor sem créditos disponíveis. Contate seu revendedor.';
                    $flashKind = 'error';
                    $panelDb->close();
                }
            }

            if ($flash === '') {
                $db->exec('BEGIN IMMEDIATE');
                try {
                    if ($existRow) {
                        $userId     = (int)$existRow['id'];
                        $maxDevices = (int)($existRow['max_devices'] ?? 1);
                        $upd = $db->prepare(
                            'UPDATE alphax_users SET
                                status             = :s,
                                dns_codigo         = :cod,
                                preset_xtream_url  = :url,
                                preset_xtream_user = :user,
                                preset_xtream_pass = :pass,
                                expires_at         = :exp
                             WHERE id = :id'
                        );
                        $upd->bindValue(':s',    $userStatus,         SQLITE3_TEXT);
                        $upd->bindValue(':cod',  $codigo,             SQLITE3_TEXT);
                        $upd->bindValue(':url',  $dnsRow['base_url'], SQLITE3_TEXT);
                        $upd->bindValue(':user', $usuario,            SQLITE3_TEXT);
                        $upd->bindValue(':pass', $senha,              SQLITE3_TEXT);
                        $upd->bindValue(':exp',  $expDate,            SQLITE3_TEXT);
                        $upd->bindValue(':id',   $userId,             SQLITE3_INTEGER);
                        $upd->execute();
                    } else {
                        $maxDevices = 1;
                        $ins = $db->prepare(
                            'INSERT INTO alphax_users
                                (username, display_name, features_json, status, dns_codigo,
                                 preset_xtream_url, preset_xtream_user, preset_xtream_pass,
                                 expires_at, max_devices)
                             VALUES (:u,:d,:f,:s,:cod,:url,:user,:pass,:exp,:md)'
                        );
                        $ins->bindValue(':u',    $usernameLogico,     SQLITE3_TEXT);
                        $ins->bindValue(':d',    $displayName,        SQLITE3_TEXT);
                        $ins->bindValue(':f',    $defaultFeatures,    SQLITE3_TEXT);
                        $ins->bindValue(':s',    $userStatus,         SQLITE3_TEXT);
                        $ins->bindValue(':cod',  $codigo,             SQLITE3_TEXT);
                        $ins->bindValue(':url',  $dnsRow['base_url'], SQLITE3_TEXT);
                        $ins->bindValue(':user', $usuario,            SQLITE3_TEXT);
                        $ins->bindValue(':pass', $senha,              SQLITE3_TEXT);
                        $ins->bindValue(':exp',  $expDate,            SQLITE3_TEXT);
                        $ins->bindValue(':md',   1,                   SQLITE3_INTEGER);
                        $ins->execute();
                        $userId = (int)$db->lastInsertRowID();
                    }

                    // Check max_devices limit (same MAC re-activation always allowed)
                    $cntStmt = $db->prepare(
                        "SELECT COUNT(*) FROM alphax_entitlements
                         WHERE user_id=:uid AND status='active' AND mac_address!=:mac"
                    );
                    $cntStmt->bindValue(':uid', $userId, SQLITE3_INTEGER);
                    $cntStmt->bindValue(':mac', $mac,    SQLITE3_TEXT);
                    $activeCount = (int)$cntStmt->execute()->fetchArray()[0];

                    if ($activeCount >= $maxDevices) {
                        $db->exec('ROLLBACK');
                        $flash = 'Limite de aparelhos atingido. Desative o aparelho antigo no app antes de ativar este.';
                        $flashKind = 'error';
                    } else {
                        $token = alphax_random_token();
                        $upd2 = $db->prepare(
                            "UPDATE alphax_pair_codes
                             SET status='claimed', claimed_user_id=:uid, pair_token=:tok
                             WHERE mac_address=:mac"
                        );
                        $upd2->bindValue(':uid', $userId, SQLITE3_INTEGER);
                        $upd2->bindValue(':tok', $token,  SQLITE3_TEXT);
                        $upd2->bindValue(':mac', $mac,    SQLITE3_TEXT);
                        $upd2->execute();

                        $ent = $db->prepare(
                            "INSERT INTO alphax_entitlements
                             (mac_address, user_id, source, pair_token, status, last_validated_at)
                             VALUES (:mac, :uid, 'panel', :tok, :s, datetime('now'))
                             ON CONFLICT(mac_address, source) DO UPDATE SET
                                user_id=:uid, pair_token=:tok, status=:s,
                                last_validated_at=datetime('now'), updated_at=datetime('now')"
                        );
                        $ent->bindValue(':mac', $mac,       SQLITE3_TEXT);
                        $ent->bindValue(':uid', $userId,    SQLITE3_INTEGER);
                        $ent->bindValue(':tok', $token,     SQLITE3_TEXT);
                        $ent->bindValue(':s',   $entStatus, SQLITE3_TEXT);
                        $ent->execute();

                        $db->exec('COMMIT');

                        alphax_log('activate_success', [
                            'mac'       => $mac,
                            'user_id'   => $userId,
                            'username'  => $usernameLogico,
                            'dns'       => $codigo,
                            'new_client'=> $isNewClient,
                        ]);

                        // Debit mac_amount after successful commit
                        if ($isNewClient) {
                            $ownerId = (int)($dnsRow['owner_user_id'] ?? 1);
                            $panelDb = new SQLite3(__DIR__ . '/api/.anspanel.db');
                            $panelDb->exec("UPDATE USERS SET mac_amount=mac_amount-1 WHERE id=$ownerId AND mac_amount>0");
                            $panelDb->close();
                        }

                        unset($_SESSION['ax_xtream_validated']);

                        $flash     = $requireApproval
                            ? ax_t('activate.pending_approval')
                            : ax_t('activate.success');
                        $flashKind = 'success';
                        $view      = 'done';
                    }
                } catch (Throwable $e) {
                    $db->exec('ROLLBACK');
                    alphax_log('activate_exception', ['mac' => $mac ?? '', 'error' => $e->getMessage(), 'file' => $e->getFile() . ':' . $e->getLine()]);
                    $flash     = 'Erro interno ao ativar. Tente novamente ou contate o suporte.';
                    $flashKind = 'error';
                }
            }
        }
    }
}

// ─── Tela credentials: validar Xtream ────────────────────────────────────
elseif ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['step'] ?? '') === 'credentials') {
    $codigo  = strtolower(trim($_POST['codigo']  ?? ''));
    $usuario = trim($_POST['usuario'] ?? '');
    $senha   = $_POST['senha'] ?? '';

    if ($codigo === '') {
        $flash = 'Código do servidor é obrigatório.';
        $flashKind = 'error';
    } elseif ($usuario === '' || $senha === '') {
        $flash = 'Usuário e senha são obrigatórios.';
        $flashKind = 'error';
    } else {
        $dnsDb  = new SQLite3(__DIR__ . '/api/.ansdb.db');
        dns_ensure_schema($dnsDb);
        $servers = dns_fetch_servers($dnsDb, true);
        $dnsRow  = dns_find_server_by_code($servers, $codigo);
        $dnsDb->close();

        if (!$dnsRow) {
            alphax_log('activate_dns_not_found', ['codigo' => $codigo]);
            $flash = 'Código de servidor não encontrado. Verifique o código fornecido pelo seu revendedor (ex: ALPHA01).';
            $flashKind = 'error';
        } else {
            $userInfo = false;
            try {
                $userInfo = alphax_validate_xtream($dnsRow, $usuario, $senha);
            } catch (RuntimeException $e) {
                $flash = $e->getMessage();
                $flashKind = 'error';
            }

            if ($flash === '' && $userInfo === false) {
                alphax_log('activate_xtream_invalid_creds', ['dns' => $codigo, 'usuario' => $usuario, 'base_url' => $dnsRow['base_url'] ?? '?']);
                $flash = 'Usuário ou senha inválidos no servidor de streaming. Verifique e tente novamente.';
                $flashKind = 'error';
            }

            if ($flash === '') {
                // Credentials OK — store in session and advance to device form
                $_SESSION['ax_xtream_validated'] = [
                    'codigo'   => strtolower((string) $dnsRow['codigo']),
                    'usuario'  => $usuario,
                    'senha'    => $senha,
                    'dns_row'  => $dnsRow,
                    'user_info'=> $userInfo,
                    'expires'  => time() + 1800, // 30 min window
                ];
                $view      = 'device';
                $flash     = 'Credenciais validadas. Agora informe os dados do aparelho.';
                $flashKind = 'success';
            }
        }
    }
}

// ─── Retorno à tela device se sessão ainda válida ────────────────────────
elseif (!empty($_SESSION['ax_xtream_validated'])) {
    $creds = $_SESSION['ax_xtream_validated'];
    if (!empty($creds['expires']) && $creds['expires'] > time()) {
        $view = 'device';
    } else {
        unset($_SESSION['ax_xtream_validated']);
    }
}

$prefillMac = strtoupper(trim($_GET['mac'] ?? ''));
$prefillKey = strtoupper(trim($_GET['key'] ?? ''));
$langLinks  = ax_lang_links('activate.php');

// Display labels for the device screen
$validatedUser = $_SESSION['ax_xtream_validated']['usuario'] ?? '';
$validatedCod  = strtoupper($_SESSION['ax_xtream_validated']['codigo'] ?? '');
?>
<!DOCTYPE html>
<html lang="<?= htmlspecialchars($lang) ?>">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <title><?= htmlspecialchars(ax_t('activate.title')) ?></title>
    <link rel="stylesheet" href="css/onbr-design.css">
    <style>
        body {
            min-height: 100vh;
            display: flex; align-items: center; justify-content: center;
            margin: 0; padding: 24px;
            background: linear-gradient(180deg, #0A0714 0%, #2D1450 60%, #150F28 100%);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Inter", sans-serif;
            color: #FFFFFF;
        }
        .activate-shell { width: 100%; max-width: 520px; }
        .lang-switcher {
            display: flex; gap: 8px; justify-content: center;
            margin-bottom: 20px; flex-wrap: wrap;
        }
        .lang-switcher a {
            padding: 6px 12px; border-radius: 999px;
            background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.10);
            color: rgba(255,255,255,0.7); font-size: 12px; font-weight: 600;
            text-decoration: none; letter-spacing: 0.02em;
        }
        .lang-switcher a.active { background: rgba(123,47,212,0.4); border-color: rgba(255,215,0,0.4); color: #fff; }
        .activate-card {
            background: rgba(255,255,255,0.04);
            border: 1px solid rgba(255,255,255,0.10);
            border-radius: 20px; padding: 32px;
            backdrop-filter: blur(20px);
        }
        .activate-card h1 {
            font-size: 28px; font-weight: 700; margin: 0 0 8px 0;
            letter-spacing: -0.02em;
        }
        .activate-card .subtitle {
            color: rgba(255,255,255,0.65); font-size: 15px;
            margin-bottom: 24px; line-height: 1.45;
        }
        .activate-card label {
            display: block; font-size: 12px; font-weight: 600;
            text-transform: uppercase; letter-spacing: 0.04em;
            color: rgba(255,255,255,0.55);
            margin: 16px 0 8px;
        }
        .activate-card input[type=text],
        .activate-card input[type=password],
        .activate-card input[type=file] {
            width: 100%; box-sizing: border-box;
            background: rgba(255,255,255,0.06);
            border: 1px solid rgba(255,255,255,0.12); border-radius: 12px;
            padding: 14px 16px; color: #fff; font-size: 16px;
        }
        .activate-card input[type=text].mono,
        .activate-card input[type=password].mono {
            font-family: ui-monospace, SF Mono, Menlo, monospace;
            letter-spacing: 0.04em; font-size: 18px;
        }
        .activate-card input:focus {
            outline: none; border-color: #7B2FD4;
            background: rgba(123,47,212,0.10);
        }
        .activate-card button.primary,
        .activate-card a.primary {
            display: block; text-align: center; text-decoration: none;
            width: 100%; margin-top: 24px; padding: 16px;
            border: none; border-radius: 14px;
            background: linear-gradient(135deg, #FFD700 0%, #E89500 100%);
            color: #1a0d2e; font-size: 16px; font-weight: 700; cursor: pointer;
            transition: transform .1s ease;
            box-sizing: border-box;
        }
        .activate-card button.primary:active { transform: scale(0.98); }
        .activate-card a.back-link {
            display: block; text-align: center; text-decoration: none;
            margin-top: 14px; color: rgba(255,255,255,0.5); font-size: 13px;
        }
        .activate-card a.back-link:hover { color: rgba(255,255,255,0.8); }
        .activate-card a.skip {
            display: block; text-align: center; text-decoration: none;
            margin-top: 12px; padding: 12px; color: rgba(255,255,255,0.7);
            font-size: 14px;
        }
        .flash {
            margin-bottom: 20px; padding: 14px 16px;
            border-radius: 12px; font-size: 14px; line-height: 1.4;
        }
        .flash--success { background: rgba(52,199,89,0.15); border: 1px solid rgba(52,199,89,0.4); color: #B8F0BF; }
        .flash--error   { background: rgba(255,59,48,0.15); border: 1px solid rgba(255,59,48,0.4); color: #FFB8B8; }
        .hint { color: rgba(255,255,255,0.45); font-size: 12px; margin-top: 6px; }
        .verified-badge {
            display: inline-flex; align-items: center; gap: 6px;
            background: rgba(52,199,89,0.12); border: 1px solid rgba(52,199,89,0.3);
            border-radius: 8px; padding: 8px 12px; font-size: 13px;
            color: #B8F0BF; margin-bottom: 20px;
        }
        .step-indicator {
            display: flex; gap: 6px; margin-bottom: 24px;
        }
        .step-dot {
            height: 4px; border-radius: 2px; flex: 1;
            background: rgba(255,255,255,0.15);
        }
        .step-dot.active { background: #FFD700; }
        .step-dot.done   { background: rgba(52,199,89,0.6); }
    </style>
</head>
<body>
    <div class="activate-shell">
        <div class="lang-switcher">
            <?php foreach ($langLinks as $code => $info): ?>
                <a href="<?= htmlspecialchars($info['href']) ?>" class="<?= $info['active'] ? 'active' : '' ?>"><?= htmlspecialchars($info['label']) ?></a>
            <?php endforeach; ?>
        </div>

        <div class="activate-card">
            <?php if ($flash): ?>
                <div class="flash flash--<?= htmlspecialchars($flashKind) ?>">
                    <?= htmlspecialchars($flash) ?>
                </div>
            <?php endif; ?>

            <?php
            // Step indicator dots (2 passos: credenciais → dispositivo)
            $dotStates = [
                'credentials' => ['credentials' => 'active', 'device' => ''],
                'device'      => ['credentials' => 'done',   'device' => 'active'],
                'done'        => ['credentials' => 'done',   'device' => 'done'],
            ];
            $dots = $dotStates[$view] ?? $dotStates['credentials'];
            ?>
            <div class="step-indicator">
                <div class="step-dot <?= $dots['credentials'] ?>"></div>
                <div class="step-dot <?= $dots['device'] ?>"></div>
            </div>

            <?php if ($view === 'credentials'): ?>
                <h1><?= htmlspecialchars(ax_t('activate.title')) ?></h1>
                <p class="subtitle">Informe o código do seu servidor e suas credenciais de acesso.</p>

                <form method="POST" autocomplete="off">
                    <input type="hidden" name="step" value="credentials">

                    <label for="codigo">Código do Servidor</label>
                    <input type="text" class="mono" id="codigo" name="codigo"
                           placeholder="ex: ALPHA01"
                           required spellcheck="false" autocapitalize="none" autocorrect="off"
                           value="<?= htmlspecialchars($_POST['codigo'] ?? '') ?>">
                    <p class="hint">Código cadastrado no painel e fornecido pelo seu revendedor (ex: <b>ALPHA01</b>). URL direta não é aceita.</p>

                    <label for="usuario">Usuário</label>
                    <input type="text" id="usuario" name="usuario"
                           placeholder="seu.usuario"
                           required spellcheck="false" autocapitalize="off" autocorrect="off"
                           value="<?= htmlspecialchars($_POST['usuario'] ?? '') ?>">

                    <label for="senha">Senha</label>
                    <input type="password" id="senha" name="senha" required>

                    <button type="submit" class="primary">Verificar acesso</button>
                </form>

            <?php elseif ($view === 'device'): ?>
                <h1><?= htmlspecialchars(ax_t('activate.title')) ?></h1>

                <?php if ($validatedUser): ?>
                <div class="verified-badge">
                    <span>&#10003;</span>
                    <span><?= htmlspecialchars($validatedCod) ?> — <?= htmlspecialchars($validatedUser) ?></span>
                </div>
                <?php endif; ?>

                <p class="subtitle">Credenciais verificadas. Agora informe os dados do aparelho que aparece na tela do app.</p>

                <form method="POST" autocomplete="off">
                    <input type="hidden" name="step" value="device">

                    <label for="mac_address"><?= htmlspecialchars(ax_t('activate.mac_label')) ?></label>
                    <input type="text" class="mono" id="mac_address" name="mac_address"
                           placeholder="02:1A:2B:3C:4D:5E"
                           value="<?= htmlspecialchars($prefillMac) ?>"
                           required spellcheck="false" autocapitalize="characters">
                    <p class="hint"><?= htmlspecialchars(ax_t('activate.mac_hint')) ?></p>

                    <label for="device_key"><?= htmlspecialchars(ax_t('activate.key_label')) ?></label>
                    <input type="text" class="mono" id="device_key" name="device_key"
                           placeholder="ABCD-EFGH-JKLM"
                           value="<?= htmlspecialchars($prefillKey) ?>"
                           required spellcheck="false" autocapitalize="characters">
                    <p class="hint"><?= htmlspecialchars(ax_t('activate.key_hint')) ?></p>

                    <button type="submit" class="primary">Ativar aparelho</button>
                </form>

                <a class="back-link" href="activate.php">&#8592; Usar outras credenciais</a>

            <?php elseif ($view === 'done'): ?>
                <h1 style="font-size:48px; margin-bottom:8px;">&#10003;</h1>
                <p class="subtitle"><?= htmlspecialchars(ax_t('step2.saved')) ?></p>
                <p class="hint" style="text-align:center;">Você já pode fechar esta página. O app será liberado automaticamente.</p>
            <?php endif; ?>
        </div>
    </div>

    <script>
        (function () {
            var mac = document.getElementById('mac_address');
            var key = document.getElementById('device_key');
            if (mac) {
                mac.addEventListener('input', function (e) {
                    var v = e.target.value.toUpperCase().replace(/[^0-9A-F]/g, '').slice(0, 12);
                    var groups = []; for (var i = 0; i < v.length; i += 2) groups.push(v.substr(i, 2));
                    e.target.value = groups.join(':');
                });
            }
            if (key) {
                key.addEventListener('input', function (e) {
                    var v = e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 12);
                    var groups = []; for (var i = 0; i < v.length; i += 4) groups.push(v.substr(i, 4));
                    e.target.value = groups.join('-');
                });
            }
            var codigo = document.getElementById('codigo');
            if (codigo) {
                codigo.addEventListener('input', function (e) {
                    e.target.value = e.target.value.toUpperCase();
                });
            }
        })();

    </script>
</body>
</html>
