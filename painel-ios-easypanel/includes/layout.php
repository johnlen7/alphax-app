<?php
/**
 * ONBR Player — Unified layout shell.
 *
 * Renders the premium sidebar + topbar + content shell used by every
 * authenticated page. Consumes design tokens, onbr-design.css and
 * SF Symbols helpers.
 *
 * Usage:
 *   <?php
 *     require_once __DIR__ . '/includes/layout.php';
 *     layout_start([
 *         'active'   => 'devices',                 // sidebar item key
 *         'title'    => t('page.title_dashboard'), // <title>
 *         'heading'  => t('dashboard.title'),      // H1 (optional, falls back to nav label)
 *         'subtitle' => t('dashboard.subtitle'),
 *         'is_admin' => $_SESSION['admin'] ?? 0,
 *         'user'     => ['name' => $name, 'initials' => 'AB'],
 *         'primary_action' => '<a class="onbr-btn onbr-btn--primary" href="new.php">Add</a>',
 *     ]);
 *   ?>
 *   <!-- page body -->
 *   <?php layout_end(); ?>
 */

require_once __DIR__ . '/i18n.php';
require_once __DIR__ . '/design-tokens.php';
require_once __DIR__ . '/sf-symbols.php';

if (session_status() !== PHP_SESSION_ACTIVE) { @session_start(); }

function layout_nav_items($is_admin = false) {
    $personal = [
        ['key' => 'devices',   'href' => 'users.php',            'icon' => 'tv',               'label' => t('shell.nav.devices')],
        ['key' => 'playlists', 'href' => 'playlists_mac.php',    'icon' => 'rectangle.stack',  'label' => t('shell.nav.playlists')],
        ['key' => 'payment',   'href' => 'pagamento.php',        'icon' => 'creditcard',       'label' => t('shell.nav.payment')],
        ['key' => 'profile',   'href' => 'profile.php',          'icon' => 'person',           'label' => t('shell.nav.profile')],
        ['key' => 'qrcode',    'href' => 'qrcode.php',           'icon' => 'qrcode',           'label' => t('shell.nav.qrcode')],
    ];
    $admin = [
        ['key' => 'admin_home',   'href' => 'admin_home.php',    'icon' => 'house',            'label' => t('shell.nav.admin_home')],
        ['key' => 'all_users',    'href' => 'all_users.php',     'icon' => 'person.2',         'label' => t('shell.nav.all_users')],
        ['key' => 'alphax_users', 'href' => 'alphax_users.php',  'icon' => 'iphone',           'label' => 'AlphaX iOS'],
        ['key' => 'alphax_pair',  'href' => 'alphax_pair.php',   'icon' => 'link',             'label' => 'AlphaX Pareamento'],
        ['key' => 'subresellers', 'href' => 'subresellers.php',  'icon' => 'person.2',         'label' => t('shell.nav.subresellers')],
        ['key' => 'dns',          'href' => 'dns_servers.php',   'icon' => 'network',          'label' => t('shell.nav.dns')],
        ['key' => 'stores',       'href' => 'stores.php',        'icon' => 'storefront',       'label' => t('shell.nav.stores')],
        ['key' => 'theme',        'href' => 'theme.php',         'icon' => 'paintbrush',       'label' => t('shell.nav.theme')],
        ['key' => 'ads',          'href' => 'ads.php',           'icon' => 'megaphone',        'label' => t('shell.nav.ads')],
        ['key' => 'update',       'href' => 'update.php',        'icon' => 'arrow.up.circle',  'label' => t('shell.nav.update')],
    ];
    return [
        'personal' => $personal,
        'admin'    => $is_admin ? $admin : [],
    ];
}

function layout_render_nav_item($item, $active) {
    $is_active = ($item['key'] === $active);
    $aria = $is_active ? ' aria-current="page"' : '';
    return '<li><a class="onbr-nav-item" href="' . htmlspecialchars($item['href']) . '"' . $aria . '>'
        . sf_icon($item['icon'], 20)
        . '<span>' . htmlspecialchars($item['label']) . '</span>'
        . '</a></li>';
}

