<?php

ini_set("display_errors", 0);
ini_set("display_startup_errors", 0);
error_reporting(32767);
session_start();

$id = $_SESSION['id'];
$isAdmin = $_SESSION['admin'];
$storeType = $_SESSION['store_type'];

$limited = false;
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
    active INTEGER
)");

// Conecta ao banco de dados de links de pagamento
$db3 = new SQLite3('./api/.payment_links.db');
$db3->exec("CREATE TABLE IF NOT EXISTS payment_links (
    id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    mac_address VARCHAR(100) NOT NULL,
    payment_link VARCHAR(255) NOT NULL
)");

if (isset($_POST["submit"])) {
    // Normalize MAC: strip non-alphanumeric, uppercase (matches Roku normalizeDeviceToken)
    $rawMac = $_POST["mac_address"];
    $cleanMac = preg_replace('/[^A-Za-z0-9]/', '', $rawMac);
    if (stripos($cleanMac, 'ROKU') === 0) {
        // Roku device ID: keep as uppercase alphanumeric only (no underscore/colons)
        $address1 = strtoupper($cleanMac);
    } else {
        // Traditional MAC: format with colons XX:XX:XX:XX:XX:XX
        $hexOnly = preg_replace('/[^A-F0-9]/', '', strtoupper($cleanMac));
        if (strlen($hexOnly) >= 12) {
            $address1 = implode(':', str_split(substr($hexOnly, 0, 12), 2));
        } else {
            $address1 = strtoupper($cleanMac);
        }
    }
    
    $we = strtotime($_POST["expire_date"]);
    $ne = date("2050-12-20", $we);

    if ($storeType == 2) {
        $ne = date('2050-12-20', strtotime('+1 year'));
    }

    $line = $_POST["url"] ?? "";
    $playlistpassword = $_POST["playlistpassword"] ?? "";
    $postPassword = $_POST["password"] ?? "";
    $postDns = $_POST["dns"] ?? "";
    $postUsername = $_POST["username"] ?? "";

    // Auto-parse playlist URL to extract dns, username, password when not provided
    if (!empty($line) && (empty($postDns) || empty($postPassword))) {
        $parsedUrl = parse_url($line);
        if ($parsedUrl && isset($parsedUrl['host'])) {
            if (empty($postDns)) {
                $scheme = isset($parsedUrl['scheme']) ? $parsedUrl['scheme'] : 'http';
                $port = isset($parsedUrl['port']) ? ':' . $parsedUrl['port'] : '';
                $postDns = $scheme . '://' . $parsedUrl['host'] . $port;
            }
            if (isset($parsedUrl['query'])) {
                parse_str($parsedUrl['query'], $qp);
                if (empty($postUsername) && !empty($qp['username'])) {
                    $postUsername = $qp['username'];
                }
                if (empty($postPassword) && !empty($qp['password'])) {
                    $postPassword = $qp['password'];
                }
            }
        }
    }

    // Verifica se o usuário atingiu o limite de MACs
    if (!$isAdmin) {
        $dbUsers = new SQLite3("./api/.anspanel.db");
        $res = $dbUsers->query("SELECT mac_amount FROM USERS WHERE id = '$id'");
        $macCount = $res->fetchArray()['mac_amount'];
        $dbUsers->close();

        $res = $db->query("SELECT COUNT(*) as count FROM ibo WHERE id_user = '$id' AND active = 1 AND expire_date > date('now')");
        $macCountInUse = $res->fetchArray()['count'];

        if ($macCountInUse >= $macCount) {
            $limited = true;
        }
    }

    if (!$limited) {
        // Inserir novo registro na tabela ibo
        $postKey = $_POST["key"] ?? "";
        $postEpg = $_POST["epg_url"] ?? "";
        $postTitle = $_POST["title"] ?? "";
        $postType = $_POST["type"] ?? "0";

        $stmtIns = $db->prepare("INSERT INTO ibo (
            mac_address, key, username, password, expire_date, dns, epg_url, title, url, type, id_user, playlistpassword, active
        ) VALUES (
            :mac, :key, :username, :password, :expire, :dns, :epg, :title, :url, :type, :id_user, :plpass, 1
        )");
        $stmtIns->bindValue(':mac',      $address1,         SQLITE3_TEXT);
        $stmtIns->bindValue(':key',      $postKey,           SQLITE3_TEXT);
        $stmtIns->bindValue(':username', $postUsername,       SQLITE3_TEXT);
        $stmtIns->bindValue(':password', $postPassword,      SQLITE3_TEXT);
        $stmtIns->bindValue(':expire',   $ne,                SQLITE3_TEXT);
        $stmtIns->bindValue(':dns',      $postDns,           SQLITE3_TEXT);
        $stmtIns->bindValue(':epg',      $postEpg,           SQLITE3_TEXT);
        $stmtIns->bindValue(':title',    $postTitle,         SQLITE3_TEXT);
        $stmtIns->bindValue(':url',      $line,              SQLITE3_TEXT);
        $stmtIns->bindValue(':type',     $postType,          SQLITE3_TEXT);
        $stmtIns->bindValue(':id_user',  $id,                SQLITE3_TEXT);
        $stmtIns->bindValue(':plpass',   $playlistpassword,  SQLITE3_TEXT);
        $stmtIns->execute();
    }

    // Inserir ou atualizar o link de pagamento no banco de dados de pagamento
    $paymentLink = $_POST["payment_link"];
    $res = $db3->query("SELECT COUNT(*) as count FROM payment_links WHERE mac_address = '$address1'");
    $countPaymentLink = $res->fetchArray()['count'];

    if ($countPaymentLink > 0) {
        // Atualiza o link de pagamento existente
        $db3->exec("UPDATE payment_links SET payment_link = '$paymentLink' WHERE mac_address = '$address1'");
    } else {
        // Inserir novo link de pagamento
        $db3->exec("INSERT INTO payment_links (mac_address, payment_link) VALUES ('$address1', '$paymentLink')");
    }

    header("Location: users.php");
    exit;
}

