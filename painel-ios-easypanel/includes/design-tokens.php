<?php
/**
 * ONBR Player — Design Tokens.
 *
 * Emits a <style> block with the full CSS variable system used by
 * onbr-design.css and every redesigned page. Also outputs the tiny
 * bootstrap script that honors a persisted theme preference
 * ('light' | 'dark' | 'auto') from localStorage and reapplies it
 * before paint to avoid a flash of wrong theme.
 *
 * Usage (inside <head>, BEFORE any stylesheet):
 *   <?php require_once __DIR__ . '/includes/design-tokens.php'; onbr_design_tokens(); ?>
 */

function onbr_design_tokens() {
    ?>
<style id="onbr-design-tokens">
    :root {
        color-scheme: light dark;

        /* ─── Surfaces ──────────────────────────────────────────── */
        --bg: #FFFFFF;
        --bg-elevated: #F5F5F7;
        --surface: #FFFFFF;
        --surface-elevated: #FFFFFF;
        --surface-sunken: #F5F5F7;

        /* ─── Labels (text) ─────────────────────────────────────── */
        --label: #1D1D1F;
        --label-secondary: #86868B;
        --label-tertiary: #A1A1A6;
        --label-quaternary: #C7C7CC;
        --label-on-accent: #FFFFFF;

        /* ─── Separators & fills ────────────────────────────────── */
        --separator: rgba(60, 60, 67, 0.12);
        --separator-strong: rgba(60, 60, 67, 0.24);
        --fill: rgba(120, 120, 128, 0.08);
        --fill-strong: rgba(120, 120, 128, 0.16);
        --fill-hover: rgba(120, 120, 128, 0.12);

        /* ─── Accents (Apple System) ────────────────────────────── */
        --accent: #0071E3;
        --accent-hover: #0077ED;
        --accent-pressed: #006EDB;
        --accent-soft: rgba(0, 113, 227, 0.10);

        /* ─── Semantic ──────────────────────────────────────────── */
        --success: #34C759;
        --success-soft: rgba(52, 199, 89, 0.12);
        --warning: #FF9500;
        --warning-soft: rgba(255, 149, 0, 0.12);
        --danger: #FF3B30;
        --danger-hover: #FF453A;
        --danger-soft: rgba(255, 59, 48, 0.10);
        --info: #5AC8FA;
        --info-soft: rgba(90, 200, 250, 0.12);

        /* ─── Radii ─────────────────────────────────────────────── */
        --radius-xs: 6px;
        --radius-sm: 8px;
        --radius-md: 10px;
        --radius-lg: 14px;
        --radius-xl: 18px;
        --radius-2xl: 24px;
        --radius-pill: 999px;

        /* ─── Spacing scale (4px base) ──────────────────────────── */
        --space-1: 4px;
        --space-2: 8px;
        --space-3: 12px;
        --space-4: 16px;
        --space-5: 20px;
        --space-6: 24px;
        --space-7: 32px;
        --space-8: 48px;
        --space-9: 64px;

        /* ─── Shadows ───────────────────────────────────────────── */
        --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.04), 0 1px 3px rgba(0, 0, 0, 0.06);
        --shadow-md: 0 4px 16px rgba(0, 0, 0, 0.06);
        --shadow-lg: 0 12px 40px rgba(0, 0, 0, 0.10);
        --shadow-focus: 0 0 0 3px rgba(0, 113, 227, 0.35);

        /* ─── Materials ─────────────────────────────────────────── */
        --blur-material: saturate(180%) blur(20px);
        --blur-thin: saturate(180%) blur(10px);

        /* ─── Motion ────────────────────────────────────────────── */
        --motion-fast: 120ms;
        --motion-base: 180ms;
        --motion-slow: 260ms;
        --ease-out: cubic-bezier(0.4, 0, 0.2, 1);
        --ease-in-out: cubic-bezier(0.4, 0, 0.6, 1);

        /* ─── Typography ────────────────────────────────────────── */
        --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "Inter", "Helvetica Neue", Helvetica, Arial, sans-serif;
        --font-mono: ui-monospace, "SF Mono", "Menlo", "Monaco", "Consolas", monospace;

        /* ─── Layout ────────────────────────────────────────────── */
        --sidebar-width: 260px;
        --sidebar-width-collapsed: 72px;
        --topbar-height: 56px;
        --content-max: 1280px;
    }

    /* Dark mode via system preference OR explicit data-theme="dark" on <html>. */
    @media (prefers-color-scheme: dark) {
        :root:not([data-theme="light"]) {
            --bg: #000000;
            --bg-elevated: #1C1C1E;
            --surface: #1C1C1E;
            --surface-elevated: #2C2C2E;
            --surface-sunken: #000000;

            --label: #F5F5F7;
            --label-secondary: #98989D;
            --label-tertiary: #6D6D72;
            --label-quaternary: #48484A;
            --label-on-accent: #FFFFFF;

            --separator: rgba(84, 84, 88, 0.36);
            --separator-strong: rgba(84, 84, 88, 0.60);
            --fill: rgba(120, 120, 128, 0.18);
            --fill-strong: rgba(120, 120, 128, 0.28);
            --fill-hover: rgba(120, 120, 128, 0.24);

            --accent: #0A84FF;
            --accent-hover: #409CFF;
            --accent-pressed: #0066CC;
            --accent-soft: rgba(10, 132, 255, 0.18);

            --success: #30D158;
            --success-soft: rgba(48, 209, 88, 0.18);
            --warning: #FF9F0A;
            --warning-soft: rgba(255, 159, 10, 0.18);
            --danger: #FF453A;
            --danger-hover: #FF6961;
            --danger-soft: rgba(255, 69, 58, 0.18);
            --info: #64D2FF;
            --info-soft: rgba(100, 210, 255, 0.18);

            --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.3);
            --shadow-md: 0 4px 16px rgba(0, 0, 0, 0.4);
            --shadow-lg: 0 12px 40px rgba(0, 0, 0, 0.5);
            --shadow-focus: 0 0 0 3px rgba(10, 132, 255, 0.45);
        }
    }

    /* Forced dark theme (user override). */
    :root[data-theme="dark"] {
        --bg: #000000;
        --bg-elevated: #1C1C1E;
        --surface: #1C1C1E;
        --surface-elevated: #2C2C2E;
        --surface-sunken: #000000;

        --label: #F5F5F7;
        --label-secondary: #98989D;
        --label-tertiary: #6D6D72;
        --label-quaternary: #48484A;

        --separator: rgba(84, 84, 88, 0.36);
        --separator-strong: rgba(84, 84, 88, 0.60);
        --fill: rgba(120, 120, 128, 0.18);
        --fill-strong: rgba(120, 120, 128, 0.28);
        --fill-hover: rgba(120, 120, 128, 0.24);

        --accent: #0A84FF;
        --accent-hover: #409CFF;
        --accent-pressed: #0066CC;
        --accent-soft: rgba(10, 132, 255, 0.18);

        --success: #30D158;
        --success-soft: rgba(48, 209, 88, 0.18);
        --warning: #FF9F0A;
        --warning-soft: rgba(255, 159, 10, 0.18);
        --danger: #FF453A;
        --danger-hover: #FF6961;
        --danger-soft: rgba(255, 69, 58, 0.18);
        --info: #64D2FF;
        --info-soft: rgba(100, 210, 255, 0.18);

        --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.3);
        --shadow-md: 0 4px 16px rgba(0, 0, 0, 0.4);
        --shadow-lg: 0 12px 40px rgba(0, 0, 0, 0.5);
        --shadow-focus: 0 0 0 3px rgba(10, 132, 255, 0.45);
    }

    @media (prefers-reduced-motion: reduce) {
        :root {
            --motion-fast: 0ms;
            --motion-base: 0ms;
            --motion-slow: 0ms;
        }
    }
</style>
<script>
// Restore persisted theme before paint to avoid flash.
(function(){
    try {
        var t = localStorage.getItem('onbr-theme');
        if (t === 'light' || t === 'dark') {
            document.documentElement.setAttribute('data-theme', t);
        }
    } catch(_) {}
})();
</script>
    <?php
}
