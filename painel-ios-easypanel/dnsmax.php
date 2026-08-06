<?php

session_start();
if (!isset($_SESSION['id']) || empty($_SESSION['admin'])) {
    header("Location: login.php");
    exit();
}

// Compatibility anti-copy check kept from legacy flow.
if (!file_exists(__DIR__ . '/js/sb-admiin.min.php')) {
    echo '
    <div style="position: fixed; top: 50%; left: 50%; transform: translate(-50%, -50%); background-color: #f8d7da; border: 2px solid #f5c6cb; padding: 30px; border-radius: 20px; text-align: center; width: 90%; max-width: 560px;">
        <h3 style="color: red; font-size: 24px; margin-bottom: 15px;">ARQUIVO RESTRITO</h3>
        <p style="color: black; font-size: 18px;">Este arquivo e exclusivo deste painel.</p>
    </div>';
    exit();
}

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);

$db = new SQLite3("./api/.ansdb.db");
require_once __DIR__ . "/includes/dns_schema.php";
dns_ensure_schema($db);

function dns_build_server_maps(array $servers): array
{
    $serverByCode = [];
    $serverByBase = [];

    foreach ($servers as $server) {
        $code = strtoupper(trim((string) ($server['codigo'] ?? '')));
        if ($code !== '') {
            $serverByCode[$code] = $server;
        }

        $baseFromRow = dns_build_server_base_from_row($server);
        if ($baseFromRow !== '') {
            $serverByBase[$baseFromRow] = $server;
        }

        $baseFromUrl = dns_normalize_base((string) ($server['dns_url'] ?? ''));
        if ($baseFromUrl !== '') {
            $serverByBase[$baseFromUrl] = $server;
        }
    }

    return [$serverByCode, $serverByBase];
}

function dns_collect_source_entries(SQLite3 $db, array $serverByBase, array $serverByCode): array
{
    $usageByBase = [];

    $res = $db->query("SELECT dns, url, dns_codigo FROM ibo");
    while ($res && ($row = $res->fetchArray(SQLITE3_ASSOC))) {
        $dnsBase = dns_normalize_base((string) ($row['dns'] ?? ''));
        $urlBase = dns_normalize_base((string) ($row['url'] ?? ''));
        $base = $dnsBase !== '' ? $dnsBase : $urlBase;

        if ($base === '') {
            continue;
        }

        if (!isset($usageByBase[$base])) {
            $usageByBase[$base] = [
                'count_users' => 0,
                'codes' => [],
            ];
        }

        $usageByBase[$base]['count_users']++;

        $rowCode = strtoupper(trim((string) ($row['dns_codigo'] ?? '')));
        if ($rowCode !== '') {
            $usageByBase[$base]['codes'][$rowCode] = true;
        }
    }

    $entries = [];
    foreach ($usageByBase as $base => $info) {
        $sourceCode = '';
        $sourceName = '';
        $server = $serverByBase[$base] ?? null;

        if ($server) {
            $sourceCode = strtoupper(trim((string) ($server['codigo'] ?? '')));
            $sourceName = (string) ($server['name'] ?? '');
        } else {
            foreach (array_keys($info['codes']) as $candidateCode) {
                if (isset($serverByCode[$candidateCode])) {
                    $sourceCode = $candidateCode;
                    $sourceName = (string) ($serverByCode[$candidateCode]['name'] ?? '');
                    break;
                }
            }
            if ($sourceCode === '' && !empty($info['codes'])) {
                $sourceCode = (string) array_key_first($info['codes']);
            }
        }

        $entries[$base] = [
            'source_base' => $base,
            'source_code' => $sourceCode,
            'source_name' => $sourceName,
            'count_users' => (int) $info['count_users'],
        ];
    }

    uasort($entries, function (array $a, array $b): int {
        if ($a['count_users'] === $b['count_users']) {
            return strcmp((string) $a['source_base'], (string) $b['source_base']);
        }
        return (int) $b['count_users'] <=> (int) $a['count_users'];
    });

    return $entries;
}

