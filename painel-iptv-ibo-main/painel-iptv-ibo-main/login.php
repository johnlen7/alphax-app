<?php

function getIPAddress()
{
    $ipAddress = 'undefined';

    if (isset($_SERVER)) {
        $ipAddress = $_SERVER['REMOTE_ADDR'];

        if (isset($_SERVER['HTTP_X_FORWARDED_FOR'])) {
            $ipAddress = $_SERVER['HTTP_X_FORWARDED_FOR'];
        } elseif (isset($_SERVER['HTTP_CLIENT_IP'])) {
            $ipAddress = $_SERVER['HTTP_CLIENT_IP'];
        }
    } else {
        $ipAddress = getenv('REMOTE_ADDR');

        if (getenv('HTTP_X_FORWARDED_FOR')) {
            $ipAddress = getenv('HTTP_X_FORWARDED_FOR');
        } elseif (getenv('HTTP_CLIENT_IP')) {
            $ipAddress = getenv('HTTP_CLIENT_IP');
        }
    }

    $ipAddress = htmlspecialchars($ipAddress, ENT_QUOTES, 'UTF-8');
    return $ipAddress;
}

require_once __DIR__ . '/includes/panel_bootstrap.php';
panel_bootstrap(__DIR__);

session_start();
$jsondata111 = file_get_contents("./includes/ansibo.json");
$json111 = json_decode($jsondata111, true);
$col1 = $json111["info"];
$col2 = $col1["aa"];
$db_check1 = new SQLite3("api/.anspanel.db");
$db_check1->exec("CREATE TABLE IF NOT EXISTS USERS(id INT PRIMARY KEY, NAME TEXT, USERNAME TEXT, PASSWORD TEXT, LOGO TEXT)");

$rows = $db_check1->query("SELECT COUNT(*) as count FROM USERS");
$row = $rows->fetchArray();
$numRows = $row["count"];

if ($numRows == 0) {
    $db_check1->exec("INSERT INTO USERS(id, NAME, USERNAME, PASSWORD, LOGO) VALUES('1','Seu Nome','admin','admin','img/logo.png')");
}

$res_login = $db_check1->query("SELECT * FROM USERS WHERE id='1'");
$row_login = $res_login->fetchArray();
$name_login = $row_login["NAME"];
$logo_login = $row_login["LOGO"];

if (isset($_POST["login"])) {
    if (!$db_check1) {
        echo $db_check1->lastErrorMsg();
    }

    $sql_check = "SELECT * FROM USERS WHERE USERNAME='" . $_POST["username"] . "' AND PASSWORD='" . $_POST["password"] . "'";
    $ret_check = $db_check1->query($sql_check);
    $parentUserId = 0;

    while ($row_check = $ret_check->fetchArray()) {
        $id_check = $row_check["id"];
        $store_type = $row_check["store_type"];
        $NAME = $row_check["NAME"];
        $LOGO_check = $row_check["LOGO"];
        $isAdmin = $row_check['ADMIN'];
        $parentUserId = (int) ($row_check['parent_user_id'] ?? 0);
    }

    if (empty($id_check)) {
        $message = "<div class=\"alert alert-danger\" id=\"flash-msg\"><h4><i class=\"icon fa fa-times\"></i>Usuário ou senha inválidos!</h4></div>";
        echo $message;
    } else {
        $_SESSION["admin"] = $isAdmin;
        $_SESSION["N"] = $id_check;
        $_SESSION["id"] = $id_check;
        $_SESSION["store_type"] = $store_type;
        $_SESSION["parent_user_id"] = $parentUserId;

        $path = "users";
        if ($store_type == '2') {
            $path .= '_mac';
        }

        header("Location: $path.php");
    }

    $db_check1->close();
}

$date = date("d-m-Y H:i:s");
$IPADDRESS = getIPAddress();


