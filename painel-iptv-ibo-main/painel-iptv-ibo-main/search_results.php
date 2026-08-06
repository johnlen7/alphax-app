<?php
$query = isset($_GET['query']) ? trim((string) $_GET['query']) : '';
$results = [];
$error = '';
$paymentLink = '';

if ($query !== '') {
    $db = new SQLite3("./api/.ansdb.db");
    $stmt = $db->prepare("SELECT id, mac_address, username, password, dns, title FROM ibo WHERE username LIKE :query OR mac_address LIKE :query ORDER BY id DESC");
    if ($stmt) {
        $stmt->bindValue(':query', '%' . $query . '%', SQLITE3_TEXT);
        $exec = $stmt->execute();
        if ($exec) {
            while ($row = $exec->fetchArray(SQLITE3_ASSOC)) {
                $results[] = $row;
            }
        } else {
            $error = "Erro ao executar a consulta.";
        }
    } else {
        $error = "Erro ao preparar a consulta.";
    }
    $db->close();

    if (!empty($results)) {
        $paymentDb = new SQLite3('./api/.payment_links.db');
        if ($paymentDb) {
            $stmtPayment = $paymentDb->prepare("SELECT payment_link FROM payment_links WHERE UPPER(mac_address) = :mac LIMIT 1");
            if ($stmtPayment) {
                $stmtPayment->bindValue(':mac', strtoupper((string) $results[0]['mac_address']), SQLITE3_TEXT);
                $paymentRes = $stmtPayment->execute();
                if ($paymentRes) {
                    $paymentRow = $paymentRes->fetchArray(SQLITE3_ASSOC);
                    $paymentLink = (string) ($paymentRow['payment_link'] ?? '');
                }
            }
            $paymentDb->close();
        }
    }
}
?>
<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Resultados da Busca</title>
    <link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet">
    <style>
        :root {
            --bg-deep: #08060F;
            --bg-card: rgba(255,255,255,0.03);
            --accent-violet: #7C3AED;
            --accent-pink: #C026D3;
            --text-primary: #F1EDFF;
            --text-muted: #6B607F;
            --border: rgba(255,255,255,0.08);
        }

        * { box-sizing: border-box; }
        body {
            margin: 0;
            min-height: 100vh;
            font-family: 'DM Sans', sans-serif;
            color: var(--text-primary);
            background:
                radial-gradient(circle at 18% 14%, rgba(124,58,237,0.20), transparent 36%),
                radial-gradient(circle at 82% 76%, rgba(192,38,211,0.16), transparent 34%),
                var(--bg-deep);
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 20px;
        }

        .container {
            width: 100%;
            max-width: 980px;
            background: var(--bg-card);
            border: 1px solid var(--border);
            border-radius: 16px;
            box-shadow: 0 0 45px rgba(124,58,237,0.18);
            padding: 22px;
        }

        h2 {
            margin: 0 0 18px;
            font-family: 'Syne', sans-serif;
            font-size: 22px;
            color: var(--text-primary);
        }

        .table-wrap { overflow-x: auto; }
        table {
            width: 100%;
            border-collapse: collapse;
            margin-top: 6px;
        }

        th, td {
            border-bottom: 1px solid var(--border);
            text-align: left;
            padding: 10px 12px;
            font-size: 13px;
            white-space: nowrap;
        }

        th {
            color: var(--text-muted);
            text-transform: uppercase;
            letter-spacing: 0.08em;
            font-size: 11px;
        }

        td { color: var(--text-primary); }
        tr:hover { background: rgba(124,58,237,0.08); }

        .muted {
            color: var(--text-muted);
            font-size: 13px;
        }

        .payment-button {
            display: inline-block;
            margin-top: 16px;
            padding: 10px 14px;
            border-radius: 10px;
            color: #fff;
            font-weight: 700;
            text-decoration: none;
            background: linear-gradient(135deg, var(--accent-violet), var(--accent-pink));
            box-shadow: 0 0 24px rgba(124,58,237,0.35);
        }

        .payment-button:hover {
            opacity: 0.9;
            transform: translateY(-1px);
        }
    </style>
</head>
<body>
    <div class="container">
        <?php if ($query === ''): ?>
            <h2>Resultados da Busca</h2>
            <p class="muted">Digite um termo para pesquisar.</p>
        <?php elseif ($error !== ''): ?>
            <h2>Resultados da Busca</h2>
            <p class="muted"><?= htmlspecialchars($error) ?></p>
        <?php elseif (empty($results)): ?>
            <h2>Resultados da Busca</h2>
            <p class="muted">Nenhum resultado encontrado para "<?= htmlspecialchars($query) ?>".</p>
        <?php else: ?>
            <h2>Resultados da Busca (<?= count($results) ?>)</h2>
            <div class="table-wrap">
                <table>
                    <thead>
                        <tr>
                            <th>ID</th>
                            <th>MAC Address</th>
                            <th>Usuario</th>
                            <th>Senha</th>
                            <th>DNS / M3U</th>
                            <th>Titulo</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($results as $row): ?>
                            <tr>
                                <td><?= htmlspecialchars((string) $row['id']) ?></td>
                                <td><?= htmlspecialchars((string) $row['mac_address']) ?></td>
                                <td><?= htmlspecialchars((string) $row['username']) ?></td>
                                <td><?= htmlspecialchars((string) $row['password']) ?></td>
                                <td><?= htmlspecialchars((string) $row['dns']) ?></td>
                                <td><?= htmlspecialchars((string) $row['title']) ?></td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            </div>

            <?php if ($paymentLink !== ''): ?>
                <a href="<?= htmlspecialchars($paymentLink) ?>" target="_blank" rel="noopener noreferrer" class="payment-button">
                    Efetuar pagamento
                </a>
            <?php endif; ?>
        <?php endif; ?>
    </div>
</body>
</html>
