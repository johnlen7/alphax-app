<?php

declare(strict_types=1);

require_once __DIR__ . '/../includes/panel_bootstrap.php';
panel_bootstrap(dirname(__DIR__));

echo "Database bootstrap completed.\n";

// AlphaX schema migration — runs only if the file has been deployed
$alphaxMigrate = __DIR__ . '/../api/migrate-alphax.php';
if (file_exists($alphaxMigrate)) {
    // Buffer output so it doesn't break docker-entrypoint.sh log parsing
    ob_start();
    require $alphaxMigrate;
    $out = ob_get_clean();
    echo $out;
}

