# Surgical Audit Report: Kiepie Quad (kiepie-quad-web)

**Audit date:** 2026-12-04
**Base commit:** `933fb48` ("Kiepie Quad: web export refresh 2026-12-03T04:42:37Z")
**Tree integrity:** `tree_integrity_sha256` identical pre/post — **VERIFIED ZERO MUTATION**

## Audit metadata

| Item | Specification |
| --- | --- |
| Audited scope | First-party source (`godot/src/`, `api/`, `pay/`, `src/`, `godot/tools/`, `godot/tests/`, `index.html`, `index.service.worker.js`, `vercel.json`, `.github/workflows/gates.yml`): 100 impl/build files, 34 test/gate files, 39,057 first-party effective LOC + 439 HTML lines (39,496 effective LOC). Full-repo scan incl. vendored `godot/addons/` + generated `index.js`: 385 files, 59,744 effective LOC. |
| Tech stack | Godot 4.3 (GDScript, WebGL2 `gl_compatibility`, WASM), Node.js Vercel Serverless Functions (`api/`), vanilla HTML/JS (`index.html`, `pay/`), Blender 5.x Python (`src/`), Bash/Python CI gates. |
| Dirty worktree at audit | `M .gitignore`, `M api/paystack/config.js`, `M vercel.json`, `?? api/paystack/webhook.js` — unchanged by the audit. |
| Deterministic health score | **68 / 100** (`D_raw = 169`, `P_test = 5.25`, `M_kill = 65.0%`). Full-tree with vendored addons: 73 / 100. |
| Vibe-debt risk | **CRITICAL** (`N_P0 = 5 >= 2`). |

## 1. Executive architecture & vibe-debt triage

The core Godot 4.3 physics, combat, vehicle-registry and Talo multiplayer subsystems
(`KiepieBike.gd`, `CombatController.gd`, `TaloBackend.gd`, `RaceTracker.gd`, `LoopZone.gd`)
are unusually well-hardened from prior remediation waves. The December 1–3 surface —
the Paystack monetization/unlock stack (`MainMenu.gd`, `api/*`, `pay/*`, uncommitted
`vercel.json`/`webhook.js`), the `flip_controls` touch layout, `max_fps = 0`, and
`DestructibleObstacle` respawn — bypassed runtime verification and introduced 5 P0
blockers and 7 P1 defects.

Every leg of the Paystack unlock flow was broken end-to-end: an uncommitted CSP bricks
Godot WASM/inline scripts/Talo sockets, `pay/start.html` sets product selection from
`undefined`, Vercel's pre-parsed `req.body` hangs `readJsonBody()` to a 504,
`api/paystack/webhook.js` throws on module load, and `MainMenu._pay_poll_tick()` has an
early return that makes its result reader unreachable dead code while permanently
wiping the player's localStorage receipt. The 34-gate suite stayed green only because
`verify_payment_pricing.gd` performs source-text string greps rather than executing
Node/DOM/Godot behavior.

| Severity | Count | Deduction | Primary domain |
| --- | --- | --- | --- |
| P0 — Critical (crash / data loss / security / outage) | 5 | -18 ea | CSP bricking Godot/WASM + Talo; unreachable paywall poll wiping receipts + 201x API spam; `it.id === undefined` checkout dead button; webhook CJS/ESM crash + HMAC RangeError + phantom /tmp; `readJsonBody` 504 hang |
| P1 — High (frame budget / race / logic / security) | 7 | -8 ea | `flip_controls` broken across 5 paths; `max_fps=0` never uncaps; IP spoofing + unbounded buckets OOM + Host injection + missing kill-switch; SW intercepting `/pay/*`; obstacle debris leak + overlap respawn; HornBeam double-hit; config.js leaking webhook URL |
| P2 — Medium | 6 | -3 ea | MatchHud FPS tip dead + overlap + reduced-motion; hygiene duplicate-rule overwrite + blind to CSP/Node; pck 4.86/5.00 MiB + tracked `.prune/suggestions.json`; god-file concentration; `_build_flames` rename + 60 Hz mobile query; missing `?p=` + unvalidated donation href |
| P3 — Low | 5 | -1 ea | FollowCam unclamped shake decay; unversioned socket `"v"` bypass; unclamped OptionButton index; dead imports/handlers + stale docs; ArenaNet per-shot roster sort |

