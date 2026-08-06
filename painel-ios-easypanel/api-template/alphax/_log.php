<?php
/**
 * Lightweight structured logger for AlphaX activation events.
 * Writes to api/alphax/_events.log (rotated at 2 MB).
 */
function alphax_log(string $event, array $data = []): void
{
    $logFile = __DIR__ . '/_events.log';
    if (@filesize($logFile) > 2 * 1024 * 1024) {
        @rename($logFile, $logFile . '.old');
    }
    $line = sprintf("[%s] %s %s\n",
        date('Y-m-d H:i:s'),
        strtoupper($event),
        json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
    @file_put_contents($logFile, $line, FILE_APPEND | LOCK_EX);
}
