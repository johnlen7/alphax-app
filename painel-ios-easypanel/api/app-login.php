<?php
/**
 * Panel Login — operators only (admin, reseller, sub-reseller).
 * End-users (store_type=0) are activated via activate.php, not here.
 *
 * POST /api/app-login
 * Body: { "username": "...", "password": "..." }
 */

session_start();

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');
header('Access-Control-Allow-Credentials: true');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') { http_response_code(200); exit; }
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    echo json_encode(['success' => false, 'message' => 'POST required']);
    exit;
}

$input    = json_decode(file_get_contents('php://input'), true) ?: $_POST;
$username = trim($input['username'] ?? '');
$password = $input['password'] ?? '';

if ($username === '' || $password === '') {
    http_response_code(400);
    echo json_encode(['success' => false, 'message' => 'username and password are required']);
    exit;
}

$db = new SQLite3(__DIR__ . '/.anspanel.db');

// Keep schema + idempotent migrations so legacy DBs keep working
$db->exec("CREATE TABLE IF NOT EXISTS USERS(
    id INTEGER PRIMARY KEY, NAME TEXT, USERNAME TEXT, PASSWORD TEXT, LOGO TEXT,
    ADMIN INTEGER DEFAULT 0, store_type INTEGER DEFAULT 1,
    mac_amount INTEGER DEFAULT 999, parent_user_id INTEGER DEFAULT NULL,
    server_code TEXT, created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    status TEXT DEFAULT 'active'
)");
foreach (['server_code TEXT', "created_at DATETIME", "status TEXT DEFAULT 'active'"] as $col) {
    @$db->exec("ALTER TABLE USERS ADD COLUMN $col");
}

try {
    // Step 0: env-var admin override (resilient to DB resets)
    $envUser = getenv('ADMIN_USERNAME');
    $envPass = getenv('ADMIN_PASSWORD');
    if ($envUser && $envPass
        && hash_equals((string)$envUser, $username)
        && hash_equals((string)$envPass, $password)
    ) {
        $find = $db->prepare("SELECT * FROM USERS WHERE ADMIN=1 AND USERNAME=:u LIMIT 1");
        $find->bindValue(':u', $username, SQLITE3_TEXT);
        $row = $find->execute()->fetchArray(SQLITE3_ASSOC);

        if (!$row) {
            $ins = $db->prepare("INSERT INTO USERS(id,NAME,USERNAME,PASSWORD,ADMIN,store_type,status,created_at)
                VALUES(:id,:n,:u,:p,1,1,'active',CURRENT_TIMESTAMP)");
            $ins->bindValue(':id', time(),    SQLITE3_INTEGER);
            $ins->bindValue(':n',  $username, SQLITE3_TEXT);
            $ins->bindValue(':u',  $username, SQLITE3_TEXT);
            $ins->bindValue(':p',  $password, SQLITE3_TEXT);
            $ins->execute();
            $find2 = $db->prepare("SELECT * FROM USERS WHERE ADMIN=1 AND USERNAME=:u LIMIT 1");
            $find2->bindValue(':u', $username, SQLITE3_TEXT);
            $row = $find2->execute()->fetchArray(SQLITE3_ASSOC);
        } elseif (($row['PASSWORD'] ?? '') !== $password) {
            $sync = $db->prepare("UPDATE USERS SET PASSWORD=:p WHERE id=:id");
            $sync->bindValue(':p',  $password,   SQLITE3_TEXT);
            $sync->bindValue(':id', $row['id'],  SQLITE3_INTEGER);
            $sync->execute();
        }

        $_SESSION['id'] = $_SESSION['N'] = (int)($row['id'] ?? time());
        $_SESSION['admin']          = 1;
        $_SESSION['store_type']     = (int)($row['store_type'] ?? 1);
        $_SESSION['parent_user_id'] = 0;
        $_SESSION['username']       = $row['USERNAME'] ?? $username;
        $_SESSION['name']           = $row['NAME']     ?? $username;

        echo json_encode(['success' => true, 'type' => 'admin', 'redirect' => '/admin_home.php',
            'user_id' => $_SESSION['id'], 'username' => $_SESSION['username'], 'name' => $_SESSION['name']]);
        $db->close(); exit;
    }

    // Step 1: look up by credentials
    $stmt = $db->prepare("SELECT * FROM USERS WHERE USERNAME=:u AND PASSWORD=:p LIMIT 1");
    $stmt->bindValue(':u', $username, SQLITE3_TEXT);
    $stmt->bindValue(':p', $password, SQLITE3_TEXT);
    $row = $stmt->execute()->fetchArray(SQLITE3_ASSOC);

    if (!$row) {
        http_response_code(401);
        echo json_encode(['success' => false, 'message' => 'Usuário ou senha inválidos']);
        $db->close(); exit;
    }

    $isAdmin   = (int)($row['ADMIN']          ?? 0);
    $storeType = (int)($row['store_type']      ?? 1);
    $parentId  = (int)($row['parent_user_id']  ?? 0);

    // Block end-users — they activate via activate.php
    if ($isAdmin !== 1 && $storeType === 0) {
        http_response_code(403);
        echo json_encode(['success' => false,
            'message' => 'Acesso permitido apenas para admin, revendedor ou subrevendedor']);
        $db->close(); exit;
    }

    // Set session (mirrors REF: id, N, admin, store_type, parent_user_id)
    $_SESSION['id']             = (int)$row['id'];
    $_SESSION['N']              = (int)$row['id'];
    $_SESSION['admin']          = $isAdmin;
    $_SESSION['store_type']     = $storeType;
    $_SESSION['parent_user_id'] = $parentId;
    $_SESSION['username']       = $row['USERNAME'];
    $_SESSION['name']           = $row['NAME'] ?? $row['USERNAME'];

    if ($isAdmin === 1) {
        $type = 'admin';       $redirect = '/admin_home.php';
    } elseif ($storeType === 2) {
        $type = 'subreseller'; $redirect = '/users_mac.php';
    } else {
        $type = 'reseller';    $redirect = '/users.php';
    }

    echo json_encode(['success' => true, 'type' => $type, 'redirect' => $redirect,
        'user_id' => $row['id'], 'username' => $row['USERNAME'], 'name' => $row['NAME'] ?? $row['USERNAME']]);

} catch (Exception $e) {
    http_response_code(500);
    echo json_encode(['success' => false, 'message' => 'Erro interno: ' . $e->getMessage()]);
}

$db->close();
?>
