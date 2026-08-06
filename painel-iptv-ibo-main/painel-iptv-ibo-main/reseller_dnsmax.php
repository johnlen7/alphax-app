<?php
session_start();

if (!isset($_SESSION['id']) || !empty($_SESSION['admin'])) {
    header("Location: login.php");
    exit();
}

require_once __DIR__ . '/includes/panel_bootstrap.php';
panel_bootstrap(__DIR__);

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

$id_store = (int) $_SESSION['id'];

$db = new SQLite3("./api/.ansdb.db");
require_once __DIR__ . "/includes/dns_schema.php";
dns_ensure_schema($db);

// Busca todos os servidores DNS (para lookup de metadados)
$allServers = dns_fetch_servers($db, false);
usort($allServers, function (array $a, array $b): int {
    $d = (int)($b['is_default'] ?? 0) <=> (int)($a['is_default'] ?? 0);
    return $d !== 0 ? $d : ((int)($a['id'] ?? 0) <=> (int)($b['id'] ?? 0));
});
foreach ($allServers as &$s) {
    $s['base_url'] = dns_build_server_base_from_row($s);
}
unset($s);

// Mapas de lookup completos (necessário para resolver código/nome das origens)
$serverByCode = [];
$serverByBase = [];
foreach ($allServers as $server) {
    if ($server['base_url'] === '') continue;
    $code = strtoupper(trim((string)($server['codigo'] ?? '')));
    if ($code !== '') $serverByCode[$code] = $server;
    $serverByBase[$server['base_url']] = $server;
}

// Origens: apenas usuários DESTE revendedor
$usageByBase = [];
$res = $db->query("SELECT dns, url, dns_codigo FROM ibo WHERE id_user = $id_store");
while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
    $dnsBase = dns_normalize_base((string)($row['dns'] ?? ''));
    $urlBase = dns_normalize_base((string)($row['url'] ?? ''));
    $base = $dnsBase !== '' ? $dnsBase : $urlBase;
    if ($base === '') continue;
    if (!isset($usageByBase[$base])) $usageByBase[$base] = ['count_users' => 0, 'codes' => []];
    $usageByBase[$base]['count_users']++;
    $rowCode = strtoupper(trim((string)($row['dns_codigo'] ?? '')));
    if ($rowCode !== '') $usageByBase[$base]['codes'][$rowCode] = true;
}

// Servidores DNS disponíveis: apenas os que este revendedor já usa nos seus MACs
$targetServers = array_values(array_filter($allServers, fn($s) => $s['base_url'] !== '' && isset($usageByBase[$s['base_url']])));

$sourceEntries = [];
foreach ($usageByBase as $base => $info) {
    $sourceCode = '';
    $sourceName = '';
    $server = $serverByBase[$base] ?? null;
    if ($server) {
        $sourceCode = strtoupper(trim((string)($server['codigo'] ?? '')));
        $sourceName = (string)($server['name'] ?? '');
    } else {
        foreach (array_keys($info['codes']) as $c) {
            if (isset($serverByCode[$c])) { $sourceCode = $c; $sourceName = (string)($serverByCode[$c]['name'] ?? ''); break; }
        }
        if ($sourceCode === '' && !empty($info['codes'])) $sourceCode = (string)array_key_first($info['codes']);
    }
    $sourceEntries[$base] = ['source_base' => $base, 'source_code' => $sourceCode, 'source_name' => $sourceName, 'count_users' => (int)$info['count_users']];
}
uasort($sourceEntries, fn($a, $b) => $b['count_users'] <=> $a['count_users'] ?: strcmp($a['source_base'], $b['source_base']));

$error   = '';
$message = '';
$summary = null;