function dns_migrate_base_to_server(
    SQLite3 $db,
    string $oldBase,
    string $oldCode,
    string $newBase,
    string $newCode,
    string $newEpg
): int {
    $oldBase = rtrim(dns_normalize_base($oldBase), '/');
    $newBase = rtrim(dns_normalize_base($newBase), '/');

    if ($oldBase === '' || $newBase === '' || $oldBase === $newBase) {
        return 0;
    }

    $oldBaseSlash = $oldBase . '/';
    $newBaseSlash = $newBase . '/';

    $stmt = $db->prepare("
        UPDATE ibo
        SET dns = :new_dns,
            dns_codigo = :new_codigo,
            epg_url = CASE WHEN :new_epg <> '' THEN :new_epg ELSE epg_url END,
            url = CASE
                WHEN url IS NOT NULL AND url <> '' THEN REPLACE(REPLACE(url, :old_dns_slash, :new_dns_slash), :old_dns, :new_dns)
                ELSE url
            END
        WHERE dns = :old_dns
           OR dns = :old_dns_slash
           OR url = :old_dns
           OR url = :old_dns_slash
           OR url LIKE :old_like
           OR (:old_code <> '' AND dns_codigo = :old_code)
    ");

    if (!$stmt) {
        return 0;
    }

    $stmt->bindValue(':new_dns', $newBase, SQLITE3_TEXT);
    $stmt->bindValue(':new_codigo', $newCode, SQLITE3_TEXT);
    $stmt->bindValue(':new_epg', trim($newEpg), SQLITE3_TEXT);
    $stmt->bindValue(':old_dns', $oldBase, SQLITE3_TEXT);
    $stmt->bindValue(':old_dns_slash', $oldBaseSlash, SQLITE3_TEXT);
    $stmt->bindValue(':new_dns_slash', $newBaseSlash, SQLITE3_TEXT);
    $stmt->bindValue(':old_like', $oldBase . '/%', SQLITE3_TEXT);
    $stmt->bindValue(':old_code', strtoupper(trim($oldCode)), SQLITE3_TEXT);
    $stmt->execute();

    return (int) $db->querySingle("SELECT changes()");
}

$serversAll = dns_fetch_servers($db, false);
[$serverByCode, $serverByBase] = dns_build_server_maps($serversAll);

$targetServers = [];
foreach ($serversAll as $server) {
    $base = dns_build_server_base_from_row($server);
    if ($base === '') {
        continue;
    }
    $server['base_url'] = $base;
    $targetServers[] = $server;
}

usort($targetServers, function (array $a, array $b): int {
    $defaultCmp = (int) ($b['is_default'] ?? 0) <=> (int) ($a['is_default'] ?? 0);
    if ($defaultCmp !== 0) {
        return $defaultCmp;
    }
    return (int) ($a['id'] ?? 0) <=> (int) ($b['id'] ?? 0);
});

$sourceEntries = dns_collect_source_entries($db, $serverByBase, $serverByCode);

$defaultTargetCode = '';
foreach ($targetServers as $server) {
    if (!empty($server['is_default'])) {
        $defaultTargetCode = strtoupper(trim((string) ($server['codigo'] ?? '')));
        break;
    }
}
if ($defaultTargetCode === '' && !empty($targetServers)) {
    $defaultTargetCode = strtoupper(trim((string) ($targetServers[0]['codigo'] ?? '')));
}

$preselectFromCode = strtoupper(trim((string) ($_GET['from'] ?? '')));
$preselectedSourceBase = '';
if ($preselectFromCode !== '') {
    foreach ($sourceEntries as $entry) {
        if (strcasecmp((string) ($entry['source_code'] ?? ''), $preselectFromCode) === 0) {
            $preselectedSourceBase = (string) $entry['source_base'];
            break;
        }
    }
}

$error = '';
$message = '';
$summary = null;
$postedAction = (string) ($_POST['action'] ?? '');
$postedTargetCode = strtoupper(trim((string) ($_POST['target_code'] ?? '')));
$postedSingleSource = trim((string) ($_POST['source_base'] ?? ''));
$postedBatchSources = [];
if (isset($_POST['source_bases']) && is_array($_POST['source_bases'])) {
    foreach ($_POST['source_bases'] as $item) {
        $postedBatchSources[] = trim((string) $item);
    }
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (empty($targetServers)) {
        $error = "Nenhum DNS de destino disponivel. Cadastre ao menos um servidor DNS.";
    } elseif ($postedTargetCode === '' || !isset($serverByCode[$postedTargetCode])) {
        $error = "Selecione um DNS de destino valido.";
    } else {
        $targetServer = $serverByCode[$postedTargetCode];
        $targetBase = dns_build_server_base_from_row($targetServer);
        $targetEpg = (string) ($targetServer['epg_url'] ?? '');

        if ($targetBase === '') {
            $error = "DNS de destino sem URL base valida.";
        } else {
            $rawSources = [];
            if ($postedAction === 'single_migrate') {
                if ($postedSingleSource !== '') {
                    $rawSources[] = $postedSingleSource;
                }
            } elseif ($postedAction === 'batch_migrate') {
                $rawSources = $postedBatchSources;
            } else {
                $error = "Acao de migracao invalida.";
            }

            if ($error === '') {
                $selectedBases = [];
                foreach ($rawSources as $rawSource) {
                    $normalized = dns_normalize_base($rawSource);
                    if ($normalized !== '' && isset($sourceEntries[$normalized])) {
                        $selectedBases[$normalized] = true;
                    }
                }
                $selectedBases = array_keys($selectedBases);

                if (empty($selectedBases)) {
                    $error = "Selecione ao menos uma origem valida para migrar.";
                } else {
                    $db->exec("BEGIN IMMEDIATE");

                    $totalRows = 0;
                    $migratedSources = 0;
                    $sameTargetSources = 0;

                    foreach ($selectedBases as $sourceBase) {
                        if ($sourceBase === $targetBase) {
                            $sameTargetSources++;
                            continue;
                        }

                        $sourceCode = (string) ($sourceEntries[$sourceBase]['source_code'] ?? '');
                        $changed = dns_migrate_base_to_server(
                            $db,
                            $sourceBase,
                            $sourceCode,
                            $targetBase,
                            $postedTargetCode,
                            $targetEpg
                        );

                        if ($changed > 0) {
                            $migratedSources++;
                        }
                        $totalRows += $changed;
                    }

                    $db->exec("COMMIT");

                    $message = "Migracao concluida.";
                    $summary = [
                        'requested_sources' => count($selectedBases),
                        'migrated_sources' => $migratedSources,
                        'same_target_sources' => $sameTargetSources,
                        'rows_changed' => $totalRows,
                        'target_code' => $postedTargetCode,
                        'target_base' => $targetBase,
                    ];

                    $sourceEntries = dns_collect_source_entries($db, $serverByBase, $serverByCode);
                }
            }
        }
    }
}

$singleSelectedBase = '';
if ($postedAction === 'single_migrate') {
    $singleSelectedBase = dns_normalize_base($postedSingleSource);
} elseif ($preselectedSourceBase !== '') {
    $singleSelectedBase = $preselectedSourceBase;
} elseif (!empty($sourceEntries)) {
    $singleSelectedBase = (string) array_values($sourceEntries)[0]['source_base'];
}

$selectedTargetCode = $postedTargetCode !== '' ? $postedTargetCode : $defaultTargetCode;
$totalSources = count($sourceEntries);
$totalMappedUsers = 0;
foreach ($sourceEntries as $entry) {
    $totalMappedUsers += (int) ($entry['count_users'] ?? 0);
}

include "includes/header.php";
?>

<main role="main" class="col-15 pt-4 px-5">
    <br>
    <h2>Migrar DNS</h2>
    <p class="text-muted">Mantenha migracao individual e use lote quando precisar trocar varias origens de uma vez.</p>

    <?php if ($error !== ''): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error) ?></div>
    <?php endif; ?>

    <?php if ($message !== ''): ?>
        <div class="alert alert-success"><?= htmlspecialchars($message) ?></div>
    <?php endif; ?>

    <?php if ($summary): ?>
        <div class="alert alert-info">
            <strong>Resumo:</strong>
            Origens selecionadas: <?= (int) $summary['requested_sources'] ?> |
            Origens alteradas: <?= (int) $summary['migrated_sources'] ?> |
            Ignoradas (ja eram destino): <?= (int) $summary['same_target_sources'] ?> |
            Usuarios atualizados: <?= (int) $summary['rows_changed'] ?> |
            Destino: <?= htmlspecialchars((string) $summary['target_code']) ?> (<?= htmlspecialchars((string) $summary['target_base']) ?>)
        </div>
    <?php endif; ?>

    <?php if (empty($targetServers)): ?>
        <div class="alert alert-warning">
            Nenhum servidor DNS valido cadastrado para destino.
            <a href="dns_create.php" class="btn btn-sm btn-primary ml-2">Cadastrar DNS</a>
        </div>
    <?php endif; ?>

    <div class="row mb-4">
        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Origens Disponiveis</div>
                    <div class="h5 mb-1"><?= (int) $totalSources ?></div>
                </div>
            </div>
        </div>

        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-success shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">Usuarios Mapeados</div>
                    <div class="h5 mb-1"><?= (int) $totalMappedUsers ?></div>
                </div>
            </div>
        </div>

        <div class="col-xl-4 col-md-6 mb-4">
            <div class="card border-left-info shadow h-100">
                <div class="card-body">
                    <div class="text-xs font-weight-bold text-uppercase mb-2">DNS de Destino</div>
                    <div class="h5 mb-1"><?= (int) count($targetServers) ?></div>
                </div>
            </div>
        </div>
    </div>

    <div class="row">
        <div class="col-xl-5 col-lg-5 mb-4">
            <div class="card border-left-primary shadow h-100">
                <div class="card-header py-3">
                    <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-exchange-alt"></i> Migracao Individual</h6>
                </div>
                <div class="card-body">
                    <form method="post">
                        <input type="hidden" name="action" value="single_migrate">

                        <div class="form-group">
                            <label for="source_base"><strong>Origem</strong></label>
                            <select class="form-control" name="source_base" id="source_base" required>
                                <option value="">Selecione uma origem</option>
                                <?php foreach ($sourceEntries as $entry): ?>
                                    <?php
                                    $base = (string) $entry['source_base'];
                                    $code = trim((string) ($entry['source_code'] ?? ''));
                                    $name = trim((string) ($entry['source_name'] ?? ''));
                                    $countUsers = (int) ($entry['count_users'] ?? 0);
                                    $prefix = $code !== '' ? '[' . $code . '] ' : '';
                                    $serverName = $name !== '' ? $name . ' - ' : '';
                                    $label = $prefix . $serverName . $base . ' (' . $countUsers . ' usuarios)';
                                    $selected = ($singleSelectedBase !== '' && $singleSelectedBase === $base) ? 'selected' : '';
                                    ?>
                                    <option value="<?= htmlspecialchars($base) ?>" <?= $selected ?>>
                                        <?= htmlspecialchars($label) ?>
                                    </option>
                                <?php endforeach; ?>
                            </select>
                        </div>

                        <div class="form-group">
                            <label for="target_code_single"><strong>Destino</strong></label>
                            <select class="form-control" name="target_code" id="target_code_single" required>
                                <option value="">Selecione o DNS de destino</option>
                                <?php foreach ($targetServers as $server): ?>
                                    <?php
                                    $code = strtoupper(trim((string) ($server['codigo'] ?? '')));
                                    $name = (string) ($server['name'] ?? '');
                                    $base = (string) ($server['base_url'] ?? '');
                                    $isDefault = !empty($server['is_default']) ? ' [PADRAO]' : '';
                                    $selected = ($selectedTargetCode !== '' && $selectedTargetCode === $code) ? 'selected' : '';
                                    ?>
                                    <option value="<?= htmlspecialchars($code) ?>" <?= $selected ?>>
                                        <?= htmlspecialchars('[' . $code . '] ' . $name . ' - ' . $base . $isDefault) ?>
                                    </option>
                                <?php endforeach; ?>
                            </select>
                        </div>

                        <button type="submit" class="btn btn-primary btn-icon-split" <?= empty($sourceEntries) || empty($targetServers) ? 'disabled' : '' ?>>
                            <span class="icon text-white-50"><i class="fas fa-check"></i></span>
                            <span class="text">Migrar Selecionado</span>
                        </button>
                    </form>
                </div>
            </div>
        </div>

        <div class="col-xl-7 col-lg-7 mb-4">
            <div class="card border-left-success shadow h-100">
                <div class="card-header py-3">
                    <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-layer-group"></i> Migracao em Lote</h6>
                </div>
                <div class="card-body">
                    <form method="post">
                        <input type="hidden" name="action" value="batch_migrate">

                        <div class="form-group">
                            <label for="target_code_batch"><strong>Destino para todo o lote</strong></label>
                            <select class="form-control" name="target_code" id="target_code_batch" required>
                                <option value="">Selecione o DNS de destino</option>
                                <?php foreach ($targetServers as $server): ?>
                                    <?php
                                    $code = strtoupper(trim((string) ($server['codigo'] ?? '')));
                                    $name = (string) ($server['name'] ?? '');
                                    $base = (string) ($server['base_url'] ?? '');
                                    $isDefault = !empty($server['is_default']) ? ' [PADRAO]' : '';
                                    $selected = ($selectedTargetCode !== '' && $selectedTargetCode === $code) ? 'selected' : '';
                                    ?>
                                    <option value="<?= htmlspecialchars($code) ?>" <?= $selected ?>>
                                        <?= htmlspecialchars('[' . $code . '] ' . $name . ' - ' . $base . $isDefault) ?>
                                    </option>
                                <?php endforeach; ?>
                            </select>
                        </div>

                        <div class="form-group">
                            <label for="batchSearch"><strong>Buscar origem</strong></label>
                            <input type="text" class="form-control" id="batchSearch" placeholder="Filtrar por codigo, nome ou URL...">
                        </div>

                        <div class="table-responsive" style="max-height: 360px; overflow-y: auto;">
                            <table class="table table-striped table-sm" id="batchTable">
                                <thead class="text-primary">
                                    <tr>
                                        <th style="width: 40px;">
                                            <input type="checkbox" id="select_all_sources">
                                        </th>
                                        <th style="width: 90px;">Usuarios</th>
                                        <th>Origem</th>
                                    </tr>
                                </thead>
                                <tbody>
                                <?php foreach ($sourceEntries as $entry): ?>
                                    <?php
                                    $base = (string) $entry['source_base'];
                                    $code = trim((string) ($entry['source_code'] ?? ''));
                                    $name = trim((string) ($entry['source_name'] ?? ''));
                                    $countUsers = (int) ($entry['count_users'] ?? 0);
                                    $prefix = $code !== '' ? '[' . $code . '] ' : '';
                                    $serverName = $name !== '' ? $name . ' - ' : '';
                                    $label = $prefix . $serverName . $base;
                                    $searchText = strtolower($label . ' ' . $countUsers);

                                    $checked = '';
                                    if ($postedAction === 'batch_migrate') {
                                        foreach ($postedBatchSources as $postedSource) {
                                            if (dns_normalize_base($postedSource) === $base) {
                                                $checked = 'checked';
                                                break;
                                            }
                                        }
                                    }
                                    ?>
                                    <tr data-search="<?= htmlspecialchars($searchText) ?>">
                                        <td>
                                            <input
                                                type="checkbox"
                                                class="source-check"
                                                name="source_bases[]"
                                                value="<?= htmlspecialchars($base) ?>"
                                                <?= $checked ?>
                                            >
                                        </td>
                                        <td><?= $countUsers ?></td>
                                        <td><?= htmlspecialchars($label) ?></td>
                                    </tr>
                                <?php endforeach; ?>
                                </tbody>
                            </table>
                        </div>

                        <button type="submit" class="btn btn-success btn-icon-split mt-3" <?= empty($sourceEntries) || empty($targetServers) ? 'disabled' : '' ?>>
                            <span class="icon text-white-50"><i class="fas fa-random"></i></span>
                            <span class="text">Migrar Lote</span>
                        </button>
                    </form>
                </div>
            </div>
        </div>
    </div>
</main>

<br><br><br>

<?php include "includes/footer.php"; ?>

<script>
document.addEventListener('DOMContentLoaded', function () {
    var batchSearch = document.getElementById('batchSearch');
    var batchRows = document.querySelectorAll('#batchTable tbody tr');
    var selectAll = document.getElementById('select_all_sources');

    if (batchSearch) {
        batchSearch.addEventListener('keyup', function () {
            var value = (batchSearch.value || '').toLowerCase().trim();
            batchRows.forEach(function (row) {
                var text = (row.getAttribute('data-search') || '').toLowerCase();
                row.style.display = text.indexOf(value) !== -1 ? '' : 'none';
            });
        });
    }

    if (selectAll) {
        selectAll.addEventListener('change', function () {
            var checks = document.querySelectorAll('.source-check');
            checks.forEach(function (check) {
                var row = check.closest('tr');
                if (!row || row.style.display === 'none') {
                    return;
                }
                check.checked = selectAll.checked;
            });
        });
    }
});
</script>

</body>
</html>