$jsonFilex = './img/logo/logo_filenames.json';
        
                        // Read the JSON file contents
                         $jsonDatax = file_get_contents($jsonFilex);
                            
                        // Decode the JSON data
                        $imageDatax = json_decode($jsonDatax, true);
                            
                        // Extract the filename
                        $filenamex = $imageDatax[0]['ImageName'];
                        $uploadmethord = $imageDatax[0]['Upload_type'];
                        
                        if ($uploadmethord == "by_file") {
                            $string = $filenamex;
                            $firstLetterRemoved = substr($string, 1);
                            $imageFilex = "$firstLetterRemoved";
                            $methord = "   Upload Method";
                        } elseif ($uploadmethord == "by_url") {
                            $imageFilex = "$filenamex";
                            $methord = "   URL Method";
                        }else{
                            $imageFilex = "fd.png";
                            $methord = "";
                        }
                        
                            


?>

<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Admin AlphaX</title>
    <link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;600;700;800&family=DM+Sans:wght@300;400;500;600&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css">
    <link rel="icon" href="img/logo-alphax.png" type="image/png">
    <style>
        *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }

        body {
            font-family: 'DM Sans', sans-serif;
            background: #08060F;
            color: #F1EDFF;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            position: relative;
            overflow: hidden;
        }

        body::before {
            content: '';
            position: fixed;
            top: -30%; left: -20%;
            width: 700px; height: 700px;
            background: radial-gradient(circle, rgba(124,58,237,0.18) 0%, transparent 70%);
            pointer-events: none;
        }
        body::after {
            content: '';
            position: fixed;
            bottom: -30%; right: -20%;
            width: 600px; height: 600px;
            background: radial-gradient(circle, rgba(192,38,211,0.12) 0%, transparent 70%);
            pointer-events: none;
        }

        .login-wrap {
            position: relative;
            z-index: 1;
            width: 100%;
            max-width: 420px;
            padding: 20px;
        }

        .login-logo {
            text-align: center;
            margin-bottom: 32px;
        }

        .login-logo img {
            width: 72px; height: 72px;
            border-radius: 16px;
            filter: drop-shadow(0 0 20px rgba(124,58,237,0.5));
            margin-bottom: 14px;
        }

        .login-logo .brand-name {
            font-family: 'Syne', sans-serif;
            font-weight: 800;
            font-size: 26px;
            background: linear-gradient(90deg, #fff 0%, #9B8DB5 100%);
            -webkit-background-clip: text;
            -webkit-text-fill-color: transparent;
        }

        .login-logo .brand-sub {
            font-size: 10px;
            color: #6B607F;
            letter-spacing: 3px;
            text-transform: uppercase;
            margin-top: 4px;
        }

        .login-card {
            background: rgba(255,255,255,0.025);
            border: 1px solid rgba(255,255,255,0.07);
            border-radius: 20px;
            padding: 36px 32px;
            backdrop-filter: blur(12px);
            -webkit-backdrop-filter: blur(12px);
            box-shadow: 0 0 60px rgba(124,58,237,0.12);
        }

        .login-card h2 {
            font-family: 'Syne', sans-serif;
            font-size: 18px;
            font-weight: 700;
            color: #F1EDFF;
            text-align: center;
            margin-bottom: 26px;
            letter-spacing: 0.5px;
        }

        .form-group { margin-bottom: 18px; }

        .form-group label {
            display: block;
            font-size: 10px;
            font-weight: 600;
            letter-spacing: 2px;
            text-transform: uppercase;
            color: #6B607F;
            margin-bottom: 8px;
        }

        .input-wrap { position: relative; }

        .input-wrap i {
            position: absolute;
            left: 14px; top: 50%;
            transform: translateY(-50%);
            color: #6B607F;
            font-size: 13px;
        }

        .form-control {
            width: 100%;
            background: rgba(255,255,255,0.05);
            border: 1px solid rgba(255,255,255,0.07);
            border-radius: 10px;
            padding: 12px 14px 12px 40px;
            color: #F1EDFF;
            font-family: 'DM Sans', sans-serif;
            font-size: 14px;
            outline: none;
            transition: border-color 0.2s, box-shadow 0.2s;
        }

        .form-control::placeholder { color: #6B607F; }

        .form-control:focus {
            border-color: rgba(124,58,237,0.6);
            box-shadow: 0 0 0 3px rgba(124,58,237,0.12);
            background: rgba(255,255,255,0.07);
        }

        .pw-group {
            display: flex;
            gap: 8px;
        }

        .pw-group .form-control { flex: 1; }

        .btn-toggle-pw {
            background: rgba(255,255,255,0.05);
            border: 1px solid rgba(255,255,255,0.07);
            border-radius: 10px;
            color: #6B607F;
            padding: 0 16px;
            cursor: pointer;
            transition: all 0.2s;
            font-size: 13px;
        }

        .btn-toggle-pw:hover {
            border-color: rgba(124,58,237,0.4);
            color: #9B8DB5;
        }

        .btn-login {
            width: 100%;
            padding: 13px;
            background: linear-gradient(135deg, #7C3AED, #C026D3);
            border: none;
            border-radius: 10px;
            color: #fff;
            font-family: 'DM Sans', sans-serif;
            font-size: 15px;
            font-weight: 600;
            cursor: pointer;
            box-shadow: 0 0 28px rgba(124,58,237,0.35);
            transition: opacity 0.2s, transform 0.15s;
            margin-top: 6px;
            letter-spacing: 0.5px;
        }

        .btn-login:hover { opacity: 0.88; transform: translateY(-1px); }
        .btn-login:active { transform: translateY(0); }

        .alert-danger {
            background: rgba(239,68,68,0.12);
            border: 1px solid rgba(239,68,68,0.3);
            border-left: 3px solid #EF4444;
            border-radius: 10px;
            color: #fca5a5;
            font-size: 13px;
            padding: 12px 16px;
            margin-bottom: 20px;
            text-align: center;
        }

        ::-webkit-scrollbar { width: 5px; }
        ::-webkit-scrollbar-thumb { background: rgba(124,58,237,0.3); border-radius: 3px; }
    </style>
</head>


<body>

<div class="login-wrap">

  <div class="login-logo">
    <img src="img/logo-alphax.png" alt="AlphaX">
    <div class="brand-name">AlphaX</div>
    <div class="brand-sub">Admin Panel</div>
  </div>

  <div class="login-card">
    <h2>Entrar na sua conta</h2>

    <?php if (isset($message)) echo $message; ?>

    <form method="POST">

      <div class="form-group">
        <label>Usuário</label>
        <div class="input-wrap">
          <i class="fas fa-user"></i>
          <input type="text" class="form-control" placeholder="Digite seu usuário"
                 name="username" required autofocus>
        </div>
      </div>

      <div class="form-group">
        <label>Senha</label>
        <div class="pw-group">
          <div class="input-wrap" style="flex:1;">
            <i class="fas fa-lock"></i>
            <input type="password" class="form-control" placeholder="Digite sua senha"
                   name="password" id="pw-field" required>
          </div>
          <button type="button" class="btn-toggle-pw" onclick="togglePw()" id="pw-btn">
            <i class="fas fa-eye-slash" id="pw-icon"></i>
          </button>
        </div>
      </div>

      <button class="btn-login" name="login" type="submit">
        <i class="fas fa-sign-in-alt" style="margin-right:8px;"></i>ENTRAR
      </button>

    </form>
  </div>

</div>

<script>
function togglePw() {
  var pw = document.getElementById('pw-field');
  var icon = document.getElementById('pw-icon');
  if (pw.type === 'password') {
    pw.type = 'text';
    icon.className = 'fas fa-eye';
  } else {
    pw.type = 'password';
    icon.className = 'fas fa-eye-slash';
  }
}
</script>

</body>
</html>
