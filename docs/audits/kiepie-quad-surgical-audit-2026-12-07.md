# Kiepie Quad — 10-Lens Surgical Audit & Remediation Report (2026-12-07)

**Target:** `/home/leandi-duplessis/github/3D builds/kiepie-quad/kiepie-quad-web`  
**Base Commit:** `380ebc3a5200f364b91e4fb7ef5a4bb561085bb3` (`main`)  
**Scope:** 100% coverage across `godot/src/`, `godot/tools/`, `api/`, `pay/`, `src/*.py`, `index.html`, `index.service.worker.js`, `export_presets.cfg`, `vercel.json`, `.vercelignore` (386 scanned files, 59,955 effective LOC; `tree_integrity_sha256`: `3de09056026a1dbfb4143eb0c8b0aae0d09980732c62b1fc28d1ee01854f86f7`).

## Deterministic Health Score

| Metric | Baseline (`380ebc3`) | Post-Remediation |
| :--- | :--- | :--- |
| Effective LOC | 59,955 | 59,955 |
| P0 / P1 / P2 / P3 | 2 / 11 / 4 / 2 | 0 / 0 / 1 / 1 |
| `D_raw` | 138 | 4 |
| `S_health` | **67 / 100 (CRITICAL)** | **84 / 100 (MODERATE)** |

## Findings & Verified Fixes