function layout_start(array $opts = []) {
    $opts = array_merge([
        'active'         => '',
        'title'          => t('page.title_dashboard'),
        'heading'        => '',
        'subtitle'       => '',
        'breadcrumb'     => '',
        'is_admin'       => false,
        'user'           => ['name' => 'User', 'initials' => 'U'],
        'logo_url'       => 'img/logo-alphax.png',
        'brand_title'    => 'ALPHAX',
        'brand_subtitle' => '',
        'primary_action' => '',
        'show_search'    => false,
        'home_href'      => 'users.php',
        'logout_href'    => 'logout.php',
        // Raw HTML appended inside <head>. Used by legacy shims to keep
        // Bootstrap/FontAwesome/datetimepicker stylesheets until cleanup.
        'extra_head'     => '',
        // When provided, replaces the default sidebar sections entirely.
        // Format: [['title' => '...', 'items' => [[key,href,icon,label], ...]], ...]
        'sections'       => null,
    ], $opts);

    if ($opts['sections'] === null) {
        $auto = layout_nav_items((bool) $opts['is_admin']);
        $opts['sections'] = [
            ['title' => t('shell.nav.section_personal'), 'items' => $auto['personal']],
        ];
        if (!empty($auto['admin'])) {
            $opts['sections'][] = ['title' => t('shell.nav.section_admin'), 'items' => $auto['admin']];
        }
    }
    $nav = ['personal' => $opts['sections'][0]['items'] ?? [], 'admin' => []];
    $current_lang = i18n_current();
    $langs = [
        'pt-BR' => ['code' => 'PT', 'label' => t('shell.lang.pt_label')],
        'en'    => ['code' => 'EN', 'label' => t('shell.lang.en_label')],
        'es'    => ['code' => 'ES', 'label' => t('shell.lang.es_label')],
    ];

    // If caller didn't give us a heading, pull the label from the active nav item.
    if ($opts['heading'] === '') {
        foreach ($opts['sections'] as $sec) {
            foreach ($sec['items'] as $n) {
                if (($n['key'] ?? null) === $opts['active']) { $opts['heading'] = $n['label']; break 2; }
            }
        }
    }
    if ($opts['breadcrumb'] === '') { $opts['breadcrumb'] = $opts['heading']; }

    $user_name = htmlspecialchars($opts['user']['name'] ?? 'User');
    $user_initials = htmlspecialchars($opts['user']['initials'] ?? mb_strtoupper(mb_substr($opts['user']['name'] ?? 'U', 0, 1)));

    ?><!DOCTYPE html>
<html lang="<?= htmlspecialchars(t('html_lang')) ?>" dir="ltr">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="theme-color" content="#FFFFFF" media="(prefers-color-scheme: light)">
    <meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
    <title><?= htmlspecialchars($opts['title']) ?></title>
    <link rel="icon" href="img/logo-alphax.png" type="image/png">
    <?php onbr_design_tokens(); ?>
    <link rel="stylesheet" href="css/onbr-design.css">
    <?= $opts['extra_head'] ?>
</head>
<body>
<div class="onbr-shell" id="onbrShell">

    <aside class="onbr-sidebar" aria-label="<?= htmlspecialchars(t('a11y.menu_toggle')) ?>">
        <a class="onbr-sidebar__brand" href="<?= htmlspecialchars($opts['home_href']) ?>">
            <img class="onbr-sidebar__brand-logo" src="<?= htmlspecialchars($opts['logo_url']) ?>" alt="">
            <span class="onbr-sidebar__brand-text">
                <span class="onbr-sidebar__brand-title"><?= htmlspecialchars($opts['brand_title']) ?></span>
                <?php if ($opts['brand_subtitle']): ?>
                    <span class="onbr-sidebar__brand-subtitle"><?= htmlspecialchars($opts['brand_subtitle']) ?></span>
                <?php endif; ?>
            </span>
        </a>

        <nav class="onbr-sidebar__scroll" aria-label="Primary">
            <?php foreach ($opts['sections'] as $section): if (empty($section['items'])) continue; ?>
                <?php $sectionClass = 'onbr-nav-section' . (!empty($section['class']) ? ' ' . htmlspecialchars($section['class']) : ''); ?>
                <section class="<?= $sectionClass ?>">
                    <?php if (!empty($section['title'])): ?>
                        <div class="onbr-nav-section__title"><?= htmlspecialchars($section['title']) ?></div>
                    <?php endif; ?>
                    <ul class="onbr-nav-list">
                        <?php foreach ($section['items'] as $item) echo layout_render_nav_item($item, $opts['active']); ?>
                    </ul>
                </section>
            <?php endforeach; ?>
        </nav>

        <div class="onbr-sidebar__footer">
            <div class="onbr-segmented" role="group" aria-label="<?= htmlspecialchars(t('a11y.lang_switcher')) ?>">
                <?php foreach ($langs as $code => $meta):
                    $selected = ($code === $current_lang) ? 'true' : 'false'; ?>
                    <a class="onbr-segmented__item" href="?lang=<?= urlencode($code) ?>"
                       aria-selected="<?= $selected ?>"
                       aria-label="<?= htmlspecialchars($meta['label']) ?>">
                        <?= htmlspecialchars($meta['code']) ?>
                    </a>
                <?php endforeach; ?>
            </div>

            <button type="button" class="onbr-icon-btn" id="onbrThemeToggle"
                    aria-label="<?= htmlspecialchars(t('a11y.theme_toggle')) ?>">
                <?= sf_icon('sun.max', 18) ?>
            </button>

            <a class="onbr-user-menu" href="profile.php">
                <span class="onbr-user-menu__avatar"><?= $user_initials ?></span>
                <span class="onbr-user-menu__label">
                    <span class="onbr-user-menu__name"><?= $user_name ?></span>
                    <span class="onbr-user-menu__meta"><?= htmlspecialchars(t('shell.user_menu.profile')) ?></span>
                </span>
            </a>

            <a class="onbr-nav-item" href="<?= htmlspecialchars($opts['logout_href']) ?>" style="color: var(--danger);">
                <?= sf_icon('rectangle.portrait.and.arrow.right', 20) ?>
                <span><?= htmlspecialchars(t('shell.nav.logout')) ?></span>
            </a>
        </div>
    </aside>

    <div class="onbr-content">
        <header class="onbr-topbar" role="banner">
            <button type="button" class="onbr-icon-btn" id="onbrDrawerToggle"
                    aria-label="<?= htmlspecialchars(t('a11y.menu_toggle')) ?>"
                    style="display:none">
                <?= sf_icon('sidebar.left', 18) ?>
            </button>

            <div class="onbr-topbar__breadcrumb">
                <strong><?= htmlspecialchars($opts['breadcrumb']) ?></strong>
            </div>

            <?php if ($opts['show_search']): ?>
            <div class="onbr-topbar__search" role="search">
                <?= sf_icon('magnifyingglass', 16, t('a11y.search_icon')) ?>
                <input type="search" id="onbrSearch"
                       placeholder="<?= htmlspecialchars(t('shell.topbar.search_placeholder')) ?>"
                       aria-label="<?= htmlspecialchars(t('shell.topbar.search_placeholder')) ?>">
                <kbd><?= htmlspecialchars(t('shell.topbar.search_shortcut')) ?></kbd>
            </div>
            <?php endif; ?>

            <div class="onbr-topbar__actions"></div>
        </header>

        <main class="onbr-content__body" role="main">
            <?php if ($opts['heading']): ?>
            <div class="onbr-page-header">
                <div class="onbr-page-header__text">
                    <h1 class="onbr-page-header__title"><?= htmlspecialchars($opts['heading']) ?></h1>
                    <?php if ($opts['subtitle']): ?>
                        <p class="onbr-page-header__subtitle"><?= htmlspecialchars($opts['subtitle']) ?></p>
                    <?php endif; ?>
                </div>
                <?php if ($opts['primary_action']): ?>
                    <div class="onbr-page-header__actions"><?= $opts['primary_action'] ?></div>
                <?php endif; ?>
            </div>
            <?php endif; ?>

<?php
}

