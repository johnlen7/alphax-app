<?php
header('Content-Type: application/json');

// Carregar o arquivo JSON
$config = json_decode(file_get_contents('config.json'), true);

// Exibir a configuração
echo json_encode($config);
?>