### High-risk file telemetry hotspots

| File | Effective LOC | Branch density / hot markers | Silent catches | Signature |
| --- | --- | --- | --- | --- |
| `src/build_intro_splash.py` | 2,357 | 0.03 / 5 | 0 | Monolithic Blender timeline |
| `godot/tools/build_deathrace.gd` | 1,549 | 0.01 / 0 | 0 | Monolithic track + obstacle generator |
| `godot/src/net/TaloBackend.gd` | 1,011 | 0.06 / 1 | 0 | God netcode adapter (`_on_socket_message` = 192 LOC) |
| `godot/src/ui/MatchHud.gd` | 789 | 0.04 / 0 | 2 | God HUD + dead/unbounded FPS tip |
| `godot/src/game/SideCannons.gd` | 725 | 0.09 / 1 | 0 | Multi-vehicle weapon multiplexer (`fire()` = 219 LOC) |
| `godot/src/KiepieBike.gd` | 688 | 0.08 / 0 | 0 | Physics + VFX + model swap + 60 Hz settings |
| `godot/src/TouchControls.gd` | 639 | 0.05 / 1 | 0 | Duplicated L/R pad logic; flip double-negation |
| `godot/src/game/ArenaNet.gd` | 436 | 0.17 / 0 | 1 | Highest branch density; per-shot roster sort |
| `godot/src/ui/MainMenu.gd` | 427 | 0.07 / 2 | 2 | Unreachable paywall reader + receipt deletion |
| `api/paystack/webhook.js` | 67 | 0.12 / 0 | 0 | Unloadable ESM/CJS hybrid + crashy HMAC + phantom /tmp |

## 2. Ten-principal-engineer deep audit (findings)

### Lens 1 — Systems architect

- **[P1-1] `TouchControls.gd` `flip_controls` broken across 5 interlocking paths** — `godot/src/TouchControls.gd:88-117, 153-160, 218-301, 765-789`. `_ready()` double-negates `_flip` so `AnalogSteer.gd` / `AnalogDrive.gd` land in swapped pads; `_relayout()` places the D-pad in the left capsule and the steering bar in the right square; `_on_pointer_down/move/up` and `_sync_*` read opposite dictionaries; live flips never swap scripts or clear pads. Trigger: enable Settings → Controls → Flip Controls; dragging clamps against the opposite screen edge and knob updates silently fail. Fix: two semantic role references (`_steer_pad` always `AnalogSteer.gd`, `_dpad_pad` always `AnalogDrive.gd`); `_flip` affects only `_relayout()` anchors; delete duplicated knob helpers.
- **[P1-2] `Settings.gd video/max_fps = 0` ("Unlimited") never uncaps** — `godot/src/core/Settings.gd:285-306`. `if fps > 0: Engine.max_fps = fps` skips the `0` uncapped sentinel. Trigger: 30 FPS → Unlimited or Reset Defaults leaves the game capped until restart. Fix: unconditional `Engine.max_fps = maxi(0, fps)`.
- **[P1-6] `HornBeam.gd` double-hits the local victim** — `godot/src/game/HornBeam.gd:330-360`, `godot/src/game/ArenaNet.gd:408-409`. `_apply_hit(collider, point, true)` calls `on_hit → take_damage(90.0)` then `take_lethal_hit(100)`; destructibles get `take_damage(90)` then `smash()`. Trigger: remote Lea beam on a 100 HP local player produces two `_commit_hit()` sequences, two hurt broadcasts, double SFX/shake. Fix: one damage sequence on direct lethal hits; preserve shooter hitmarkers and the `_beam_hits` callback used by `verify_lea_unicorn_weapons.gd`.
- **[P2-4] God-file concentration** — `TaloBackend.gd` (1,011 LOC), `DevilHandStrike.gd` (815), `MatchHud.gd` (789), `UnicornBoom.gd` (776), `SideCannons.gd` (725; `fire()` 219), `KiepieBike.gd` (688), `TouchControls.gd` (639). Copy-paste drift caused P1-1 and P0-2. Fix: extract a `PaywallBridge.gd`, collapse TouchControls duplicate helpers, split `TaloBackend._on_socket_message` into per-message handlers.