function layout_end() {
    ?>
        </main>
    </div>
</div>

<div class="onbr-toasts" id="onbrToasts" aria-live="polite" aria-atomic="true"></div>

<script>
(function(){
    // ─── Theme toggle (light → dark → auto) ───────────────────
    var THEMES = ['auto', 'light', 'dark'];
    var toggle = document.getElementById('onbrThemeToggle');
    function currentTheme() { return localStorage.getItem('onbr-theme') || 'auto'; }
    function applyTheme(t) {
        if (t === 'auto') { document.documentElement.removeAttribute('data-theme'); }
        else { document.documentElement.setAttribute('data-theme', t); }
        try { localStorage.setItem('onbr-theme', t); } catch(_) {}
    }
    if (toggle) {
        toggle.addEventListener('click', function(){
            var now = currentTheme();
            var next = THEMES[(THEMES.indexOf(now) + 1) % THEMES.length];
            applyTheme(next);
        });
    }

    // ─── Mobile drawer ────────────────────────────────────────
    var shell = document.getElementById('onbrShell');
    var drawerBtn = document.getElementById('onbrDrawerToggle');
    function syncDrawerBtn() {
        if (!drawerBtn) return;
        drawerBtn.style.display = (window.matchMedia('(max-width: 768px)').matches) ? '' : 'none';
    }
    syncDrawerBtn();
    window.addEventListener('resize', syncDrawerBtn);
    if (drawerBtn) {
        drawerBtn.addEventListener('click', function(){
            var open = shell.getAttribute('data-drawer') === 'open';
            shell.setAttribute('data-drawer', open ? 'closed' : 'open');
        });
        document.addEventListener('click', function(e){
            if (!shell.hasAttribute('data-drawer')) return;
            if (shell.getAttribute('data-drawer') !== 'open') return;
            var sidebar = shell.querySelector('.onbr-sidebar');
            if (sidebar && !sidebar.contains(e.target) && !drawerBtn.contains(e.target)) {
                shell.setAttribute('data-drawer', 'closed');
            }
        });
    }

    // ─── ⌘K / Ctrl+K → focus search ───────────────────────────
    var search = document.getElementById('onbrSearch');
    if (search) {
        document.addEventListener('keydown', function(e){
            if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
                e.preventDefault();
                search.focus();
                search.select();
            }
        });
    }

    // ─── Toast API: window.onbrToast(message, type) ───────────
    var container = document.getElementById('onbrToasts');
    window.onbrToast = function(msg, type) {
        if (!container) return;
        var el = document.createElement('div');
        el.className = 'onbr-toast onbr-toast--' + (type || 'info');
        el.textContent = msg;
        container.appendChild(el);
        setTimeout(function(){
            el.style.transition = 'opacity .25s';
            el.style.opacity = '0';
            setTimeout(function(){ el.remove(); }, 250);
        }, 3000);
    };
})();
</script>
</body>
</html>
<?php
}
