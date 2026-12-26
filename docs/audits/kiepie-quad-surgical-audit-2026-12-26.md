# Kiepie Quad — Dashboard Plastic Surgery & Audit (2026-12-26)

**Target:** `/home/leandi-duplessis/github/3D builds/kiepie-quad/kiepie-quad-web`
**Base commit:** `84d787c` (origin/main at start)
**Scope:** MainMenu dashboard (`godot/tools/build_menus.gd`, `godot/src/ui/MainMenu.gd`,
`godot/scenes/MainMenu.tscn`), the gates that lock it, and the web bundle re-export.
**Run:** branch `feat/dashboard-plastic-surgery` → merged to `main`.

## Investigation — why "over bloated"

The live `MainMenu` dashboard was one scroll column built by `_build_main()` in
`godot/tools/build_menus.gd`:

- 20 direct children in `Card/VBox` and up to **17 interactive controls** stacked
  at 52 px each: mode pills (2), ride select, 3D preview toggle, pay status,
  Support, Donate, Install, Practice, Solo Arena, Create Lobby, Join Auto,
  room-code field + JOIN, Settings, Extra Games.
- At a 390×844 phone viewport the card **spilled past the fold**: the screenshot
  ended mid-`SETTINGS` row, with `EXTRA GAMES` and the footer scrolled off
  screen. Nothing on the screen told the player what was primary.
- The 3D Garage (`ShowcaseCard`) was already a proper parent window/page, but
  every other secondary feature (options, support, install, extras, online
  entry points) had no home of its own.

## Surgery — slim dashboard + parent windows

1. **Slim dashboard `Card/VBox`** (10 direct children):
   - `HeaderRow` → `Title` + `BtnMenu` ("MENU", opens the MenuWindow).
   - `Subtitle`, `Status`, `BtnRetry`, `Sep`.
   - `ModeRow` → `BtnModeBattleRoyale` / `BtnModeDeathRace`.
   - `VehicleRow` → `RideLabel` / `VehicleSelect`.
   - `BtnPreviewToggle` ("3D GARAGE · PREVIEW" — the existing `ShowcaseCard` garage window).
   - `PlayRow` (BoxContainer) → `BtnPractice` + `BtnPlayOnline` (opens the PlayWindow);
     stacks vertically at ≤ 480 px wide, side-by-side otherwise.
   - `Footer` control legend.
2. **`WindowLayer` overlay parent windows** (`WindowLayer` → `Scrim` + `WindowScroll`
   → `WindowPad` → `WindowStack` → `PlayWindow` / `MenuWindow`, hidden on boot):
   - **PlayWindow** — `BtnSoloArena`, `BtnCreate`, `BtnJoinAuto`, `JoinRow`
     (`CodeField` + `BtnJoinCode`), `PlayModeHint` that follows the selected mode
     (also honours `BtnSoloArena` hidden in Death Race, as before).
   - **MenuWindow** — `BtnSettings`, `BtnExtraGames`, `BtnInstall`,
     `SupportHeader` / `PayStatus` / `BtnSupport` / `BtnDonate` (support rows stay
     hidden until `/api/paystack/config` enables them — unchanged fail-open rule).
   - Internal scroll handles landscape phones (844×390); window width is capped at
     600 px on wide viewports (matches the dashboard column); both are
     FOCUS_ALL + focus stylebox, backdrop scrim swallows clicks so the dashboard
     behind cannot be triggered while a window is open.
3. **Interaction contract** (`MainMenu.gd`):
   - `open_play_window()` / `open_menu_window()` close the other window and the
     garage, arm the mobile back handler, reset the window scroll, focus the
     window CLOSE button; `close_*` restores focus to its launcher.
   - `_on_back_requested()` (browser/hardware Back) and `Esc` close the open
     window (Play → Menu → Garage priority); `_sync_back_group()` arms
     `back_handler` whenever any overlay (garage, play, menu) is open.
   - Removing the 3D preview no longer drops the back handler if a parent window
     is still open (single source of truth `_sync_window_state()`).