include "includes/header.php";

if ($limited) {
    echo "<div class='alert alert-danger'>Limite de MACs excedido!</div>";
}

?>

<div class="container-fluid">
    <h1 class="h3 mb-1 text-gray-800"> Ativar Usuário</h1>

    <div class="card border-left-primary shadow h-100 card shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-user"></i> Detalhes do Usuário</h6>
        </div>
        <div class="card-body">
            <form method="post">
                <div class="form-group">
                    <label class="control-label" for="mac_address">
                        <strong>MAC do Dispositivo</strong>
                    </label>
                    <div class="input-group">
                        <div class="input-group-prepend" id="roku_prefix_badge">
                            <span class="input-group-text bg-primary text-white font-weight-bold" style="letter-spacing:1px;">ROKU</span>
                        </div>
                        <input type="text" name="mac_address" id="mac_address" class="form-control" placeholder="Ex: 247EB7E03F00" required>
                    </div>
                    <div class="form-check mt-2">
                        <input class="form-check-input" type="checkbox" name="is_roku" id="is_roku" value="1" checked onchange="updateRokuBadge()">
                        <label class="form-check-label" for="is_roku">
                            Dispositivo Roku <small class="text-muted">(prefixo ROKU adicionado automaticamente)</small>
                        </label>
                    </div>
                    <small class="text-muted mt-1 d-block" id="mac_preview"></small>
                </div>
                <div class="form-group">
                    <label class="control-label" for="url">
                        <strong>URL da Playlist (M3U)</strong>
                    </label>
                    <input type="text" name="url" id="url" class="form-control" placeholder="http://servidor.com/get.php?username=X&password=Y&type=m3u_plus&output=m3u8" required>
                    <small class="form-text text-muted">Cole a URL completa. Usuario, senha e DNS serao extraidos automaticamente.</small>
                </div>
                <div class="form-group">
                    <label class="control-label" for="username">
                        <strong>Usuario Xtream</strong> <small class="text-muted">(auto-preenchido da URL)</small>
                    </label>
                    <input type="text" name="username" id="username" class="form-control" placeholder="Extraido da URL automaticamente">
                </div>
                <div class="form-group">
                    <label class="control-label" for="password">
                        <strong>Senha Xtream</strong> <small class="text-muted">(auto-preenchido da URL)</small>
                    </label>
                    <input type="text" name="password" id="password" class="form-control" placeholder="Extraido da URL automaticamente">
                </div>
                <input type="hidden" name="dns" id="dns" value="">
                <input type="hidden" name="key" value="">
                <input type="hidden" name="epg_url" value="">
                <input type="hidden" name="title" id="title" value="">
                <input type="hidden" name="type" value="0">
                <input type="hidden" name="expire_date" value="2050-12-20">
                <input type="hidden" name="playlistpassword" value="">
                <div class="form-group">
                    <label class="control-label" for="payment_link">
                        <strong>Link de Pagamento</strong>
                    </label>
                    <input type="text" name="payment_link" id="payment_link" class="form-control" placeholder="Link de Pagamento">
                </div>
                <button class="btn btn-primary btn-block" type="submit" name="submit">Ativar</button>
                <script>
                function updateRokuBadge() {
                    var isRoku = document.getElementById('is_roku').checked;
                    var badge = document.getElementById('roku_prefix_badge');
                    if (badge) badge.style.display = isRoku ? '' : 'none';
                    updateMacPreview();
                }
                function updateMacPreview() {
                    var isRoku = document.getElementById('is_roku').checked;
                    var raw = document.getElementById('mac_address').value;
                    var clean = raw.replace(/[^A-Za-z0-9]/g, '').toUpperCase();
                    var preview = document.getElementById('mac_preview');
                    if (!preview) return;
                    if (!clean) { preview.textContent = ''; return; }
                    var finalMac;
                    if (clean.substring(0, 4) === 'ROKU') {
                        finalMac = clean;
                    } else if (isRoku && clean.replace(/[^A-F0-9]/g,'').length >= 12) {
                        finalMac = 'ROKU' + clean.replace(/[^A-F0-9]/g,'').substring(0, 12);
                    } else {
                        var hex = clean.replace(/[^A-F0-9]/g,'').substring(0, 12);
                        finalMac = hex.length === 12 ? hex.match(/.{2}/g).join(':') : clean;
                    }
                    preview.textContent = 'MAC final: ' + finalMac;
                }
                document.getElementById('mac_address').addEventListener('input', updateMacPreview);
                // Auto-parse URL to fill username, password, dns
                document.getElementById('url').addEventListener('change', function() {
                    try {
                        var u = new URL(this.value);
                        var user = u.searchParams.get('username') || '';
                        var pass = u.searchParams.get('password') || '';
                        var dns = u.origin;
                        if (user) document.getElementById('username').value = user;
                        if (pass) document.getElementById('password').value = pass;
                        document.getElementById('dns').value = dns;
                        document.getElementById('title').value = 'Roku - ' + u.hostname;
                    } catch(e) {}
                });
                document.getElementById('url').addEventListener('paste', function() {
                    var el = this;
                    setTimeout(function() { el.dispatchEvent(new Event('change')); }, 100);
                });
                // Init badge state on page load
                updateRokuBadge();
                </script>
            </form>
        </div>
    </div>
</div>

<?php include "includes/footer.php"; ?>
