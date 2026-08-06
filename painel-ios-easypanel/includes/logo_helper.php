<?php

if (!function_exists('panel_get_logo_src')) {
    function panel_get_logo_src(string $default = './img/logo-alphax.png'): string
    {
        $jsonPath = __DIR__ . '/../img/logo/logo_filenames.json';
        if (!file_exists($jsonPath)) {
            return $default;
        }

        $raw = @file_get_contents($jsonPath);
        if ($raw === false || trim($raw) === '') {
            return $default;
        }

        $data = json_decode($raw, true);
        if (!is_array($data) || !isset($data[0]) || !is_array($data[0])) {
            return $default;
        }

        $imageName = trim((string) ($data[0]['ImageName'] ?? ''));
        $uploadType = strtolower(trim((string) ($data[0]['Upload_type'] ?? '')));
        if ($imageName === '') {
            return $default;
        }

        $isRemote = preg_match('~^(https?:)?//~i', $imageName) === 1;
        if ($uploadType === 'by_url') {
            return $isRemote ? $imageName : $default;
        }

        // by_file: normalize relative paths used by old/new uploads
        if (strpos($imageName, '../') === 0) {
            $imageName = './' . substr($imageName, 3);
        } elseif (!$isRemote && strpos($imageName, './') !== 0) {
            $imageName = './' . ltrim($imageName, '/');
        }

        return $imageName !== '' ? $imageName : $default;
    }
}

