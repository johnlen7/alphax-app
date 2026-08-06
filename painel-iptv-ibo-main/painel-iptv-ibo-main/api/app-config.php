<?php
/**
 * AlphaX Panel - App Config Endpoint
 *
 * Returns app configuration for Roku (login background, etc.)
 * GET /api/app-config
 */

header('Content-Type: application/json; charset=UTF-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

$response = [
    'success' => true,
    'login_background_image' => '',
    'app_name' => 'Alpha X',
    'app_version' => '1.0.0'
];

// Build base URL for this server
$protocol = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
$host = isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : 'localhost';
// Script is at /api/app-config.php, panel root is one level up
$scriptDir = dirname($_SERVER['SCRIPT_NAME']); // "/api"
$panelBase = dirname($scriptDir);              // "/" or "/painel-ibo_v3.9"
if ($panelBase === '\\' || $panelBase === '.') $panelBase = '';
$panelBase = rtrim($panelBase, '/');
$baseUrl = $protocol . '://' . $host . $panelBase;

// Read background image from image_filenames.json (set via Image.php in admin panel)
$jsonFile = __DIR__ . '/../img/fundo/image_filenames.json';
if (file_exists($jsonFile)) {
    $jsonData = @file_get_contents($jsonFile);
    $imageData = @json_decode($jsonData, true);
    if ($imageData && is_array($imageData) && isset($imageData[0]['ImageName'])) {
        $imageName = $imageData[0]['ImageName'];
        $uploadType = isset($imageData[0]['Upload_type']) ? $imageData[0]['Upload_type'] : '';

        if ($uploadType === 'by_url') {
            $response['login_background_image'] = $imageName;
        } elseif ($uploadType === 'by_file') {
            // ImageName example: "../img_custom/Img/default_bg.jpg" (relative to img/fundo/)
            // Strip "../" and "./" prefixes to get path relative to panel root
            $cleanPath = $imageName;
            while (strpos($cleanPath, '../') === 0) {
                $cleanPath = substr($cleanPath, 3);
            }
            if (strpos($cleanPath, './') === 0) {
                $cleanPath = substr($cleanPath, 2);
            }
            // Resolve relative to panel root (__DIR__/.. = panel root)
            $panelRoot = realpath(__DIR__ . '/..');
            $resolvedPath = $panelRoot . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $cleanPath);
            if (file_exists($resolvedPath)) {
                $response['login_background_image'] = $baseUrl . '/' . $cleanPath;
            }
        }
    }
}

// Also include logo URL
$logoFile = __DIR__ . '/../img/logo/logo_filenames.json';
if (file_exists($logoFile)) {
    $logoJson = @file_get_contents($logoFile);
    $logoData = @json_decode($logoJson, true);
    if ($logoData && is_array($logoData) && isset($logoData[0]['ImageName'])) {
        $response['logo'] = $logoData[0]['ImageName'];
    }
}

echo json_encode($response, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