### Lens 2 — Frame budget & performance

- **[P2-3] `index.pck` headroom nearly exhausted** — 5,093,792 bytes (4.86 / 5.00 MiB), 149 KB before `deploy_web.sh:84` aborts. `.prune/suggestions.json` (1,786 lines) was accidentally committed in `2675e18`. Fix: untrack `.prune/`, add to `.gitignore`, audit largest GLBs or document the budget.
- **[P2-5] `KiepieBike._physics_process()` polls `Settings._is_mobile_web()` at 60 Hz; `_build_flames()` node rename** — `godot/src/KiepieBike.gd:125-129, 472-474`, `Settings.gd:83-91`. `quality_multiplier()` hits `DisplayServer.get_name()`, `OS.has_feature()` x4 and touchscreen query each tick; `queue_free()` without `remove_child()` renames the replacement `ExhaustFlames` node. Fix: cache `_mobile_web_cached` in `Settings._ready()`; `remove_child(_flames)` before `queue_free()`.
- **[P3-5] `ArenaNet._spawn_remote_shot()` re-sorts roster and re-hashes FNV-1a per shot** — `godot/src/game/ArenaNet.gd:385-393`, up to ~190 array sorts/s in an 8-player firefight. Fix: read `sender.get("_assigned_vehicle")` when valid.

### Lens 3 — Mathematical, physics & algorithmic

