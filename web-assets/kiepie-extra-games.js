/*
 * Kiepie Quad — Extra Games window.
 *
 * The MainMenu "EXTRA GAMES" button asks the browser to open
 * https://shape-keeper.vercel.app in a new tab. Re-exporting the Godot build to
 * change that constant needs the Talo game key (not available offline), so the
 * shell intercepts that one URL and opens a proper Extra Games window instead —
 * every sibling TeacherEvan game, plus the shared support hub.
 *
 * Self-contained: no network, no dependency on the Godot bundle, and it only
 * touches anchors whose href is exactly the ShapeKeeper origin, so normal links
 * keep working.
 */
(function KiepieExtraGamesWindow() {
    'use strict';

    var SHAPEKEEPER = 'https://shape-keeper.vercel.app';
    var SUPPORT_HUB = 'https://shape-keeper.vercel.app/donate.html?game=kiepie';

    var GAMES = [
        {
            name: 'ShapeKeeper',
            tagline: 'Dots and Boxes — local hot-seat, AI opponents, online lobbies.',
            url: 'https://shape-keeper.vercel.app',
            accent: '#5b9bff',
        },
        {
            name: 'Budget Boss',
            tagline: 'Privacy-first budgeting that stays on your device.',
            url: 'https://budget-bitch-green.vercel.app',
            accent: '#f5b727',
        },
        {
            name: 'Phonics Fun',
            tagline: 'Space-themed A–Z letter sounds for young readers.',
            url: 'https://phonics-fun-theta.vercel.app',
            accent: '#7cd4ff',
        },
        {
            name: "Mom's Dragonfly",
            tagline: 'Offline travel companion: nearby places, budget, tickets, reminders.',
            url: 'https://mom-s-dragonfly.vercel.app',
            accent: '#8be9a8',
        },
        {
            name: 'PPF QuizBuddy',
            tagline: 'English tense trainer with 90 questions and grammar insights.',
            url: 'https://quiz-buddy-pp-ftense.vercel.app',
            accent: '#c39bff',
        },
        {
            name: 'Math Master',
            tagline: 'Star Wars-themed algebra and arithmetic drills with falling-symbol capture.',
            url: 'https://math-master-html.vercel.app',
            accent: '#ffd166',
        },
    ];

    var STYLE_ID = 'kiepie-extra-games-style';
    var OVERLAY_ID = 'kiepie-extra-games-overlay';

    function css() {
        return [
            '#' + OVERLAY_ID + '{position:fixed;inset:0;z-index:2147483000;display:flex;align-items:center;justify-content:center;padding:18px;background:rgba(6,10,28,.86);backdrop-filter:blur(8px);-webkit-backdrop-filter:blur(8px);font-family:Arial,Helvetica,sans-serif;color:#e8eeff;}',
            '#' + OVERLAY_ID + ' .keg-card{width:min(620px,100%);max-height:88vh;overflow-y:auto;padding:22px;border-radius:20px;border:1px solid rgba(232,238,255,.16);background:#0d1430;box-shadow:0 24px 60px rgba(0,0,0,.55);display:flex;flex-direction:column;gap:14px;}',
            '#' + OVERLAY_ID + ' .keg-head{display:flex;align-items:flex-start;justify-content:space-between;gap:12px;}',
            '#' + OVERLAY_ID + ' h2{margin:0;font:800 20px/1.1 Arial,Helvetica,sans-serif;letter-spacing:3px;text-transform:uppercase;color:#ffd16b;}',
            '#' + OVERLAY_ID + ' .keg-sub{margin:6px 0 0;font-size:13px;color:#9db2c4;}',
            '#' + OVERLAY_ID + ' .keg-close{flex:0 0 auto;width:40px;height:40px;border-radius:999px;border:1px solid rgba(232,238,255,.25);background:transparent;color:#e8eeff;font-size:16px;line-height:1;cursor:pointer;}',
            '#' + OVERLAY_ID + ' .keg-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:10px;}',
            '#' + OVERLAY_ID + ' .keg-game{position:relative;display:flex;flex-direction:column;gap:4px;padding:14px 40px 14px 14px;min-height:96px;border-radius:14px;border:1px solid rgba(232,238,255,.16);background:rgba(255,255,255,.03);color:#e8eeff;text-decoration:none;}',
            '#' + OVERLAY_ID + ' .keg-game:hover,#' + OVERLAY_ID + ' .keg-game:focus-visible{border-color:var(--keg-accent,#ffd16b);background:rgba(255,255,255,.07);}',
            '#' + OVERLAY_ID + ' .keg-name{font:700 15px/1.2 Arial,Helvetica,sans-serif;letter-spacing:.5px;color:var(--keg-accent,#ffd16b);}',
            '#' + OVERLAY_ID + ' .keg-tag{font-size:12px;line-height:1.35;color:#9db2c4;}',
            '#' + OVERLAY_ID + ' .keg-arrow{position:absolute;top:12px;right:14px;font-size:13px;color:#9db2c4;}',
            '#' + OVERLAY_ID + ' .keg-foot{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:10px;border-top:1px solid rgba(232,238,255,.16);padding-top:12px;}',
            '#' + OVERLAY_ID + ' .keg-support{display:inline-flex;align-items:center;min-height:44px;padding:0 16px;border-radius:999px;border:1px solid rgba(232,238,255,.25);color:#e8eeff;font-size:13px;text-decoration:none;}',
            '#' + OVERLAY_ID + ' .keg-note{margin:0;font-size:11px;color:#9db2c4;}',
            '@media (prefers-reduced-motion: reduce){#' + OVERLAY_ID + ' *{transition:none!important;}}',
        ].join('\n');
    }

    function isExtraGamesHref(href) {
        if (typeof href !== 'string') return false;
        var trimmed = href.trim().replace(/\/+$/, '');
        return trimmed === SHAPEKEEPER;
    }

    var lastFocus = null;

    function close() {
        var overlay = document.getElementById(OVERLAY_ID);
        if (!overlay) return;
        if (overlay.parentNode) overlay.parentNode.removeChild(overlay);
        if (lastFocus && typeof lastFocus.focus === 'function') lastFocus.focus();
        document.removeEventListener('keydown', onKey, true);
    }

    function onKey(event) {
        if (event.key === 'Escape' || event.key === 'Esc') {
            event.preventDefault();
            event.stopPropagation();
            close();
            return;
        }
        if (event.key === 'Tab') {
            var overlay = document.getElementById(OVERLAY_ID);
            if (!overlay) return;
            var items = overlay.querySelectorAll('a[href], button:not([disabled])');
            if (!items.length) return;
            var first = items[0];
            var last = items[items.length - 1];
            var active = document.activeElement;
            if (event.shiftKey) {
                if (active === first || !overlay.contains(active)) {
                    event.preventDefault();
                    last.focus();
                }
            } else if (active === last || !overlay.contains(active)) {
                event.preventDefault();
                first.focus();
            }
        }
    }

    function el(tag, className, text) {
        var node = document.createElement(tag);
        if (className) node.className = className;
        if (text) node.textContent = text;
        return node;
    }

    function open() {
        if (document.getElementById(OVERLAY_ID)) return;

        if (!document.getElementById(STYLE_ID)) {
            var style = document.createElement('style');
            style.id = STYLE_ID;
            style.textContent = css();
            document.head.appendChild(style);
        }

        var overlay = document.createElement('div');
        overlay.id = OVERLAY_ID;
        overlay.setAttribute('role', 'dialog');
        overlay.setAttribute('aria-modal', 'true');
        overlay.setAttribute('aria-label', 'Extra Games');
        overlay.dataset.testid = 'kiepie-extra-games-window';

        var card = el('div', 'keg-card');
        var head = el('div', 'keg-head');
        var titles = document.createElement('div');
        titles.appendChild(el('h2', '', 'Extra Games'));
        titles.appendChild(
            el('p', 'keg-sub', 'More free games from Teacher Evan. Each opens in a new tab.')
        );
        var closeBtn = el('button', 'keg-close', '✕');
        closeBtn.type = 'button';
        closeBtn.setAttribute('aria-label', 'Close Extra Games');
        closeBtn.addEventListener('click', close);
        head.appendChild(titles);
        head.appendChild(closeBtn);

        var grid = el('div', 'keg-grid');
        GAMES.forEach(function (game) {
            var link = document.createElement('a');
            link.className = 'keg-game';
            link.href = game.url;
            link.target = '_blank';
            link.rel = 'noopener noreferrer';
            link.style.setProperty('--keg-accent', game.accent);
            link.setAttribute('aria-label', game.name + ' — opens in a new tab');
            link.appendChild(el('span', 'keg-name', game.name));
            link.appendChild(el('span', 'keg-tag', game.tagline));
            var arrow = el('span', 'keg-arrow', '↗');
            arrow.setAttribute('aria-hidden', 'true');
            link.appendChild(arrow);
            grid.appendChild(link);
        });

        var foot = el('div', 'keg-foot');
        var support = document.createElement('a');
        support.className = 'keg-support';
        support.href = SUPPORT_HUB;
        support.textContent = '❤️ Support the developer';
        support.setAttribute('rel', 'noopener');
        foot.appendChild(support);
        foot.appendChild(el('p', 'keg-note', 'Voluntary tips only — no unlocks, no perks.'));

        card.appendChild(head);
        card.appendChild(grid);
        card.appendChild(foot);
        overlay.appendChild(card);
        overlay.addEventListener('click', function (event) {
            if (event.target === overlay) close();
        });

        lastFocus = document.activeElement;
        document.body.appendChild(overlay);
        document.addEventListener('keydown', onKey, true);
        closeBtn.focus();
    }

    // 1. Anchor clicks (what MainMenu.gd does for the web build).
    var anchorProto = window.HTMLAnchorElement && window.HTMLAnchorElement.prototype;
    if (anchorProto && typeof anchorProto.click === 'function') {
        var originalClick = anchorProto.click;
        anchorProto.click = function () {
            if (isExtraGamesHref(this.href) || isExtraGamesHref(this.getAttribute('href'))) {
                open();
                return;
            }
            return originalClick.apply(this, arguments);
        };
    }

    // 2. window.open fallback, in case the menu path changes.
    if (typeof window.open === 'function') {
        var originalOpen = window.open;
        window.open = function (url) {
            if (isExtraGamesHref(url)) {
                open();
                return null;
            }
            return originalOpen.apply(window, arguments);
        };
    }

    window.KiepieExtraGames = {
        open: open,
        close: close,
        games: GAMES.map(function (g) {
            return g.name;
        }),
    };
})();