$postedAction      = (string)($_POST['action'] ?? '');
$postedTargetCode  = strtoupper(trim((string)($_POST['target_code'] ?? '')));
$postedSingleSource = trim((string)($_POST['source_base'] ?? ''));
$postedBatchSources = [];
if (isset($_POST['source_bases']) && is_array($_POST['source_bases'])) {
    foreach ($_POST['source_bases'] as $item) $postedBatchSources[] = trim((string)$item);
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (empty($targetServers)) {
        $error = "Nenhum DNS detectado nos seus usuarios.";
    } elseif ($postedTargetCode === '' || !isset($serverByCode[$postedTargetCode])) {
        $error = "Selecione um DNS de destino valido.";
    } else {
        $targetServer = $serverByCode[$postedTargetCode];
        $targetBase   = dns_build_server_base_from_row($targetServer);
        $targetEpg    = (string)($targetServer['epg_url'] ?? '');

        if ($targetBase === '') {
            $error = "DNS de destino sem URL base valida.";
        } else {
            $rawSources = [];
            if ($postedAction === 'single_migrate' && $postedSingleSource !== '') {
                $rawSources[] = $postedSingleSource;
            } elseif ($postedAction === 'batch_migrate') {
                $rawSources = $postedBatchSources;
            } else {
                $error = "Acao invalida.";
            }

            if ($error === '') {
                $selectedBases = [];
                foreach ($rawSources as $raw) {
                    $n = dns_normalize_base($raw);
                    if ($n !== '' && isset($sourceEntries[$n]) && $n !== $targetBase) $selectedBases[$n] = true;
                }
                $selectedBases = array_keys($selectedBases);

                if (empty($selectedBases)) {
                    $error = "Selecione ao menos uma origem valida (diferente do destino).";
                } else {
                    $db->exec("BEGIN IMMEDIATE");
                    $totalRows = 0;
                    $migratedSources = 0;

                    foreach ($selectedBases as $sourceBase) {
                        $sourceCode  = (string)($sourceEntries[$sourceBase]['source_code'] ?? '');
                        $oldBase     = rtrim(dns_normalize_base($sourceBase), '/');
                        $newBase     = rtrim(dns_normalize_base($targetBase), '/');
                        $oldSlash    = $oldBase . '/';
                        $newSlash    = $newBase . '/';

                        $stmt = $db->prepare("
                            UPDATE ibo
                            SET dns       = :new_dns,
                                dns_codigo = :new_codigo,
                                epg_url   = CASE WHEN :new_epg <> '' THEN :new_epg ELSE epg_url END,
                                url       = CASE WHEN url IS NOT NULL AND url <> ''
                                                 THEN REPLACE(REPLACE(url, :old_slash, :new_slash), :old_dns, :new_dns)
                                                 ELSE url END
                            WHERE id_user = :id_user
                              AND (dns = :old_dns OR dns = :old_slash OR url LIKE :old_like
                                   OR (:old_code <> '' AND dns_codigo = :old_code))
                        ");
                        if (!$stmt) continue;
                        $stmt->bindValue(':new_dns',    $newBase,                           SQLITE3_TEXT);
                        $stmt->bindValue(':new_codigo', $postedTargetCode,                  SQLITE3_TEXT);
                        $stmt->bindValue(':new_epg',    trim($targetEpg),                   SQLITE3_TEXT);
                        $stmt->bindValue(':old_dns',    $oldBase,                           SQLITE3_TEXT);
                        $stmt->bindValue(':old_slash',  $oldSlash,                          SQLITE3_TEXT);
                        $stmt->bindValue(':new_slash',  $newSlash,                          SQLITE3_TEXT);
                        $stmt->bindValue(':old_like',   $oldBase . '/%',                    SQLITE3_TEXT);
                        $stmt->bindValue(':old_code',   strtoupper(trim($sourceCode)),      SQLITE3_TEXT);
                        $stmt->bindValue(':id_user',    $id_store,                          SQLITE3_INTEGER);
                        $stmt->execute();

                        $changed = (int)$db->querySingle("SELECT changes()");
                        if ($changed > 0) $migratedSources++;
                        $totalRows += $changed;
                    }

                    $db->exec("COMMIT");
                    $message = "Migracao concluida.";
                    $summary = [
                        'migrated_sources' => $migratedSources,
                        'rows_changed'     => $totalRows,
                        'target_code'      => $postedTargetCode,
                        'target_base'      => $targetBase,
                    ];

                    // Recarrega origens após migração
                    $usageByBase = [];
                    $res2 = $db->query("SELECT dns, url, dns_codigo FROM ibo WHERE id_user = $id_store");
                    while ($res2 && ($row2 = $res2->fetchArray(SQLITE3_ASSOC))) {
                        $b = dns_normalize_base((string)($row2['dns'] ?? ''));
                        if ($b === '') $b = dns_normalize_base((string)($row2['url'] ?? ''));
                        if ($b === '') continue;
                        if (!isset($usageByBase[$b])) $usageByBase[$b] = ['count_users' => 0, 'codes' => []];
                        $usageByBase[$b]['count_users']++;
                    }
                    $targetServers = array_values(array_filter($allServers, fn($s) => $s['base_url'] !== '' && isset($usageByBase[$s['base_url']])));
                    $sourceEntries = [];
                    foreach ($usageByBase as $base => $info) {
                        $server = $serverByBase[$base] ?? null;
                        $sourceEntries[$base] = [
                            'source_base'  => $base,
                            'source_code'  => $server ? strtoupper(trim((string)($server['codigo'] ?? ''))) : '',
                            'source_name'  => $server ? (string)($server['name'] ?? '') : '',
                            'count_users'  => (int)$info['count_users'],
                        ];
                    }
                }
            }
        }
    }
}

$defaultTargetCode = '';
foreach ($targetServers as $s) {
    if (!empty($s['is_default'])) { $defaultTargetCode = strtoupper(trim((string)($s['codigo'] ?? ''))); break; }
}
if ($defaultTargetCode === '' && !empty($targetServers)) {
    $defaultTargetCode = strtoupper(trim((string)($targetServers[0]['codigo'] ?? '')));
}
$selectedTargetCode = $postedTargetCode !== '' ? $postedTargetCode : $defaultTargetCode;
$totalMappedUsers   = array_sum(array_column($sourceEntries, 'count_users'));

$storeType = (int)($_SESSION['store_type'] ?? 1);
include ($storeType === 2) ? "includes/header_mac.php" : "includes/header.php";
?>

<main role="main" class="col-15 pt-4 px-5">
<br>
<h2>Migrar DNS — Meus Usuários</h2>
<p class="text-muted">Migre apenas os seus usuários de um DNS para outro. Outros revendedores não são afetados.</p>

<?php if ($error !== ''): ?>
    <div class="alert alert-danger"><?= htmlspecialchars($error) ?></div>
<?php endif; ?>
<?php if ($message !== ''): ?>
    <div class="alert alert-success"><?= htmlspecialchars($message) ?></div>
<?php endif; ?>
<?php if ($summary): ?>
    <div class="alert alert-info">
        <strong>Resumo:</strong>
        Origens migradas: <?= (int)$summary['migrated_sources'] ?> |
        Usuarios atualizados: <?= (int)$summary['rows_changed'] ?> |
        Destino: <?= htmlspecialchars((string)$summary['target_code']) ?> (<?= htmlspecialchars((string)$summary['target_base']) ?>)
    </div>
<?php endif; ?>

<div class="row mb-4">
    <div class="col-xl-6 col-md-6 mb-4">
        <div class="card border-left-primary shadow h-100">
            <div class="card-body">
                <div class="text-xs font-weight-bold text-uppercase mb-2">Meus Usuarios Mapeados</div>
                <div class="h5 mb-1"><?= (int)$totalMappedUsers ?></div>
            </div>
        </div>
    </div>
    <div class="col-xl-6 col-md-6 mb-4">
        <div class="card border-left-success shadow h-100">
            <div class="card-body">
                <div class="text-xs font-weight-bold text-uppercase mb-2">Origens DNS Detectadas</div>
                <div class="h5 mb-1"><?= count($sourceEntries) ?></div>
            </div>
        </div>
    </div>
</div>

<?php if (empty($targetServers)): ?>
    <div class="alert alert-warning">Nenhum DNS detectado nos seus usuarios ainda. Ative MACs para que os servidores apareçam aqui.</div>
<?php else: ?>

<div class="row">
    <!-- Individual -->
    <div class="col-xl-5 col-lg-5 mb-4">
        <div class="card border-left-primary shadow h-100">
            <div class="card-header py-3">
                <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-exchange-alt"></i> Migracao Individual</h6>
            </div>
            <div class="card-body">
                <form method="post">
                    <input type="hidden" name="action" value="single_migrate">
                    <div class="form-group">
                        <label><strong>Origem</strong></label>
                        <select class="form-control" name="source_base" required>
                            <option value="">Selecione uma origem</option>
                            <?php foreach ($sourceEntries as $entry): ?>
                                <?php
                                $base  = (string)$entry['source_base'];
                                $code  = trim((string)($entry['source_code'] ?? ''));
                                $name  = trim((string)($entry['source_name'] ?? ''));
                                $cnt   = (int)($entry['count_users'] ?? 0);
                                $pre   = $code !== '' ? "[$code] " : '';
                                $nm    = $name !== '' ? "$name - " : '';
                                $label = $pre . $nm . $base . " ($cnt usuarios)";
                                $sel   = ($postedAction === 'single_migrate' && dns_normalize_base($postedSingleSource) === $base) ? 'selected' : '';
                                ?>
                                <option value="<?= htmlspecialchars($base) ?>" <?= $sel ?>><?= htmlspecialchars($label) ?></option>
                            <?php endforeach; ?>
                        </select>
                    </div>
                    <div class="form-group">
                        <label><strong>Destino</strong></label>
                        <select class="form-control" name="target_code" required>
                            <option value="">Selecione o DNS de destino</option>
                            <?php foreach ($targetServers as $server): ?>
                                <?php
                                $code = strtoupper(trim((string)($server['codigo'] ?? '')));
                                $name = (string)($server['name'] ?? '');
                                $base = (string)($server['base_url'] ?? '');
                                $isDefault = !empty($server['is_default']) ? ' [PADRAO]' : '';
                                $sel  = ($selectedTargetCode === $code) ? 'selected' : '';
                                ?>
                                <option value="<?= htmlspecialchars($code) ?>" <?= $sel ?>><?= htmlspecialchars("[$code] $name - $base$isDefault") ?></option>
                            <?php endforeach; ?>
                        </select>
                    </div>
                    <button type="submit" class="btn btn-primary btn-icon-split" <?= empty($sourceEntries) ? 'disabled' : '' ?>>
                        <span class="icon text-white-50"><i class="fas fa-check"></i></span>
                        <span class="text">Migrar Selecionado</span>
                    </button>
                </form>
            </div>
        </div>
    </div>

    <!-- Lote -->
    <div class="col-xl-7 col-lg-7 mb-4">
        <div class="card border-left-success shadow h-100">
            <div class="card-header py-3">
                <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-layer-group"></i> Migracao em Lote</h6>
            </div>
            <div class="card-body">
                <form method="post">
                    <input type="hidden" name="action" value="batch_migrate">
                    <div class="form-group">
                        <label><strong>Destino para todo o lote</strong></label>
                        <select class="form-control" name="target_code" required>
                            <option value="">Selecione o DNS de destino</option>
                            <?php foreach ($targetServers as $server): ?>
                                <?php
                                $code = strtoupper(trim((string)($server['codigo'] ?? '')));
                                $name = (string)($server['name'] ?? '');
                                $base = (string)($server['base_url'] ?? '');
                                $isDefault = !empty($server['is_default']) ? ' [PADRAO]' : '';
                                $sel  = ($selectedTargetCode === $code) ? 'selected' : '';
                                ?>
                                <option value="<?= htmlspecialchars($code) ?>" <?= $sel ?>><?= htmlspecialchars("[$code] $name - $base$isDefault") ?></option>
                            <?php endforeach; ?>
                        </select>
                    </div>
                    <div class="form-group">
                        <label><strong>Buscar origem</strong></label>
                        <input type="text" class="form-control" id="batchSearch" placeholder="Filtrar por codigo, nome ou URL...">
                    </div>
                    <div class="table-responsive" style="max-height:320px;overflow-y:auto;">
                        <table class="table table-striped table-sm" id="batchTable">
                            <thead class="text-primary">
                                <tr>
                                    <th style="width:40px;"><input type="checkbox" id="select_all"></th>
                                    <th style="width:80px;">Usuarios</th>
                                    <th>Origem</th>
                                </tr>
                            </thead>
                            <tbody>
                            <?php foreach ($sourceEntries as $entry): ?>
                                <?php
                                $base  = (string)$entry['source_base'];
                                $code  = trim((string)($entry['source_code'] ?? ''));
                                $name  = trim((string)($entry['source_name'] ?? ''));
                                $cnt   = (int)($entry['count_users'] ?? 0);
                                $label = ($code !== '' ? "[$code] " : '') . ($name !== '' ? "$name - " : '') . $base;
                                $searchText = strtolower($label . ' ' . $cnt);
                                $checked = '';
                                if ($postedAction === 'batch_migrate') {
                                    foreach ($postedBatchSources as $ps) {
                                        if (dns_normalize_base($ps) === $base) { $checked = 'checked'; break; }
                                    }
                                }
                                ?>
                                <tr data-search="<?= htmlspecialchars($searchText) ?>">
                                    <td><input type="checkbox" class="source-check" name="source_bases[]" value="<?= htmlspecialchars($base) ?>" <?= $checked ?>></td>
                                    <td><?= $cnt ?></td>
                                    <td><?= htmlspecialchars($label) ?></td>
                                </tr>
                            <?php endforeach; ?>
                            </tbody>
                        </table>
                    </div>
                    <button type="submit" class="btn btn-success btn-icon-split mt-3" <?= empty($sourceEntries) ? 'disabled' : '' ?>>
                        <span class="icon text-white-50"><i class="fas fa-random"></i></span>
                        <span class="text">Migrar Lote</span>
                    </button>
                </form>
            </div>
        </div>
    </div>
</div>
<?php endif; ?>
</main>

<br><br><br>
<?php include "includes/footer.php"; ?>

<script>
document.addEventListener('DOMContentLoaded', function () {
    var batchSearch = document.getElementById('batchSearch');
    var batchRows   = document.querySelectorAll('#batchTable tbody tr');
    var selectAll   = document.getElementById('select_all');

    if (batchSearch) {
        batchSearch.addEventListener('keyup', function () {
            var val = (batchSearch.value || '').toLowerCase().trim();
            batchRows.forEach(function (row) {
                row.style.display = (row.getAttribute('data-search') || '').toLowerCase().indexOf(val) !== -1 ? '' : 'none';
            });
        });
    }
    if (selectAll) {
        selectAll.addEventListener('change', function () {
            document.querySelectorAll('.source-check').forEach(function (chk) {
                var row = chk.closest('tr');
                if (row && row.style.display !== 'none') chk.checked = selectAll.checked;
            });
        });
    }
});
</script>
</body>
</html>