- **[P1-5] `DestructibleObstacle.gd` unsafe respawn overlap + unbounded debris** — `godot/src/DestructibleObstacle.gd:164-200, 222-238`. After 60 s collision is re-enabled without checking for an occupying bike (penetration impulse / sky-launch); debris chunks never expire (unlike `DestructibleBuilding.gd:226-237`'s 9 s WeakRef batch). Fix: overlap check + 2 s deferral; mirror the 9 s cleanup timer.

### Lens 4 — Concurrency, async & determinism

- **[P0-2] `MainMenu._pay_poll_tick()` unreachable result reader: permanent receipt loss + 201x API spam** — `godot/src/ui/MainMenu.gd:403-476`. `_pay_cfg` is empty until L466 but L450-453 returns early, so L454-476 are unreachable. Poll 1 deletes `kiepie_pending_payment` even on a transient 502; poll 2 resets `__kiepiePayResult` and re-fetches `/config` every 1.5 s for 5 minutes; `JSON.parse()` on an object throws a swallowed SyntaxError each call. Fix: explicit FSM (`IDLE → IN_FLIGHT → DONE / RETRY_BACKOFF`), fire start once, poll result on later ticks, remove localStorage only after GDScript persists the grant.
- **[P0-5] `api/lib/http.js` `readJsonBody()` stream hang (504)** — `api/lib/http.js:30-54`. Vercel pre-parses `req.body` before legacy `(req,res)` handlers; unconditional `req.on('data')` never fires `end`. Fix: inspect `req.body` first, stream only when undefined and `!req.readableEnded`, with a `settled` guard.
- **[P1-4] Service worker intercepts `/pay/*` and serves cached `index.html` on a 2.5 s timeout** — `godot/tools/patch_web_sw.py:188-218`, `index.service.worker.js:120-150`. `/pay/callback.html?reference=...` matches `isNavigate` and can time out into the game shell, dropping the callback. Fix: bypass `/api/` and `/pay/` at the top of the fetch handler; add a `test_patch_web_sw.py` case.

### Lens 5 — Memory & resource lifecycle

- **[P1-3] `api/lib/http.js` unbounded `buckets` Map leak** — `api/lib/http.js:65-83`. The `buckets.size > 4096` sweep deletes only empty arrays, but every slot immediately pushes a timestamp, so idle keys are never evicted. Fix: prune expired timestamps, then evict oldest entries to 2048.

### Lens 6 — Security & trust boundary

- **[P0-1] Uncommitted `vercel.json` CSP bricks Godot Web, WASM, pay pages and Talo** — `vercel.json:14-19`. The second `/(.*)` rule omits `'unsafe-inline'` (3 inline scripts + pay pages), `'wasm-unsafe-eval'`, and `api.trytalo.com` / `wss://api.trytalo.com`; `check_web_hygiene.py` fails 5 checks. Fix: a single Godot/Talo-compatible CSP (see blueprint R4).
- **[P0-4] `api/paystack/webhook.js` unloadable crash + unsafe HMAC + wrong path + phantom revocation** — `api/paystack/webhook.js:1-88`. Mixes `require`/`module.exports` with `export`; exports an object rather than a Vercel handler; `timingSafeEqual(Buffer.from(signature,'hex'))` throws `RangeError` on malformed input; reads `body.reference` instead of `body.data.reference`; no event filter; appends to ephemeral `/tmp/kiepie_webhook_refunds.log`. Fix: rebuild as a valid CommonJS Vercel handler with length-checked HMAC, event allowlist and honest log-only behavior (O8 deferred).
- **[P1-3] IP spoofing, Host-header `callback_url` injection, missing kill-switch** — `api/lib/http.js:56-60`, `api/lib/pricing.js:75-82`, `api/paystack/initialize.js:19-23`. `x-forwarded-for[0]` is spoofable; `siteOrigin()` falls back to `x-forwarded-host`; `initialize.js` omits `PAYWALL_ENABLED === '0'`. Fix: authoritative IP headers, `KIEPIE_SITE_ORIGIN`/allowlist, kill-switch.
- **[P1-7] `config.js` leaks `KIEPIE_WEBHOOK_URL`** — `api/paystack/config.js:35`. Remove the uncommitted line.
- **[P2-6] `pay/start.html` unvalidated donation hrefs; `MainMenu` drops `?p=`** — validate `^https://` and forward `?p=<pid>` from `_pay_open_checkout(pid)`.

### Lens 7 — Reliability & fault tolerance

- **[P2-2] `check_web_hygiene.py` overwrites duplicate `/(.*)` rules and is blind to CSP / Node** — `godot/tools/check_web_hygiene.py:69-97`. `root_rule_headers = rmap` overwrites prior rules; no CSP compatibility assertions; no Node module-load check. Fix: merge matching rules, assert CSP directives, assert every `api/paystack/*.js` loads and exports a function.

### Lens 8 — Type systems, schema & contracts

- **[P0-3] `pay/start.html` product selection broken (`it.id === undefined`)** — `pay/start.html:57-80`. `config.js` returns `{label, vehicle, prices}` with no `.id`; `heart(it)` ignores the second `id` argument, so `sel` becomes `undefined` and the pay button silently no-ops. Fix: `function heart(it, id)` and use `id` at L59/L61/L72; add `role="radiogroup"`.
- **[P3-2] `TaloBackend.gd` allows unversioned socket envelopes** — `godot/src/net/TaloBackend.gd:999-1000`. `if msg.has("v") and ... != PROTOCOL_VERSION` skips enforcement when `"v"` is absent. Fix: require `str(msg.get("v","")) == PROTOCOL_VERSION`.
- **[P3-3] `SettingsMenu.gd` unclamped OptionButton indexing** — `godot/src/ui/SettingsMenu.gd:58, 187`. Guard `i < 0 or i >= values.size()`.

### Lens 9 — Platform, viewport & portability

- **[P2-1] `MatchHud._maybe_show_fps_tip()` dead on normal match entry, layout overlap and reduced-motion violation** — `godot/src/ui/MatchHud.gd:22, 425-452, 613`. Only called from `_on_match_started()`, which fired in `LobbyMenu.gd:385-398` before this scene loaded; instance flag repeats every match; tip at `offset_bottom=-48` overlaps `_speed_label` (`-54..-20`); `create_tween()` ignores reduced motion. Fix: `static var`, call from `_ready()` when playing, anchor `-124..-74`, static timer under reduced motion.

### Lens 10 — Cognitive load & AI maintainability

- **[P3-4] Dead boilerplate and stale docs** — `api/paystack/initialize.js:3-4` dead `setImmediate`; `CombatController.gd:266-272` no-op handler; gate count 33 vs 34; `index.pck` note 4.5–4.7 MiB vs 4.86; no AGENTS.md coverage of `api/`, `pay/`, `flip_controls`, `max_fps`. Fix: remove dead code and sync all docs in the remediation commits.

## 3. Test-suite comparison & mutation truth table

- Test-to-code file ratio: **34 / 100 (0.34)**.
- Estimated mutation kill score: **65.0%** (1,029 assertions across 34 gate files; 13 mock-using; 8 unpaired payment/HTML modules).

| Module | Critical functions | Paired test | Pathologies detected | Mutants killed | Missing assertions |
| --- | --- | --- | --- | --- | --- |
| TaloBackend/TaloProtocol | socket dispatch, kill registration | verify_talo_backend, audit_regressions | None (high signal) | 4/4 | Unversioned `"v"` omission |
| KiepieBike/VehicleHandling | `_integrate_forces`, `reset_bike`, dodge | truth, controls, dodge, rollover, stability | None (high signal) | 4/4 | Runtime `ExhaustFlames` rename |
| CombatController/CombatAoe | `take_damage`, `take_lethal_hit`, blasts | combat, kill_flow, practice | None (high signal) | 4/4 | HornBeam single-hit count |
| RaceTracker/LoopZone | finish line, centripetal adhesion | verify_deathrace | None (high signal) | 4/4 | None major |
| Settings | `effective_max_fps`, resolution scale | verify_settings | Happy-path tunnel vision | 2/4 | `30 → 0` uncapping |
| TouchControls | `_ready`, `_relayout`, pointer handlers | verify_touch, touch_multitouch | Happy-path tunnel vision | 3/4 | `flip_controls = true`, live toggle |
| DestructibleObstacle | `smash`, respawn timeout | verify_vfx, verify_deathrace | Time-window myopia | 2/4 | Debris expiry at 9 s; overlap respawn |
| HornBeam | `_start_beam`, `_apply_hit` | verify_lea_unicorn_weapons | Mock-mirror (`on_hit` stub) | 3/4 | Real CombatController single hit |
| MainMenu (paywall) | `_pay_poll_tick`, unlock, grandfather | verify_payment_pricing (**grep only**) | Weak existence / string-grep theater | 0/4 | Polling FSM, receipt preservation |
| api/* + pay/*.html | `readJsonBody`, `rateLimit`, `clientIp`, `siteOrigin`, `heart()` | verify_payment_pricing (**grep only**) | Weak existence / string-grep theater | 0/4 | Node runtime tests + DOM product selection |

**Why the gates missed the P0/P1 defects:** `verify_payment_pricing.gd` only runs
`.contains(...)` over source text and never executes Node.js, JS DOM or
`MainMenu._pay_poll_tick()`. `verify_settings.gd` only calls
`apply_mobile_fps_cap()` (which writes 50 directly). `verify_touch.gd` never
instantiates `TouchControls` with `flip_controls = true`. `test_patch_web_sw.py`
checks patch markers, not SW fetch behavior. `verify_vfx.gd` never steps past
debris lifetime or respawns onto an occupied bike. `verify_lea_unicorn_weapons.gd`
wires `on_hit` to a dummy array appender rather than a real `CombatController`.

### Minimal viable test harness (MVTH)

1. **Tier 1 — `api/tests/paystack.test.mjs` (`node --test`, zero deps, registered in `run_gates.sh` + CI):** module load/export shapes; `readJsonBody` raw stream / pre-parsed `req.body` / too-large / bad JSON / empty; limiter sweep with 5,000 IPs; authoritative `clientIp`; `siteOrigin` spoof rejection; `PAYWALL_ENABLED=0` 503; config webhook leak; DOM stub clicking product cards asserting `sel === 'lea' / 'bigben'`.
2. **Tier 2 — GDScript regressions:** behavioral `verify_payment_pricing.gd` FSM (502 keeps receipt, ok grants unlock); `verify_settings.gd` 30 → 0; `verify_touch.gd` flipped pads + live toggle; `verify_vfx.gd` occupied respawn + debris timer; `verify_lea_unicorn_weapons.gd` real CombatController single hit.
3. **Tier 3 — Web hygiene & SW:** SW bypasses `/api/` and `/pay/`; duplicate `/(.*)` merged; CSP allows inline/WASM/Talo; Node module load check.

## 4. Surgical refactoring blueprints (zero-mutation drafts)

- **R1 — `MainMenu.gd` paywall FSM:** `enum PayState { IDLE, IN_FLIGHT, DONE }`; fire start once in IDLE; read `__kiepiePayResult` on later ticks; persist grant via `_pay_save_state()` before removing `kiepie_pending_payment`; on transient failure keep receipt and back off; remove premature deletion in `_pay_install_js()`; return `pendingInvalid`; pass `__kiepieSessionRefs` as an object.
- **R2 — `api/lib/http.js` Vercel-safe reader:** `req.body` Buffer/string/object branches with size checks and `BAD_JSON`/`TOO_LARGE` codes; stream fallback with `settled` guard; authoritative `clientIp`; bounded `buckets` sweep with oldest-entry eviction.
- **R3 — `TouchControls.gd` role-owned pads:** `_analog_pad` always `AnalogSteer`, `_drive_pad` always `AnalogDrive`; `_flip` only in `_relayout()`; delete duplicated knob helpers and all other `_flip` branches (~120 LOC removed).
- **R4 — `pay/start.html` + `vercel.json`:** `heart(it, id)` with `id` at L59/L61/L72; `role="radiogroup"`; `isHttpsUrl()` donation validation; single `/(.*)` rule with Godot/Talo-compatible CSP.

## 5. Phased execution roadmap

**Phase 1 — Containment & safety lock (P0 + MVTH):** consolidate `vercel.json` CSP; remove config.js webhook leak; rebuild webhook.js as CJS; rewrite `http.js`; harden `pricing.js`/`initialize.js`; fix `pay/start.html`; fix `MainMenu.gd` FSM + `?p=`; add Node suite; strengthen hygiene + behavioral payment gate.

**Phase 2 — Gameplay, controls, SW & physics hardening (P1):** TouchControls role-owned pads + tests; `Engine.max_fps = maxi(0, fps)` + 30→0 test; SW `/api/`/`/pay/` bypass + test; obstacle debris timer + overlap deferral + tests; HornBeam single-hit + real CombatController assertion.

**Phase 3 — Structural de-vibing & docs sync (P2/P3):** MatchHud FPS tip; cache `_mobile_web_cached`; `remove_child(_flames)`; clamped FollowCam dt; strict `"v"` enforcement; clamped OptionButton; cached peer vehicle; untrack `.prune/`; remove dead code; sync AGENTS.md, README.md, docs and gate count; full gate run + dry-run deploy.

### Verification gate criteria (post-remediation)

- `bash godot/tools/run_gates.sh` → all gates PASS (including Node payment suite, web_hygiene, scene_sync, touch_multitouch, GdUnit4).
- `node --test api/tests/paystack.test.mjs` → 0 failures.
- `python3 -B godot/tools/check_web_hygiene.py` → `web_hygiene OK`.
- `bash godot/tools/deploy_web.sh` dry run → `index.pck <= 5.0 MiB`; SW bypasses `/api/` and `/pay/`.

## 6. Decisions confirmed (2026-12-04)

1. **Save artifacts:** this report and `kiepie-quad-surgical-audit-2026-12-04.sarif` are written to `docs/audits/`.
2. **`api/paystack/webhook.js`:** **rebuild** as a valid CommonJS Vercel handler with raw-body HMAC-SHA512 verification and honest log-only semantics (no phantom cross-Lambda revocation).
3. **Execution scope:** **all three phases** (P0 + P1 + P2/P3) in one orchestrated pass with verification at the end.
