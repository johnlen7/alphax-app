<?php
include "includes/header.php";

$message = '';
$messageType = 'success';

try {
    $db = new SQLite3(__DIR__ . '/api/.db.db');
    $db->exec("CREATE TABLE IF NOT EXISTS intro (url TEXT)");
} catch (Exception $e) {
    $db = null;
    $message = "Erro ao abrir o banco de dados: " . $e->getMessage();
    $messageType = 'danger';
}

$configPath = __DIR__ . '/config.json';
$config = ["show_intro_video" => false];
if (file_exists($configPath)) {
    $loaded = json_decode((string) file_get_contents($configPath), true);
    if (is_array($loaded)) {
        $config = array_merge($config, $loaded);
    }
}

if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['video_url']) && $db instanceof SQLite3) {
    $videoUrl = trim((string) $_POST['video_url']);
    if ($videoUrl === '') {
        $message = "Informe uma URL valida.";
        $messageType = 'danger';
    } else {
        $existing = $db->querySingle("SELECT COUNT(*) FROM intro");
        if ((int) $existing > 0) {
            $stmt = $db->prepare("UPDATE intro SET url = :url");
        } else {
            $stmt = $db->prepare("INSERT INTO intro (url) VALUES (:url)");
        }
        $stmt->bindValue(':url', $videoUrl, SQLITE3_TEXT);
        if ($stmt->execute()) {
            $message = "URL do video atualizada com sucesso.";
            $messageType = 'success';
        } else {
            $message = "Erro ao salvar a URL do video.";
            $messageType = 'danger';
        }
    }
}

if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['toggle_video'])) {
    $config["show_intro_video"] = !$config["show_intro_video"];
    file_put_contents($configPath, json_encode($config, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));
    if ($message === '') {
        $message = $config["show_intro_video"] ? "Video de introducao ativado." : "Video de introducao desativado.";
        $messageType = 'success';
    }
}

$currentUrl = '';
if ($db instanceof SQLite3) {
    $currentUrl = (string) $db->querySingle("SELECT url FROM intro LIMIT 1");
}
?>

<div class="container-fluid">
    <h1 class="h3 mb-4 text-gray-800">Configuracao de Intro</h1>

    <?php if ($message !== ''): ?>
        <div class="alert alert-<?= htmlspecialchars($messageType) ?>"><?= htmlspecialchars($message) ?></div>
    <?php endif; ?>

    <div class="card border-left-primary shadow mb-4">
        <div class="card-header py-3">
            <h6 class="m-0 font-weight-bold text-primary"><i class="fas fa-video"></i> Video de Introducao</h6>
        </div>
        <div class="card-body">
            <form method="POST">
                <div class="form-group">
                    <label for="video_url"><strong>URL do video</strong></label>
                    <input
                        type="text"
                        id="video_url"
                        name="video_url"
                        class="form-control"
                        placeholder="Cole a URL do video..."
                        value="<?= htmlspecialchars($currentUrl) ?>"
                        required
                    >
                </div>
                <button type="submit" class="btn btn-success btn-icon-split">
                    <span class="icon text-white-50"><i class="fas fa-save"></i></span>
                    <span class="text">Salvar URL</span>
                </button>
            </form>

            <hr>

            <form method="POST">
                <button type="submit" name="toggle_video" class="btn btn-warning btn-icon-split">
                    <span class="icon text-white-50"><i class="fas fa-power-off"></i></span>
                    <span class="text"><?= $config['show_intro_video'] ? 'Desativar video' : 'Ativar video' ?></span>
                </button>
            </form>
        </div>
    </div>
</div>

<?php
if ($db instanceof SQLite3) {
    $db->close();
}
include "includes/footer.php";
?>
