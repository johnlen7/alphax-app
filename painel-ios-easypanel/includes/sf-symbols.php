<?php
/**
 * ONBR Player — SF Symbols-style icon helper.
 *
 * Inline SVGs inspired by Apple SF Symbols (24×24 viewBox, 1.5 px stroke,
 * rounded caps/joins). `currentColor` makes them inherit the parent's color.
 *
 * Usage:
 *   echo sf_icon('house');
 *   echo sf_icon('tv', 24, 'Dispositivos');   // size + aria-label
 *
 * When `$label` is provided the icon gets role="img" + aria-label; otherwise
 * it's marked aria-hidden.
 */

function sf_icon($name, $size = 20, $label = null) {
    static $paths = null;
    if ($paths === null) { $paths = onbr_sf_symbol_paths(); }
    $body = $paths[$name] ?? $paths['questionmark.circle'];
    $attrs = [
        'xmlns="http://www.w3.org/2000/svg"',
        'viewBox="0 0 24 24"',
        'width="' . (int) $size . '"',
        'height="' . (int) $size . '"',
        'fill="none"',
        'stroke="currentColor"',
        'stroke-width="1.5"',
        'stroke-linecap="round"',
        'stroke-linejoin="round"',
    ];
    if ($label !== null && $label !== '') {
        $attrs[] = 'role="img"';
        $attrs[] = 'aria-label="' . htmlspecialchars($label) . '"';
    } else {
        $attrs[] = 'aria-hidden="true"';
        $attrs[] = 'focusable="false"';
    }
    return '<svg ' . implode(' ', $attrs) . '>' . $body . '</svg>';
}