| ID | Severity | Area | Root Cause | Remediation & Verification |
| :--- | :--- | :--- | :--- | :--- |
| AUD-P0-01 | P0 | Paywall (`MainMenu.gd:L444-L457`) | `_pay_poll_tick()` checked `_pay_cfg.is_empty()` before reading `window.__kiepiePayResult`, making `_pay_handle_result()` unreachable dead code; `window.__kiepieSessionRefs` threw `SyntaxError` on `JSON.parse(object)`; `kiepie_pending_payment` was wiped before GDScript read/saved it; `Promise.all` failed config on verify 5xx. | Replaced with explicit `PayState` FSM (`IDLE`/`IN_FLIGHT`/`DONE`), object-safe `__kiepieSessionRefs`, decoupled config/verify `Promise.all`, and GDScript-only `localStorage` cleanup after `_pay_save_state()`. Verified in `verify_payment_pricing.gd`. |
| AUD-P0-02 | P0 | Purchases (`Settings.gd:L441-L448`) | `reset_defaults()` wiped `data = {}`, destroying `purchases/refs` paid unlocks. | Snapshot and restore `data["purchases"]` across `reset_defaults()`. Locked in `verify_settings.gd` and `verify_payment_pricing.gd`. |
| AUD-P1-01 | P1 | Paywall (`MainMenu.gd`) | Grandfather race during 1.5 s boot delay; missing `?p=` checkout param; `U+2764` heart tofu glyph; no `[LOCKED]` dropdown badges. | Snapshotted `_initial_saved_vehicle` in `_ready()`, started fetch immediately, re-validated selection post-config, passed `?p=<pid>`, removed `U+2764`, added ASCII `[LOCKED]` badges. |
| AUD-P1-02 | P1 | Menu (`build_menus.gd`) | `PayStatus`, `BtnSupport`, `BtnDonate` defaulted `visible = true`; `MainMenu` lacked `BottomPad`. | Defaulted `visible = false`, added `BottomPad` (52 px) to `ScrollBox`, added `_btn_support`/`_btn_donate` to responsive height loop. |
| AUD-P1-03 | P1 | Checkout UI (`pay/*.html`) | WCAG AA contrast fail (`#69718a` = 4.03:1), `<44px` touch targets (`.currow button` 34px, `#email` 39px), missing radiogroup Arrow keys, `callback.html` hid `#act` on error/no-ref. | Raised secondary text to `#9aa3b5`, set `min-height:44px` + `:focus-visible` + `prefers-reduced-motion` + `forced-colors`, added Arrow key radiogroup cycling, exposed `#act`/`#retry` on all `callback.html` outcomes. |
| AUD-P1-04 | P1 | DeathRace (`build_deathrace.gd`) | Coplanar `Ground` & `HorizonSkirt` both at `y = 0.000` (full-map z-fighting); `LoopApron` at `y = 0.030` above `TrackRibbon` `0.025`. | Lowered `HorizonSkirt.position.y` to `-0.22` and `LoopApron0/1` to `y = 0.005`. Locked in `verify_audit_regressions.gd`. |
| AUD-P1-05 | P1 | HUD (`MatchHud.gd`) | Off-center `Announce`, uncentered `HitMarker` pivot, narrow `Scoreboard` overlapping `MenuBtn`/`SpeedLabel`, collapsed `FpsTip` missing reduced-motion guard, unwrapped `RespawnOverlay`/`WinnerLabel`. | Full-width `Announce` + centered pivot, `HitMarker.pivot_offset = (15,15)`, narrow `Scoreboard.offset_top = 110`, full-width `FpsTip` chip with `_reduced_motion()` guard, wrapped/scaled overlays. |
| AUD-P1-06 | P1 | TestRide HUD (`Hud.gd`, `build_testride.gd`) | `WeaponLabel` overlapped `ReloadBar` vertically and right buttons horizontally on 390 px viewports. | Moved `ReloadBar` to `top_y + 138.0`, clamped narrow `WeaponLabel` width/font, compacted landscape right-column buttons. |
| AUD-P1-07 | P1 | TestRide Cones (`build_testride.gd`) | All 28 cones spawned at `y = 0.35` (floating 35 cm) and slalom cones collided with `Cone0..3` names. | Seated cones at `y = 0.0` and named slalom cones `ConeSlalom0..3`. |
| AUD-P1-08 | P1 | Flipped Pads (`TouchControls.gd`) | Flipped desktop left-side `AnalogDrive` sat at `bottom = -14`, overlapping Web shell hint strip. | Raised flipped desktop `dpad_pad` bottom to `-56.0`. |
| AUD-P1-09 | P1 | Respawn (`DestructibleObstacle.gd`) | `intersect_shape(1 | 2)` hit `Ground` on layer 1 infinitely, blocking all obstacle respawns; `wait_time` stayed `2.0` s; `_debris_timers` leaked refs. | Defer only on `"bike"` or `"hazard"` hits, reset `wait_time = RESPAWN_TIME`, prune debris group on timeout. |
| AUD-P1-10 | P1 | WebGL2 Lights (`SoundWaveProjectile.gd`, `HornBoltProjectile.gd`) | Per-bolt `OmniLight3D` on rapid-fire primaries evicted heavy strike lights within WebGL2's 8-light budget. | Removed per-bolt `OmniLight3D`, matching `Projectile.gd` / `BananaProjectile.gd`. |
| AUD-P1-11 | P1 | Arena HUD (`build_arena.gd`) | `SpeedLabel` lacked text outline. | Applied `_outlined(speed_lbl, ..., 20, 6)`. |
| AUD-P1-12 | P1 | Offline Play (`SideCannons.gd`, `ArenaNet.gd`, `patch_web_sw.py`, `export_presets.cfg`) | User-requested offline install + internet-free tracks/weapons: `SideCannons.fire()` awaited `Match.issue_shot()` even in `practice_mode`; SW only precached `CACHED_FILES` (excluding `index.pck`) without `ignoreSearch`; Arena lacked offline solo entry. | Local `"offline-shot-*"` token for `practice_mode`, `ArenaNet.solo_offline` + `BtnSoloArena`, `BtnInstall` + `window.__kiepiePwa`, SW `FULL_CACHE` precache + `ignoreSearch` + `WARM_OFFLINE`, enriched `index.manifest.json`. |
| AUD-P2-01 | P2 | API Input (`api/_lib/http.js`) | `readJsonBody()` accepted JSON arrays (`[...]`) as objects. | Normalized `Array.isArray(...)` to `{}` in both stream and pre-parsed paths; tested in `api/tests/paystack.test.mjs`. |
| AUD-P2-02 | P2 | Audio (`EvanVisual.gd:L180`) | `Sfx.play("pop", 1.45, 0.42)` swapped `volume_db` and `pitch`. | Fixed to `sfx.call("play", "pop", -4.0, 1.45)`. |

## Remaining Accepted / External Items

- **Residual P2 (External CI Lock):** GitHub Actions (`gates.yml`) fails at job start due to account billing lock (`TS-001`). Local `run_gates.sh` (35/35 gates + GdUnit4 + `paystack.test.mjs` + `check_web_hygiene.py`) and live Vercel verification remain the active gate authority.
- **Residual P3 (Asset Budget / Blender `/tmp/`):** `tex_*.import` keeps `mipmaps/generate=false` intentionally because `index.pck` sits at ~4.86 MiB / 5.00 MiB budget; Blender build scripts (`src/*.py`) are offline developer tools only.
