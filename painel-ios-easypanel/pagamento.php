<?php
$mac_address = '';
$paymentLinkUrl = null;
$errorMsg = '';

if (isset($_POST["mac_address"])) {
    $mac_address = strtoupper(trim((string) $_POST["mac_address"]));
    $db3 = new SQLite3('./api/.payment_links.db');

    if ($db3) {
        $stmt = $db3->prepare("SELECT payment_link FROM payment_links WHERE UPPER(mac_address) = :mac_address");
        if ($stmt) {
            $stmt->bindValue(':mac_address', $mac_address, SQLITE3_TEXT);
            $exec = $stmt->execute();
            if ($exec) {
                $paymentRow = $exec->fetchArray(SQLITE3_ASSOC);
                if (!empty($paymentRow['payment_link'])) {
                    $paymentLinkUrl = $paymentRow['payment_link'];
                }
            } else {
                $errorMsg = "Erro ao executar consulta.";
            }
        } else {
            $errorMsg = "Erro ao preparar consulta: " . $db3->lastErrorMsg();
        }
        $db3->close();
    } else {
        $errorMsg = "Erro ao conectar ao banco de dados.";
    }
}
?>
<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>AlphaX - Ativacao / Renovacao</title>
    <link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet">
    <link rel="icon" href="img/logo-alphax.png" type="image/png">
    <style>
        :root {
            --bg-deep: #08060F;
            --bg-card: rgba(255,255,255,0.03);
            --accent-violet: #7C3AED;
            --accent-pink: #C026D3;
            --accent-green: #10B981;
            --accent-red: #EF4444;
            --text-primary: #F1EDFF;
            --text-muted: #6B607F;
            --border: rgba(255,255,255,0.08);
        }

        * { box-sizing: border-box; }

        body {
            margin: 0;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 20px;
            font-family: 'DM Sans', sans-serif;
            color: var(--text-primary);
            background:
                radial-gradient(circle at 15% 20%, rgba(124,58,237,0.22) 0%, transparent 35%),
                radial-gradient(circle at 85% 80%, rgba(192,38,211,0.16) 0%, transparent 38%),
                var(--bg-deep);
        }

        .search-container {
            width: 100%;
            max-width: 500px;
            background: var(--bg-card);
            border: 1px solid var(--border);
            border-radius: 18px;
            box-shadow: 0 0 45px rgba(124,58,237,0.18);
            backdrop-filter: blur(12px);
            padding: 36px 30px;
            text-align: center;
        }

        .search-container img {
            width: 90px;
            height: 90px;
            margin-bottom: 14px;
            border-radius: 16px;
            filter: drop-shadow(0 0 16px rgba(124,58,237,0.45));
        }

        .search-container h1 {
            margin: 0 0 8px;
            font-family: 'Syne', sans-serif;
            font-size: 20px;
            letter-spacing: 0.03em;
        }

        .search-container p {
            margin: 0 0 18px;
            color: var(--text-muted);
            font-size: 13px;
            line-height: 1.5;
        }

        .form-control {
            width: 100%;
            border-radius: 10px;
            border: 1px solid var(--border);
            background: rgba(255,255,255,0.06);
            color: var(--text-primary);
            padding: 11px 13px;
            font-size: 14px;
            text-transform: uppercase;
            outline: none;
        }

        .form-control:focus {
            border-color: rgba(124,58,237,0.5);
            box-shadow: 0 0 0 3px rgba(124,58,237,0.15);
        }

        .form-control::placeholder { color: var(--text-muted); }

        .btn-buscar {
            margin-top: 12px;
            width: 100%;
            padding: 11px 14px;
            border: 0;
            border-radius: 10px;
            cursor: pointer;
            color: #fff;
            font-weight: 700;
            letter-spacing: 0.04em;
            background: linear-gradient(135deg, var(--accent-violet), var(--accent-pink));
            box-shadow: 0 0 24px rgba(124,58,237,0.35);
        }

        .btn-ativar {
            display: inline-block;
            margin-top: 12px;
            padding: 11px 18px;
            border-radius: 10px;
            border: none;
            color: #fff;
            font-weight: 700;
            text-decoration: none;
            background: linear-gradient(135deg, var(--accent-violet), var(--accent-pink));
            box-shadow: 0 0 24px rgba(124,58,237,0.35);
        }

        .btn-ativar:hover,
        .btn-buscar:hover {
            opacity: 0.9;
            transform: translateY(-1px);
        }

        .alert {
            margin-top: 14px;
            border-radius: 10px;
            padding: 11px 12px;
            font-size: 13px;
        }

        .alert-success {
            border: 1px solid rgba(16,185,129,0.35);
            background: rgba(16,185,129,0.12);
            color: #6ee7b7;
        }

        .alert-danger {
            border: 1px solid rgba(239,68,68,0.35);
            background: rgba(239,68,68,0.12);
            color: #fca5a5;
        }

        .alert-warning {
            border: 1px solid rgba(245,158,11,0.35);
            background: rgba(245,158,11,0.12);
            color: #fcd34d;
        }

        .brand {
            margin-top: 18px;
            color: var(--text-muted);
            font-size: 11px;
        }

        .brand a {
            color: #9B8DB5;
            text-decoration: none;
        }
    </style>
</head>
<body>

<div class="search-container">
    <img src="img/logo-alphax.png" alt="AlphaX">
    <h1>Ativacao / Renovacao</h1>
    <p>Insira seu MAC ou usuario e conclua sua ativacao com liberacao imediata.</p>

    <form method="post">
        <input class="form-control" name="mac_address" placeholder="Digite seu MAC ou usuario" type="text" maxlength="26" required>
        <button type="submit" class="btn-buscar">Buscar</button>
    </form>

    <?php if ($_SERVER['REQUEST_METHOD'] === 'POST'): ?>
        <?php if ($errorMsg !== ''): ?>
            <div class="alert alert-danger"><?= htmlspecialchars($errorMsg) ?></div>
        <?php elseif ($mac_address !== '' && $paymentLinkUrl !== null): ?>
            <div class="alert alert-success">
                <strong>MAC/Usuario:</strong> <?= htmlspecialchars($mac_address) ?>
            </div>
            <a href="<?= htmlspecialchars($paymentLinkUrl) ?>" class="btn-ativar" target="_blank" rel="noopener noreferrer">
                Ativar / Renovar Agora
            </a>
        <?php else: ?>
            <div class="alert alert-warning">MAC/usuario nao encontrado.</div>
        <?php endif; ?>
    <?php endif; ?>

    <p class="brand">Desenvolvido por <a href="https://apps.onbrplayer.top" target="_blank" rel="noopener noreferrer">ONBRPLAYER.TOP</a></p>
</div>

</body>
</html>