function onbr_sf_symbol_paths() {
    return [
        // ─── Navigation / shell ──────────────────────────────────
        'house' => '<path d="M3.5 10.5 12 4l8.5 6.5V20a.5.5 0 0 1-.5.5h-5V14h-6v6.5H4a.5.5 0 0 1-.5-.5v-9.5Z"/>',
        'tv' => '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8 20h8M12 17v3"/>',
        'rectangle.stack' => '<rect x="4" y="8" width="16" height="12" rx="2"/><path d="M6 5h12M7 2h10"/>',
        'creditcard' => '<rect x="3" y="6" width="18" height="13" rx="2"/><path d="M3 10h18M7 15h4"/>',
        'person' => '<circle cx="12" cy="8" r="4"/><path d="M4 20c1.5-4 5-6 8-6s6.5 2 8 6"/>',
        'person.2' => '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 19c1-3 3.5-4.5 6.5-4.5s5.5 1.5 6.5 4.5"/><path d="M16 10a3 3 0 0 0 0-6"/><path d="M18 14c2.5.5 4 2.5 4 5"/>',
        'network' => '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/>',
        'storefront' => '<path d="M4 9h16l-1 11H5L4 9Z"/><path d="M3 9V7l2-4h14l2 4v2M9 13v3M15 13v3"/>',
        'paintbrush' => '<path d="M15 3l6 6-9 9-6-6 9-9Z"/><path d="M6 12l-3 3v4h4l3-3"/>',
        'megaphone' => '<path d="M4 10v4h3l8 5V5l-8 5H4Z"/><path d="M18 9a3 3 0 0 1 0 6"/>',
        'arrow.up.circle' => '<circle cx="12" cy="12" r="9"/><path d="M12 16V8M8 12l4-4 4 4"/>',
        'rectangle.portrait.and.arrow.right' => '<rect x="4" y="4" width="10" height="16" rx="2"/><path d="M14 12h7M18 9l3 3-3 3"/>',
        'sidebar.left' => '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M10 4v16"/>',
        'gear' => '<circle cx="12" cy="12" r="3"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/>',
        'qrcode' => '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v3M14 20h3M20 20v.01"/>',
        'square.grid.2x2' => '<rect x="4" y="4" width="6" height="6" rx="1.5"/><rect x="14" y="4" width="6" height="6" rx="1.5"/><rect x="4" y="14" width="6" height="6" rx="1.5"/><rect x="14" y="14" width="6" height="6" rx="1.5"/>',
        'iphone' => '<rect x="8" y="2.5" width="8" height="19" rx="2"/><path d="M11 5h2M11.5 18.5h1"/>',
        'link' => '<path d="M10 13a5 5 0 0 0 7.1 0l2-2a5 5 0 0 0-7.1-7.1l-1.1 1.1"/><path d="M14 11a5 5 0 0 0-7.1 0l-2 2A5 5 0 0 0 12 20.1l1.1-1.1"/>',

        // ─── Topbar / search / notifications ─────────────────────
        'magnifyingglass' => '<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>',
        'bell' => '<path d="M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15L6 16Z"/><path d="M10 20a2 2 0 0 0 4 0"/>',
        'chevron.down' => '<path d="m6 9 6 6 6-6"/>',
        'chevron.up' => '<path d="m6 15 6-6 6 6"/>',
        'chevron.left' => '<path d="m15 18-6-6 6-6"/>',
        'chevron.right' => '<path d="m9 18 6-6-6-6"/>',

        // ─── Theme ───────────────────────────────────────────────
        'sun.max' => '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/>',
        'moon' => '<path d="M20 15A8 8 0 0 1 9 4a8 8 0 1 0 11 11Z"/>',
        'circle.dashed' => '<path d="M12 3a9 9 0 0 1 4 .9M20 7.5A9 9 0 0 1 21 12M20.5 16a9 9 0 0 1-3 4M12 21a9 9 0 0 1-4-.9M4 16.5A9 9 0 0 1 3 12M3.5 8A9 9 0 0 1 7 4"/>',

        // ─── Actions ─────────────────────────────────────────────
        'plus' => '<path d="M12 5v14M5 12h14"/>',
        'xmark' => '<path d="m6 6 12 12M18 6 6 18"/>',
        'checkmark' => '<path d="m5 12 5 5L20 7"/>',
        'trash' => '<path d="M4 7h16M10 11v6M14 11v6"/><path d="M6 7 7 20a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1l1-13M9 7V4h6v3"/>',
        'pencil' => '<path d="M4 20h4l11-11-4-4L4 16v4Z"/><path d="m14 6 4 4"/>',
        'arrow.clockwise' => '<path d="M21 12a9 9 0 1 1-3-6.7"/><path d="M21 4v5h-5"/>',
        'arrow.up.right' => '<path d="M7 17 17 7M9 7h8v8"/>',
        'arrow.left.arrow.right' => '<path d="M17 4l4 4-4 4M3 8h18M7 20l-4-4 4-4M21 16H3"/>',
        'arrow.down.tray' => '<path d="M12 3v13M7 12l5 5 5-5"/><path d="M4 21h16"/>',
        'arrow.down.circle' => '<circle cx="12" cy="12" r="9"/><path d="M12 7v10M8 13l4 4 4-4"/>',
        'square.and.arrow.up' => '<path d="M12 3v13M7 8l5-5 5 5"/><path d="M20 14v6a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1v-6"/>',
        'doc.on.doc' => '<rect x="8" y="3" width="10" height="13" rx="2"/><path d="M6 8H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h7a2 2 0 0 0 2-2v-1"/>',
        'ellipsis' => '<circle cx="5" cy="12" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="19" cy="12" r="1.2"/>',

        // ─── Auth / feedback ─────────────────────────────────────
        'envelope' => '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 7 9-7"/>',
        'lock' => '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
        'key' => '<circle cx="8" cy="15" r="4"/><path d="m11 12 9-9M17 5l3 3M14 8l3 3"/>',
        'eye' => '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7-10-7-10-7Z"/><circle cx="12" cy="12" r="3"/>',
        'eye.slash' => '<path d="M2 12s4-7 10-7c2.5 0 4.6 1 6.3 2.2M22 12s-4 7-10 7c-2.5 0-4.6-1-6.3-2.2"/><path d="m4 4 16 16"/>',
        'info.circle' => '<circle cx="12" cy="12" r="9"/><path d="M12 16v-4M12 8v.01"/>',
        'exclamationmark.triangle' => '<path d="M10.3 3.9 2.6 17a2 2 0 0 0 1.7 3h15.4a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/><path d="M12 10v4M12 18v.01"/>',
        'checkmark.circle' => '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
        'checkmark.seal' => '<path d="M12 2.5 14.2 5l3.3-.4.8 3.2 2.7 1.8-1.5 3 1.5 3-2.7 1.8-.8 3.2-3.3-.4-2.2 2.5-2.2-2.5-3.3.4-.8-3.2L3 15.6l1.5-3L3 9.6l2.7-1.8.8-3.2 3.3.4L12 2.5Z"/><path d="m8.5 12 2.2 2.2 4.8-5"/>',
        'xmark.circle' => '<circle cx="12" cy="12" r="9"/><path d="m9 9 6 6M15 9l-6 6"/>',
        'plus.circle' => '<circle cx="12" cy="12" r="9"/><path d="M12 8v8M8 12h8"/>',
        'play.circle' => '<circle cx="12" cy="12" r="9"/><path d="M10 8.5v7l6-3.5-6-3.5Z"/>',
        'pause.circle' => '<circle cx="12" cy="12" r="9"/><path d="M9.5 8.5v7M14.5 8.5v7"/>',
        'person.badge.clock' => '<circle cx="9" cy="8" r="3.5"/><path d="M2.8 19c1.1-3.2 3.6-4.8 6.2-4.8 1.3 0 2.5.4 3.5 1.1"/><circle cx="17" cy="17" r="4"/><path d="M17 14.8V17l1.5 1"/>',
        'clock.arrow.circlepath' => '<circle cx="12" cy="12" r="8"/><path d="M12 7v5l3 2"/><path d="M4 12a8 8 0 0 1 13.7-5.6M18 3.5v3.3h-3.3"/>',
        'questionmark.circle' => '<circle cx="12" cy="12" r="9"/><path d="M9.5 9a2.5 2.5 0 0 1 4.8.7c0 1.7-2.3 2-2.3 3.8M12 17v.01"/>',

        // ─── Misc ────────────────────────────────────────────────
        'globe' => '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/>',
        'tray' => '<path d="M4 14h4l2 3h4l2-3h4"/><path d="M5 14 7 5h10l2 9v5a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1v-5Z"/>',
        'photo' => '<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="m4 17 5-5 4 4 2-2 5 5"/>',
        'gift' => '<rect x="4" y="9" width="16" height="11" rx="1.5"/><path d="M12 9v11M4 13h16M7.5 9C5 7 6.2 4.5 8.3 5c1.6.4 2.7 2.2 3.7 4M16.5 9C19 7 17.8 4.5 15.7 5c-1.6.4-2.7 2.2-3.7 4"/>',
        'dollarsign.circle' => '<circle cx="12" cy="12" r="9"/><path d="M12 6v12M15 8.5c-1-.8-5-1.2-5 1.2 0 2.8 5 1.5 5 4.4 0 2.4-4 2-5 1.2"/>',
        'message' => '<path d="M5 6h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H9l-5 4v-4H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z"/>',
        'list.bullet.rectangle' => '<rect x="4" y="5" width="16" height="14" rx="2"/><path d="M9 9h7M9 12h7M9 15h7M6.8 9h.01M6.8 12h.01M6.8 15h.01"/>',
        'play.fill' => '<path fill="currentColor" stroke="none" d="M7 4v16l13-8L7 4Z"/>',
        'pause' => '<rect x="7" y="5" width="3.5" height="14" rx="1"/><rect x="13.5" y="5" width="3.5" height="14" rx="1"/>',
    ];
}