## Findings

### P2 — Dashboard card overloaded / scrolled past the fold (FIXED, this commit)

- 20 children / 17 controls in one column; primary actions buried below paywall,
  install and support rows; 390×844 screenshot ends mid-`SETTINGS`.
- Fixed by the slim card + window layer above; `verify_dashboard.gd` now fails if
  any secondary control leaks back onto `Card/VBox` ("leaked=0" guard).

### P2 — Secondary features had no parent surface (FIXED, this commit)

- Online entry points, settings, extras, install and supporter unlocks all
  competed with Play on the dashboard. They now live in `PlayWindow` and
  `MenuWindow`; the mode hint inside PlayWindow follows the game mode.

### P3 — Back handler was tied to the 3D garage only (FIXED, this commit)

- `open_vehicle_preview()` added the node to `back_handler`; nothing else did, and
  closing the preview removed the group unconditionally. Now `_sync_back_group()`
  derives membership from `_preview_open or _play_open or _menu_open`.

### P3 — Mobile landscape windows could overflow (FIXED, this commit)

- New windows use `WindowScroll` (vertical scroll, horizontal disabled) and
  compact margins/44 px targets from `_apply_responsive_layout`; verified at
  844×390 and 667×375.

### Accepted / out of scope

- Focus trap: the parent windows are non-modal overlays over a still-visible
  dashboard; Tab can still reach dimmed card controls. Keyboard users land on
  the window CLOSE button and Esc closes — a strict trap is deferred until a
  modal dialog primitive exists (same call as the 2026-12-25 Extra Games trap
  note, which is web-shell only).
- Support rows remain conditional on the live paywall config (fail-open).
- `web-assets/kiepie-extra-games.js` (the web-shell Extra Games dialog) is
  unchanged: `BtnExtraGames` still opens the same URL and is intercepted by the
  shell.

## Verification

- `bash godot/tools/run_gates.sh` → **36/36 gates green** (scene rebuilt from
  `build_menus.gd`; `scene_sync` compares the committed `MainMenu.tscn` to the
  builder).
- `verify_dashboard.gd` → `DASHBOARD VERIFY: 0 failure(s)` with new assertions:
  windows boot hidden, zero secondary controls on the card, MENU/PLAY launchers
  open/swap/close, back closes MENU, mode hint follows mode, PlayWindow 245 px /
  MenuWindow 265 px minimum width (≤ 366), FOCUS_ALL + focus stylebox on every
  new control.
- `verify_accessibility.gd`, `verify_payment_pricing.gd`,
  `verify_audit_regressions.gd`, `verify_deathrace.gd`, GdUnit4
  `test_main_menu_attaches_mobile_text_input` → updated to the new node paths and
  green.
- Browser check of the exported bundle (local `python3 -m http.server` on the
  `web/` staging dir, Chromium):
  - 390×844 — dashboard fits on one screen (card ~484 px tall, no scroll);
    MENU window and PLAY window open/close; scrim dims the card.
  - 844×390 — dashboard and both windows fit; garage still opens via
    `3D GARAGE · PREVIEW`.
  - 1280×720 — card 560 px column; MENU/PLAY windows capped at 600 px centred.
  - Browser Back (`history.back()`) closes the open MENU window and returns to
    the dashboard; `Esc` closes the open window once the canvas has focus.
- Export: `python3 godot/tools/inject_talo_key.py` + `godot-4.3 --export-release
  "Web"` → `index.pck` 5,197,808 B (4.96 MiB, under the 5.0 MiB budget),
  `patch_web_sw.py` + `patch_web_html.py` applied, live alias verified by
  `deploy_web.sh --apply`.

## Commits from this pass

- `feat(dashboard): plastic surgery — slim card + PLAY/MENU parent windows`
  (builder, scene, MainMenu.gd, gates, GdUnit path update)
- follow-up: window width cap (600 px) + docs/audit sync
- web bundle refresh committed by `deploy_web.sh --apply`
