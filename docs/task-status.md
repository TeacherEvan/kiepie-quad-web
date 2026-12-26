# Task Status — Kiepie Quad

Concrete done-vs-pending ledger. Companion to [project-plan.md](project-plan.md);
navigation in [index.md](index.md). Statuses are evidence-backed: commit hashes,
gate names, or live checks — not assumptions.

**Last verified:** 2026-12-26 — Vehicle entitlement fix: legacy profiles inherit all supporter rides (including EvanSkeleton), boot-time grandfather race removed, paid entitlements mirrored to `localStorage` + Paystack receipt restore it; `run_gates.sh` 36/36 green, `node --test` 24/24, `web_hygiene OK`.

## 2026-12-26 — EvanSkeleton paylock inconsistency + durable vehicle entitlements

- **Root cause (`why only Evan locked`):** the paywall launched with only Lea + Big-Ben (`eba9d49`), so pre-paywall profiles could hold `grandfathered` refs for those products; EvanSkeleton only became a paid product on 2026-12-24 (`01acf7e`). The old `_grandfather()` ran at boot and granted only the single saved ride — so a profile with Lea/Big-Ben grandfathered kept them but got Evan locked. The same boot-time grant could also be farmed: selecting a locked ride during a config-outage/fail-open session saved `gameplay/vehicle`, and the next boot permanently grandfathered it for free.
- **Fix — one-time legacy migration (`godot/src/core/Settings.gd`, `MainMenu.gd`):** schema bumped `VERSION 2 → 3`; existing pre-v3 configs get `purchases/legacy_rides = true` once and `_pay_load_state()` converts that into `grandfathered` refs for **all** supporter products (Lea, Big-Ben, Evan). Fresh v3 installs start with zero legacy claim and **all three** rides locked. Boot-time `_grandfather()` is deleted (free-unlock race closed); saved locked rides still revert to `auto` when config arrives.
- **Fix — upgrades never lose purchases (`MainMenu.gd`, `pay/restore.html`, `api/paystack/restore.js`):** `purchases/refs` is now merged from both Godot Settings (IDBFS) and a browser `localStorage["kiepie_purchases_v1"]` mirror, written on every unlock; `Settings.reset_defaults()` keeps them. For a wiped browser/new device, `pay/start.html → Restore a purchase` posts the Paystack receipt reference to `POST /api/paystack/restore`, which re-verifies status + exact amount + currency via the shared `assertPayMatches()` and re-grants locally.
- **Tests:** `verify_settings.gd` covers v1→v3 and v2→v3 migrations (preferences/purchases preserved, fresh install has no legacy claim); `verify_payment_pricing.gd` covers fresh-profile all-locked, legacy-profile all-unlocked (Evan included), boot-time exploit closed, pending receipt persistence, reset retention, mirror/restore source checks; `api/tests/paystack.test.mjs` adds restore runtime + page tests (24/24).
- **Evidence:** `bash godot/tools/run_gates.sh --no-build` → **36/36 green**; `node --test api/tests/paystack.test.mjs` → **24/24**; `python3 -B godot/tools/check_web_hygiene.py` → `web_hygiene OK`.

## 2026-12-26 — Dashboard plastic surgery: slim card + PLAY/MENU parent windows

- **Investigation:** `MainMenu` `Card/VBox` carried 20 direct children / up to 17 stacked interactive controls (mode pills, ride, 3D preview, PayStatus, Support, Donate, Install, Practice, Solo Arena, Create Lobby, Join Auto, room code + JOIN, Settings, Extra Games) — at 390×844 the column spilled past the fold (screenshot ended mid-`SETTINGS`).
- **Slim dashboard (`godot/tools/build_menus.gd`, `godot/scenes/MainMenu.tscn`, `godot/src/ui/MainMenu.gd`):** Card keeps only `HeaderRow` (`Title` + `BtnMenu`), `Subtitle`, `Status`/`BtnRetry`, `ModeRow`, `VehicleRow` + `BtnPreviewToggle` ("3D GARAGE · PREVIEW"), `PlayRow` (`BtnPractice` + `BtnPlayOnline`, stacked at ≤480 px) and the footer legend. `WindowLayer` (scrim + internal scroll, hidden on boot) parents the secondary features: **PlayWindow** = Solo Arena / Create Lobby / Join Auto / JoinRow + mode hint; **MenuWindow** = Settings / Extra Games / Install / SupportHeader + PayStatus + Support + Donate. Window width caps at 600 px on wide viewports; compact margins/44 px targets at ≤480 px height.
- **Behaviour:** `open_play_window()`/`open_menu_window()` close the other window + garage, arm the back handler and focus the window CLOSE button; `_on_back_requested()` and `Esc` close Play → Menu → Garage; `_sync_back_group()` derives `back_handler` membership from `_preview_open or _play_open or _menu_open`.
- **Gates updated:** `verify_dashboard.gd` adds the window contract (boot-hidden windows, `leaked=0` secondary controls on the card, launcher open/swap/close, back closes MENU, PlayModeHint follows mode, 390 px fit for both windows, FOCUS_ALL + focus stylebox on all new controls); `verify_accessibility.gd`, `verify_deathrace.gd`, `verify_payment_pricing.gd`, `verify_audit_regressions.gd` and GdUnit4 `test_main_menu_attaches_mobile_text_input` follow the moved nodes. `build_menus.gd::_verify()` node list updated. `build_menus.gd` remains the scene source of truth (no hand edits).
- **Browser evidence (exported bundle, Chromium):** 390×844 dashboard fits on one screen (card ≈ 484 px, no scroll); PlayWindow/MenuWindow open + close; 844×390 landscape and 1280×720 desktop verified (window capped at 600 px centred); garage opens; browser Back closes the open MENU window; `Esc` closes after canvas focus.
- **Evidence:** `run_gates.sh` **36/36 green**; exported `index.pck` 5,197,808 B (4.96 MiB < 5.0 MiB); `deploy_web.sh --apply` live md5 match; report `docs/audits/kiepie-quad-surgical-audit-2026-12-26.md`.

## 2026-12-26 — Plastic Surgery pass v2: Lea Unicorn wing rigging, vertex-color PBR, decal MASK & weapon VFX

- **Pre-op defects diagnosed:** `PrimaryRoot_*` feathers at the shoulder were bound to `PrimaryFan2` (detaching into mid-air during `UnicornBoom_Flight`); rest-pose wing arm left a background tunnel gap; `EyeGlint` overlapped `Pupil` forming an hourglass artifact; `MuzzleVelvetTip` read as an oval marshmallow; `PearlCoat` was flat uniform RGB; `Lea_Unicorn.glb` shipped **72 unbatched draw calls** across 13 materials with `doubleSided: true` on 12 opaque materials; Blender 5.3 ignored `blend_method = "CLIP"` on `LeaBrandMat` (emitting `alphaMode: "BLEND"` with `textures: 2`) and `assets/decal_lea_brand.png` had a pinhole inside `'a'`; `HornBeam.gd` used a chunky `BoxMesh`.
- **Visual overhaul landed (`src/gen_decal_lea.py`, `src/build_lea_unicorn.py`, `LeaVisual.gd`, `HornBeam.gd`, `HornBoltProjectile.gd`, `UnicornBoom.gd`, `renders/vehicle-showcase/lea-unicorn.jpg`):**
  - Fixed `'a'` pinhole and enriched gradient/swoosh/sparkles in `assets/decal_lea_brand.png`.
  - Replaced mis-rigged `PrimaryRoot_*` with `WingScapula.{side}` shoulder mantle + seamless 4-row angelic feather fan (`WingCoverts`, `SecondaryFan`, `PrimaryFan2`, `PrimaryFan1`); tucked upper leg blends and crest mane roots; sculpted 11-station muzzle with integrated blush fade and jewel sapphire eyes.
  - Added linear `FLOAT_COLOR` `POINT` (`COLOR_0`) painterly shading across `PearlCoat`, `FeatherIridescent`, `HairIridescent`, `HornGold`, and `EyeSapphire`; batched non-landmark skinned meshes by material alone (**72 → 22 meshes**, **10 materials**, **1 texture**); enabled `use_backface_culling = True` (`doubleSided: false`); fixed Blender 5.3 `alphaMode: "MASK"` (`alphaCutoff: 0.45`) via `ShaderNodeMath(GREATER_THAN)`.
  - Upgraded `LeaVisual.gd` (live `HornTip` emissive pulse + gallop starlight hoof sparks), `HornBeam.gd` (Z-aligned cylindrical plasma lance + `BeamAura` + `ChargeRingInner` + `ChargeOrb` + endpoint flash), `HornBoltProjectile.gd` (prismatic 3-ring shimmer), and `UnicornBoom.gd` (`FlightAura` dive halo).
- **Evidence:** `QA_debrief_lea.json` **APPROVED** (`5,215` verts, `9,858` tris `< 10,000`, `0` non-manifold edges, `minZ = 0.000`, `payload_sha256: 4e17bc5cb86f29fe1e3376b4fd911f29987f67de5e5672bcbdd13dbb63902e8b`), `Lea_Unicorn.glb` = `602,012` B (plain non-Draco), `preflight_gltf_budget.py` v2.2.0 `100/100` (`--allow-uncompressed-geometry --allow-uncompressed-textures`) / `90/100` default, `preflight_visual_lint.py` `100/100` on all 4 Lea scripts, `run_gates.sh` **36/36 green**, `PlasticSurgery` v2.2.0 (`9346eee`).

## 2026-12-25 — Surgical audit: red gate, stale bundle, paywall handshake budget

- **P1 gate hit:** `verify_payment_pricing.gd:63` still asserted the pre-evan callback grammar `kp-(lea|bigben)-(ZAR|USD)` after `01acf7e` changed `pay/callback.html` to `kp-(lea|bigben|evan)-(ZAR|USD)` → `payment_pricing` gate failed (`PAYMENT PRICING: 1 failure(s)`, 35/36) and `deploy_web.sh` aborts on a red gate. Fixed in `6e4eae6`.
- **P1 stale bundle:** `index.pck` (exported 2026-12-08, `df7dcb9`) predated `"EvanSkeleton": "evan"` in `MainMenu.PRODUCT_BY_VEHICLE` (`01acf7e`, 2026-12-24) — the live game treated EvanSkeleton as free while `/api/paystack/config` sells `evan` (R200 / $10). Fixed by the gated `deploy_web.sh --apply` export → `642307b`.
- **P2 paywall budget:** `_process()` polls at `0.25 s` while `PayState.IN_FLIGHT`, so the `_pay_polls > 200` cap expired after ~50 s (not the documented 5 min); a slow config/verify handshake left `_pay_cfg` empty and the paywall fail-open. Replaced with wall-clock `PAY_WAIT_BUDGET_S := 300.0` + gate assertion → `172fc62`; bundle refresh `6c64606`.
- **P2 drift:** uncommitted `vercel.json` CSP widening (unused Paystack origins, `no-store` for `/pay/start.html`) reverted — the redirect-only flow needs none of it.
- **P3 focus trap:** `web-assets/kiepie-extra-games.js` dialog was `aria-modal` without a focus trap (Tab escaped the overlay) → Tab/Shift+Tab trap added in this commit.
- **P3 deploy cleanup:** first export's `cleanup()` left the injected Talo key in git-ignored `settings.cfg` (`mv: cannot stat` on the backup) → cleanup is now idempotent, settings reset to the offline-safe default.
- **Evidence:** `run_gates.sh --no-build` 36/36 green; `node --test api/tests/paystack.test.mjs` 20/20; `check_web_hygiene.py OK`; live `index.pck` md5 == repo; report `docs/audits/kiepie-quad-surgical-audit-2026-12-25.md`.

## 2026-12-05 — Gate-suite recovery after the payment CJS conversion

- **Root causes:** a bulk protocol-version edit replaced 24 wire payloads with `{"v": "3"}` in `verify_talo_backend.gd` (parse error at L138), `verify_audit_regressions.gd` and `verify_multiplayer.gd`; `verify_payment_pricing.gd` still read `api/lib/pricing.js` after the `.cjs` rename; the new flip assertions exposed that `TouchControls.gd` swapped pad *scripts* (writing drive-only properties onto `AnalogSteer.gd` → `float(null)`); `verify_lea_unicorn_weapons.gd::_on_beam_hit` still had 3 args after `HornBeam.gd` added the `is_direct` flag.
- **Fix:** restored every envelope with its original `k`/`p` payload plus `"v": "3"`; made `flip_controls` anchor-only (semantic pads keep `AnalogSteer.gd`/`AnalogDrive.gd`, pointer maps never swap, duplicated knob helpers deleted — 60 LOC removed); updated the CJS path; updated the beam callback and added an exact-one-direct-hit assertion.
- **Evidence:** `bash godot/tools/run_gates.sh --no-build` → `GATE SUITE: PASS — all 35 gates green`; `node --test api/tests/paystack.test.mjs` → 14/14; `python3 -B godot/tools/check_web_hygiene.py` → `web_hygiene OK`.

## 2026-12-03 — Paystack Supporter Unlocks + Donations (merged locally, push pending auth)

- **Essay:** operator brief 2026-12-03 — unlock Lea Unicorn at $1/R20, BIG-BEN (AstonMartin) at $50/R1000, PayPal/Wise donation rails, "all proceeds fund development" note. Verified repo had **zero** payment code beforehand.
- **Backend (`api/lib/pricing.js`, `api/lib/http.js`, `api/paystack/{config,initialize,verify}.js`):** single price/product/reference source of truth; client never sends an amount; one shared status+amount+currency assertion; hosted-checkout redirect (Stripe-card safety: no card fields anywhere); 4 KB body caps; in-memory rate limits; zero npm deps; no CORS headers (same-origin only); webhook + refund ledger deferred (no server storage on static host) — manual refund runbook in `docs/plans/paystack-unlock-plan.md`.
- **Pay pages (`pay/start.html`, `pay/callback.html`):** server-priced UI, currency toggle ZAR/USD, optional receipt email, reference scrubbed from address bar (`history.replaceState`), grant handoff via `localStorage["kiepie_pending_payment"]`.
- **Game (`MainMenu.gd`, `build_menus.gd`):** web-only paywall bridge (`window.__kiepiePay*` idiom), locked-vehicle interception with revert-to-saved, SUPPORT/DONATE rows + `PayStatus` label, **grandfathering** — saved paid-vehicle rides stay free (no retraction), fail-open on missing config (no dead buy buttons).
- **Gates:** new `verify_payment_pricing.gd` (price table, product→vehicle map, reference grammar, proceeds note, no hardcoded amounts in game code) registered in `run_gates.sh` → suite **33→34**; `check_web_hygiene.py` deploy allowlist extended to `api/` + `pay/`; mutation test (price flip) fails the gate as designed.
- **Evidence:** full suite **34/34 green** on commit `eba9d49`; merged to `main` as `cae3762` locally.
- **Env:** `.vercelignore` ships `api/**` + `pay/**`; `vercel.json` adds `no-store` for `/api/(.*)` + `/pay/callback.html`. `PAYSTACK_SECRET_KEY` + PayPal donation URL scoped for `kiepie-quad-web` — **blocked on explicit operator consent** (credential-copy gate).
- **Push status:** `git push origin main` pending `gh auth login` device flow (tokens expired on both accounts) — merge is local, working tree clean.

## 2026-11-26 — Mobile 60fps Sky-Only / 0 km/h Disappearing-Visuals Fix

- **Mobile WebGL2 FBO / HDR / 60fps Lock (`godot/src/core/Settings.gd`, `godot/project.godot`):**
  - Added `_is_mobile_web()` (`web_android`/`web_ios` — `OS.has_feature("mobile")` is false on Godot 4.3 Web) and enforced `effective_resolution_scale() == 1.0`, `effective_glow() == false`, `vp.msaa_3d = MSAA_DISABLED`, `vp.use_hdr_2d = false`, `Engine.max_fps = 60`, finite DPR clamping, and viewport-resize re-apply across all quality presets so sub-1.0 3D FBOs or `RGBA16F` glow FBOs cannot drop 3D meshes to sky-only on mobile WebGL2.
  - Set `physics/common/max_physics_steps_per_frame = 4`, `msaa_3d = 0`, and `rendering_method.mobile = "gl_compatibility"` in `godot/project.godot`.
- **Scene-Aware Horizontal OOB, Spawn Validation & Loop/Respawn/Camera Recovery (`KiepieBike.gd`, `RaceTracker.gd`, `LoopZone.gd`, `CombatController.gd`, `FollowCam.gd`):**
  - Derived scene-aware `_bound_x/_bound_z` from `Ground` collider (`135×115` DeathRace, `60×60` Arena, `210×210` TestRide) with tighter vertical bounds `[-10, 38]`, strict `set_spawn()` / `_safe_spawn()` + upright `_safe_upright_spawn()` in `RaceTracker.gd`, post-integration finite/velocity clamping, and orthonormalized wheel roll.
  - Pruned distant/hidden bikes in `LoopZone.gd`, cleared loop/dodge/turbo state on `_die()` and unfroze before `reset_bike()` in `CombatController._respawn()`, and added `_ensure_camera_healthy()` + `_target_pose_ok()` recovery in `FollowCam.gd`.
- **Gates:** Added section 8 regression suite (9 mobile-60fps/OOB/LoopZone/FollowCam/Aston CP 2/4 checks) in `godot/tools/verify_deathrace.gd`; `run_gates.sh` **33/33 green**.

## 2026-11-26 — Lea Unicorn AAA Sculpted Equine Rebuild, Closed Default Wings & Supernova `UnicornBoom` Landing

- **AAA Sculpted Equine Anatomy & Wings (`src/build_lea_unicorn.py`, `src/gen_decal_lea.py`):**
  - Rebuilt parametric equine loft with athletic muscular chest/brisket, prominent withers, saddle dip, rounded croup, arched Andalusian neck, flush blended upper shoulders/haunches (zero flat peg-leg caps), recessed sapphire eyes, continuous 3-flute helically-spiralled golden horn tapering to glowing `HornTip`, flowing S-curved mane/tail locks, and crisp unobstructed `"Lea"` brand (`assets/decal_lea_brand.png`) on the `-X` right butt cheek.
  - Rest pose, `Idle_Breathe`, `Locomotion_Gallop`, and `Action_WingSpread` keep the plush covert-mantled wings strictly CLOSED (`|WingHand.L.tail.x| = 0.24 < 0.55`) cleanly above `LeaBrand`; `UnicornBoom_Flight` unfurls a soaring 33-feather layered rainbow angelic wing fan (`|x| = 1.207 m`, `z = 2.181 m`).
  - **QA & Telemetry:** `QA_debrief_lea.json` **APPROVED** (`payload_sha256: 174be5bc49ea973bbadc3a3b74331b244803d230475a6a3a53bafb25c935cf37`) — `4,725` verts, `5,180` Blender faces, **`8,914` tris** (`< 10,000`), `non_manifold_edges = 0`, `minZ = 0.000`, bbox `[0.626, 2.750, 2.026] m`, `52` bones, `4` NLA clips, `15/15` landmarks, plain non-Draco GLB = **545 KB** (`godot/assets/Lea_Unicorn.glb`).
- **Closed-Wing Runtime, Horn Alignment & Supernova Landing Bang (`LeaVisual.gd`, `UnicornBoom.gd`, `HornBeam.gd`, `HornBoltProjectile.gd`):**
  - `LeaVisual.gd` locks closed wings across idle/gallop/reverse/turbo/normal jumps/`HornBeam` charge (`is_wings_open()`), fixes sequential cooldown stacking, adds snappy `trigger_boom()` unfurl + `on_boom_land()` fold/squash/hoof dust ring for local & remote bikes, and fixes `get_horn_world_pos()` (`y = 1.91 m`).
  - `UnicornBoom.gd` adds takeoff burst, `APEX_HEIGHT = 8.5 m` diving arc with `RainbowTrail`/`StarlightWake`, multi-part ground telegraph, and supernova touchdown (`BoomShockwaveDome`, `BoomRainbowShell`, 20 m `BoomSkyPillar` + `BoomSkyPillarCore`, `BoomCoreFlash`, 3 staggered Mach ground rings, `BoomImpactLight`, scorch crater, layered audio, shake, hitstop, radial debris impulse, `reduced_motion()`/`quality_multiplier()` guards).
  - `HornBeam.gd` adds incandescent `BeamCore`, muzzle flare burst, dynamic light decay, and laser fire SFX; `HornBoltProjectile.gd` unifies `VFX.impact`.
- **Gates & Visual Proof:** Strengthened `verify_lea_unicorn.gd` (`77` checks) and `verify_lea_unicorn_weapons.gd` (`51` checks); verified Blender 6-angle renders + real Godot 4.3 xvfb grounded/flight/supernova captures; full `run_gates.sh` **33/33 green**.

## 2026-11-26 — Swarm Surgical Audit Remediation

Source report: [audits/kiepie-quad-surgical-audit-2026-11-25-swarm.md](audits/kiepie-quad-surgical-audit-2026-11-25-swarm.md) + [SARIF](audits/kiepie-quad-surgical-audit-2026-11-25-swarm.sarif) (89/100 LOW; 0 P0 / 0 P1 / 7 P2 / 22 P3).

| ID | Finding (severity) | Disposition | Evidence |
| --- | --- | --- | --- |
| P2-A1 | `TaloBackend._host_lost_emitted` never cleared on reconnect re-sync | **Fixed** — `_load_state()` clears latch when host is in `_roster` and heartbeat is fresh | `TaloBackend.gd`, `verify_talo_backend.gd` |
| P2-A2 | Win-transition FSM & leader tie-break duplicated across 3 modules | **Fixed** — extracted `TaloProtocol.evaluate_outcome()` and `TaloProtocol.pick_leader()` | `TaloProtocol.gd`, `TaloBackend.gd`, `MockBackend.gd`, `MatchState.gd`, `verify_talo_backend.gd` |
| P2-C1 | `BoomerangGuitar` 3-ray sweep breaks on first hit instead of nearest | **Fixed** — evaluates all 3 offsets and picks minimum `distance_squared_to(from)` | `BoomerangGuitar.gd` |
| P2-C2 | `HazardPit._tick_accum = 0.0` discards overshoot | **Fixed** — bounded `while` subtraction with `clampf(delta, 0.0, 0.1)` | `HazardPit.gd`, `verify_deathrace.gd` |
| P2-C3 | `RaceTracker._finishing_lap` latch held across unbounded `await`s | **Fixed** — added `LAP_RPC_TIMEOUT_S` (5.0 s) watchdog + `_lap_rpc_gen` generation guard | `RaceTracker.gd`, `verify_deathrace.gd` |
| P2-D2 | `TaloBackend._try_join()` TOCTOU over-capacity join | **Fixed** — post-join revalidation of `protocol_ok`, `waiting` status, `member_count`, and roster cap | `TaloBackend.gd` |
| P2-E1 | `PROTOCOL_VERSION` unchecked on reconnect & socket messages | **Fixed** — reconnect `protocol_ok(ch)` check + `"v"` stamped in `_send()` and checked in `_on_socket_message()` | `TaloBackend.gd`, `verify_talo_backend.gd` |
| P3-NEW | `HornBeam` `ChargeSparks` emitted along local `+Z` (backward) | **Fixed** — changed `pm.direction` to `Vector3(0, 0, -1)` | `HornBeam.gd`, `verify_lea_unicorn_weapons.gd` |
| P3-A4 | Duplicated `SHOT_SPEED`, `STALE_LOBBY_S`, `MIN_LAP_SECONDS` | **Fixed** — `ArenaNet` uses `SIDE_CANNONS.SHOT_SPEED`; `TaloBackend`/`MockBackend` share `TaloProtocol` constants | `ArenaNet.gd`, `TaloProtocol.gd`, `TaloBackend.gd`, `MockBackend.gd` |

## 2026-11-25 — Lea Unicorn sleek anatomical rebuild, bold `"Lea"` brand & real aerial `UnicornBoom` flight

- **Sleek Anatomical Rebuild (`src/build_lea_unicorn.py`, `src/gen_decal_lea.py`):**
  - Replaced stacked sphere body/head/leg blobs with continuous watertight anatomical lofts (`EquineBody`, `EquineHead`, `LegChain_FL/FR/RL/RR`), sweeping airfoil feather blades, and lush flowing mane/tail (`5,630` tris, `65` draw calls, `0` non-manifold edges, `minZ = 0.0000`, QA **APPROVED**, glTF budget `90/100`).
  - Upgraded `assets/decal_lea_brand.png` (`780 pt` calligraphic `"Lea"`, thick `#250732` royal-plum outline, gold → rose-magenta → royal-violet gradient) and enlarged `LeaBrand` across the sleek right (`-X`) croup/butt cheek.
- **Real Aerial `UnicornBoom` Flight (`UnicornBoom.gd`, `LeaVisual.gd`, `CombatAoe.gd`):**
  - `UnicornBoom` now physically carries the player's `VehicleBody3D` along a `8.0 m` soaring arc (NaN-safe freeze/unfreeze + collision toggle), pitches `+Z` nose-forward along the flight tangent with looping `UnicornBoom_Flight` wingbeats, lands upright right at `target_pos`, pops `100` damage numbers + `hit_confirmed` in `CombatAoe.apply_lethal_blast()`, and kills/damages targets in the `7.5 m` landing zone.
- **Gates & Live Deploy:** Added `VehicleBody3D` flight-carry & target-damage assertions to `verify_lea_unicorn_weapons.gd`; `run_gates.sh` **33/33 green**; deployed via `deploy_web.sh --apply`.

## 2026-11-25 — Plastic Surgery pass: Evan red guitar + torn `"Ewaldt"` cape & Lea Unicorn polish + `"Lea"` right butt cheek brand

- **Decal Generators (image textures only, never 3D text geometry):**
  - `src/gen_decal_evan_cape.py` -> `assets/decal_evan_cape.png` (`512x768`, 4× supersampled): dark obsidian-charcoal weathered cloth with crimson scorched hem and sharp evil gothic/heavy-metal `"Ewaldt"` lettering + forked blade swoosh.
  - `src/gen_decal_lea.py` -> `assets/decal_lea_brand.png` (`512x512`, 4× supersampled, alpha-clipped): calligraphic `"Lea"` brand mark in sunlit-gold -> rose-pink gradient with royal-plum outline, golden swoosh, and 4-point sparkle stars.
- **Evan the Skeleton (`src/build_evan_skeleton.py`, `BoomerangGuitar.gd`, `SideCannons.gd`, `ArenaNet.gd`):**
  - Swapped `GuitarHotPink` -> gloss clearcoated crimson-red `GuitarRed` (`GuitarBody` + `GuitarHeadstock`) and updated `BoomerangGuitar.gd` + remote shot colors to `GUITAR_RED`.
  - Added `EvanCape` (closed watertight manifold solid, `0` non-manifold edges, jagged torn hem `>= 0.35 m` above floor, `CapeEwaldt` + `CapeInner` materials, `CapeClasp_L/R`, smooth multi-bone weights across `UpperChest`/`Chest`/`Spine`/`Hips` keeping `BONE_COUNT = 52`), `EyeEmber_L/R`, and clearcoat/roughness polish. `EvanCape` stays out of `guitar_set` so throwing the boomerang keeps the cape visible.
  - QA reviewer **APPROVED** (`4,821` verts / `8,710` faces / `0` non-manifold / `minZ = 0.0000`); glTF budget `90/100` (`77` draws).
- **Lea Unicorn (`src/build_lea_unicorn.py`):**
  - Added `LeaBrand` (closed watertight manifold curved patch on the right `-X, +Y` butt cheek of `HaunchMass`, `0` non-manifold edges, `LeaBrandMat` alpha-clipped), pearlescent clearcoat (`PearlCoat` `Coat Weight = 0.45`), fuller limbs + `FetlockTuft_*`, `HornCollar`, `WingBridge_L/R`, and removed the duplicate `LANDMARKS` append loop.
  - QA reviewer **APPROVED** (`4,413` verts / `8,150` faces / `0` non-manifold / `minZ = 0.0000`); glTF budget `90/100` (`93` draws).
- **Gates & Local Web Bundle:** Updated `verify_evan.gd` (`GuitarRed` + `EvanCape` visibility on throw) and `verify_lea_unicorn.gd` (`LeaBrand` on right cheek). Full `run_gates.sh` **33/33 green**; local `index.*` refreshed (`index.pck = 4,933,440` bytes / ~4.70 MiB, `web_hygiene OK`). **Committed locally only (no push / no Vercel deploy).**

## 2026-11-25 — Full-Codebase Surgical Audit Remediation

Source report: [audits/kiepie-quad-surgical-audit-2026-11-25.md](audits/kiepie-quad-surgical-audit-2026-11-25.md) + [SARIF](audits/kiepie-quad-surgical-audit-2026-11-25.sarif) (88/100 LOW; 0 P0 / 1 P1 / 8 P2 / 13 P3).

| ID | Finding (severity) | Disposition | Evidence |
| --- | --- | --- | --- |
| P1-1 | `HornBeam.gd` backwards `PlasmaBeam` & `_charge.position.z` offset | **Fixed** (`_beam.position` in `e4ca9e2`; `_charge_ring.position.z = -0.55` in this commit) | `HornBeam.gd`, `verify_lea_unicorn_weapons.gd` |
| P2-1 | `CombatAoe.apply_lethal_blast()` unreachable `hit_any_enemy` | **Fixed** — evaluated before fail-closed `continue` | `CombatAoe.gd`, `verify_evan_weapons.gd` |
| P2-2 | `DevilHandStrike.setup()` missing `is_finite` / `queue_free()` | **Fixed** | `DevilHandStrike.gd`, `verify_evan_weapons.gd` |
| P2-3 | `RocketProjectile` / `MeteorStrike` `setup()` missing `is_finite` & radius clamp | **Fixed** | `RocketProjectile.gd`, `MeteorStrike.gd`, `verify_combat.gd` |
| P2-4 | `SideCannons.fire()` post-`await` stale shot on respawn | **Fixed** (`_fire_gen` counter) | `SideCannons.gd`, `verify_combat.gd` |
| P2-5 | `.github/workflows/gates.yml` missing `permissions: contents: read` | **Fixed** | `.github/workflows/gates.yml` |
| P2-6 | `index.pck` 4.5 MiB cap headroom exhausted | **Fixed** — raised cap to `5.0 MiB` (`5242880`) | `deploy_web.sh`, `AGENTS.md`, `project-plan.md` |
| P2-7 | Older Blender builders omit `save_version = 0` | **Fixed** | `build_pogo_nardus.py`, `build_aston_martin.py`, `build_quad.py`, `repair_and_verify.py` |
| P2-8 | God-file concentration (`>500` LOC across 5 scripts) | **Deferred** — architectural split deferred to dedicated refactor to avoid destabilizing release | — |
| P3-1..6, P3-8..13 | `apply_blast` synthetic contract kept; `JSON.parse_string`; channel switch/handoff drain; `ArenaNet` disconnect / `MatchState` uid; `HornBeam` `_finish()`; remote speed clamp & phase wrap; `VehicleRegistry.ALL_IDS`; `VfxHeavy` quality light guard; `section == "*"` reset; `run_gates.sh` / `check_web_hygiene.py` / `fsync` / `root.free()` | **Fixed** (`apply_blast` keeps synthetic `dummy_enemy` contract) | `TaloProtocol.gd`, `TaloBackend.gd`, `ArenaNet.gd`, `MatchState.gd`, `PogoVisual.gd`, `EvanVisual.gd`, `LeaVisual.gd`, `DestructibleBuilding.gd`, `VehicleRegistry.gd`, `MainMenu.gd`, `KiepieBike.gd`, `VfxHeavy.gd`, `MatchHud.gd`, `TouchControls.gd`, `Settings.gd`, `run_gates.sh`, `check_web_hygiene.py`, `build_*.gd` |
| P3-7 | Dual hit channels (`hit.emit` + `on_hit.call`) | **Deferred** — signal rename deferred to avoid breaking external listeners | — |

## 2026-11-25 — LEA UNICORN (fifth playable vehicle + bespoke arsenal)

Plan: [docs/plans/lea-unicorn-plan.md](plans/lea-unicorn-plan.md). Sources: five references in
`docs/plans/Designs/Lea unicorn/`. Additive work only; the in-flight Evan files present at task
start were left intact except where a new menu option forced a one-line expectation update in
`verify_evan.gd` (still uncommitted with the Evan work) and `SideCannons.gd` (committed together
with Evan's boomerang refinements because the hunks are interleaved).

- **Model:** `src/build_lea_unicorn.py` rebuilds `Lea_Unicorn.blend`, `godot/assets/Lea_Unicorn.glb`, `Lea_Unicorn.stl`, `lea_spatial_manifest.json` and 4 QA renders. Stylized brief (no vanishing-point metrology). 52-joint winged-equine rig, *4* baked clips, plain non-Draco GLB, `minZ = 0.000`, 4,932 faces, 0 non-manifold edges. QA reviewer **APPROVED**; glTF budget preflight 95/100 (the uncompressed-geometry advisory remains the accepted Godot 4.3 constraint).
- **Integration:** preference-only `VehicleRegistry.VEHICLE_LEA` (NOT in the FNV pool — all three hash fixtures unchanged), MainMenu option 6, persisted + lobby-synced, runtime local/remote swap, `LeaVisual.gd` driver (gallop/reverse/charge/boom), bounded remote-speed estimator. Remote reconstruction mirrors all three weapons; wire kinds stay `primary`/`rocket`/`meteor`, `PROTOCOL_VERSION = 3`.
- **Weapons:** `HornBoltProjectile.gd` (0.16 s / 0.08 s rapid gold sparks), `HornBeam.gd` (0.55 s charge vortex → 0.35 s straight plasma beam, lethal direct hit through victim authority, per-victim sub-tokens), `UnicornBoom.gd` (wing-spread + 2 s arcing flight → 7.5 m instant-kill zone via `apply_lethal_blast()`).
- **Gates:** `verify_lea_unicorn.gd` + `verify_lea_unicorn_weapons.gd` added to `run_gates.sh` (**31 → 33**). Beam gate proves charge→beam transition, line hit and fail-closed NaN rejection; boom gate proves the resolver kills at exactly 7.5 m, spares 7.51 m and never mutates a remote proxy. `verify_aston.gd` and `verify_evan.gd` option-count expectations updated for 6 options.
- **Web:** root `index.*` refreshed locally (pck **4,686,096 bytes** after the Plastic Surgery pass, ~4.47 MiB, only ~32 KB under the 4.5 MiB guard); `web_hygiene OK`. **No push / no Vercel deploy** — a push to `main` auto-deploys and was not requested.

### Plastic Surgery skin pass (same day, visual only)
- **Alignment:** Hybrid / Private non-commercial / All audiences — all proven from `README.md` and `AGENTS.md`, so no clarification halt.
- **Pre-op:** `preflight_visual_lint.py` reports 0 HIGH findings in any Lea file (the 32 workspace findings are the pre-existing shipped-shell `#canvas:focus`, gdUnit report CSS and generic `.lerp` patterns); `preflight_gltf_budget.py` 95/100 with only the accepted Godot 4.3 no-Draco advisory; QA reviewer **APPROVED**.
- **Skin changes:** `src/build_lea_unicorn.py` shifts `PearlCoat` from warm `#f1efea` to the reference's iridescent cool `#dee6f7` (roughness 0.42 → 0.38), `CoatShadow` to lavender-blue `#adb4d6`, and raises mane emission .04/.035 → .05/.045. All 52 joints, 4 clips, 14 landmark names, `HornGlow` emissive material, gold horn/hooves, sapphire eyes, pink→cyan wings and `minZ = 0.000` are unchanged; manifest palette swatch synced. Model rebuilt, QA still **APPROVED** (4,572 verts / 4,932 faces / 0 non-manifold), budget still 95/100.
- **Ability defect fixed:** `HornBeam.gd` drew its additive glow **backwards** — `Basis.looking_at` aims local −Z at the firing ray, so the beam box centred at `−_direction * span/2` projected `0 → −10` while damage travelled `−Z`. Centred it at `+_direction * span/2` so the visual travels with the ray. Locked by a new non-vacuous gate assertion in `verify_lea_unicorn_weapons.gd` (negative control fails with the old sign). Damage, victim authority, pooling and reduced-motion/quality guards untouched.
- **Verification:** `bash godot/tools/run_gates.sh` **33/33 green**; weapon gate `0 failure(s)`; `web_hygiene OK`; staging↔root bundle hashes match; all pck markers present.

## 2026-11-25 — Evan boomerang throw/catch, biomechanical running overhaul & Devil Hand detail

- **Blender Rig & Animations (`src/build_evan_skeleton.py`):** Aligned arm bone rolls deterministically, grouped held-guitar meshes cleanly (`GuitarPart_*` + landmarks) so Godot can hide 100% of the held guitar on throw, fixed Hips bounce/twist to bone-local Y (`+Z` world up) and `Action_BigFinish` vertical leap, replaced discontinuous `if`-branch gait with an 8-knot periodic Catmull-Rom spline with pelvic yaw/drop + counter-twisted torso + stabilized head, and baked 7 seamless NLA clips (`Idle_Sway`, `Play_Strum`, `Headbang_Riff`, `Action_BigFinish`, `Run_NoGuitar`, `Action_GuitarThrow`, `Action_GuitarCatch`) with Blender pose-axis assertions.
- **Visual & Combat Mechanics (`EvanVisual.gd`, `BoomerangGuitar.gd`, `SideCannons.gd`):** Wired `on_boomerang_thrown()` / `on_boomerang_caught()` so Evan visibly throws his guitar (`Action_GuitarThrow`), hides the held guitar and sprints with pumping arms (`Run_NoGuitar`) during flight, and catches it back (`Action_GuitarCatch` + pink spark + pop SFX) for both local and remote players. Fixed `BoomerangGuitar.gd` to spin horizontally like a frisbee around local Y with 14° bank tilt, 3-ray blade sweep, smooth apex turnaround, separate outbound/return hit tracking, single-active-guitar guard, and early-catch cooldown refund; stopped `trigger_recoil(0.75)` from hijacking primary running and skipped brass casings for Evan.
- **Devil Hand Detail (`DevilHandStrike.gd`):** Added pulsing glowing sinuous veins (`SurfaceTool` `ArrayMesh`) across the forearm, dorsal hand, palm, and fingers, curved obsidian-keratin demonic fingernails with glowing crimson cuticles on all 5 fingers, PIP/DIP joint spheres, dorsal tendons, thenar/hypothenar palm pads, and breach impact SFX/shake.
- **Gates & Audits:** Updated `verify_evan.gd` (62 checks) and `verify_evan_weapons.gd` (57 checks); `run_gates.sh` **31/31** green; `preflight_visual_lint.py` **100/100** (`0` defects) on `EvanVisual.gd`, `BoomerangGuitar.gd`, and `DevilHandStrike.gd`; Godot 4.3 xvfb proofs visually inspected.

## 2026-11-25 — Evan the Skeleton on-foot running & Devil Hand overhaul

- **Model (`src/build_evan_skeleton.py`):** Removed all quad tyres, rims, treads, space-frame rails, and seat so Evan runs purely on foot (`minZ = 0.000`). Sculpted anatomical flared long bones, paired `Radius`/`Ulna` and `Tibia`/`Fibula`, `Patella` kneecaps, `Calcaneus` heels, 5-ray feet, 12 vertebrae with dorsal spinous processes, 8 pairs of curved ribs, 3-piece sternum, scapulae, clavicles, open laughing mandible (`Skull_Jaw`) with individual upper/lower teeth, two-tone `MohawkMagenta`/`MohawkTipDark` spikes, beveled double-cutaway hot-pink guitar (`GuitarBody`), 6-in-line headstock & pegs, 6 bridge-to-nut strings, `GuitarStrap`, and `GuitarCable`. Baked running strides (`Play_Strum`, `Headbang_Riff`) and mid-air scissor-kick leap (`Action_BigFinish`) across the 52-bone humanoid rig. QA reviewer **APPROVED**: `4,469` verts, `8,026` faces, `0` non-manifold edges, `minZ = 0.000`; GLB `754 KB` (`95/100` budget score, plain non-Draco for Godot 4.3).
- **Locomotion & Weapons:** Upgraded `EvanVisual.gd` (`100/100` visual lint) with speed-coupled NLA playback (including reverse backpedaling), `expDecay` sprint lean/cornering bank, sub-stepped landing squash & recoil springs, and alternating footstep dust kicks; `KiepieBike.gd` adds magenta/crimson heel-fire turbo trail. Re-architected `DevilHandStrike.gd` into a towering vertical 3-joint-per-finger clawed demonic hand erupting out of an `AbyssPortal` + `RuneRing` and yanking into a crushing fist underground. Upgraded `BoomerangGuitar.gd` with an extruded double-cutaway `ArrayMesh` + spinning slash-ring and fixed inert non-pooled recycling in `SoundWaveProjectile.gd`.
- **Gates:** Updated `verify_evan.gd` for on-foot assertions and `Thigh`/`Calf` stride tracks; full `run_gates.sh` **31/31** green.

## 2026-11-25 — EVAN THE SKELETON (new playable vehicle + bespoke arsenal)

- **Model:** `src/build_evan_skeleton.py` rebuilds `Evan_Skeleton.blend`, `godot/assets/Evan_Skeleton.glb`, `Evan_Skeleton.stl` and the authored `evan_spatial_manifest.json` (stylized brief — vanishing-point metrology skipped). 52-joint `SkeletonProfileHumanoid`, baked clips `Idle_Sway` / `Play_Strum` / `Headbang_Riff` / `Action_BigFinish`, minZ 0.000. QA reviewer verdict **APPROVED**: 4,062 verts, 7,354 faces, 0 non-manifold edges, 4 diagnostic renders. GLB is intentionally NOT Draco-compressed (Godot 4.3 here has no Draco importer).
- **Integration:** preference-only `VehicleRegistry.VEHICLE_EVAN` (kept out of the FNV deal pool so existing hash fixtures and `PROTOCOL_VERSION = 3` stay intact), `EvanVisual.gd` driver, recursive muzzle anchor lookup, MainMenu selector, runtime swap for local + remote proxies, and regenerated `MainMenu.tscn` / `LobbyMenu.tscn` / `SettingsMenu.tscn` / `KiepieBike.tscn`.
- **Weapons:** `SoundWaveProjectile.gd` (pink sound waves), `BoomerangGuitar.gd` (out-and-return damaging guitar; spherical return steering at constant speed), `DevilHandStrike.gd` + `CombatAoe.apply_lethal_blast()` (ground hand, instant kill, 2 s telegraph / 7.5 m zone). Wire kinds remain `primary` / `rocket` / `meteor` so no new net messages are needed.
- **Gates:** `verify_evan.gd` (0 failures) + `verify_evan_weapons.gd` (42 PASS / 0 FAIL after the lethal-blast invocation checks); `run_gates.sh` grew 29 -> 31 gates, all green.
- **Review hardening:** remote proxies now reconstruct all three Evan weapons (`ArenaNet._spawn_remote_shot`), sound waves reuse the pooled projectile slots, the boomerang's victim guard fails closed, and `verify_controls.gd` waits for the deferred engine-player assignment (removed a pre-existing flake). `verify_evan_weapons.gd` now invokes `apply_lethal_blast()` on typed bike stubs instead of only checking it exists.
- **Web:** root `index.*` refreshed locally via `deploy_web.sh` staging path (pck 4,277,536 bytes; `web_hygiene OK`). Deploy guard raised 4 -> 4.5 MiB for Evan's non-Draco GLB. **Not pushed — no live Vercel deploy was performed.**

## 2026-11-25 — Evan plastic-surgery visual pass (`2150cc8`, `0fba377`)

Material-only polish of `src/build_evan_skeleton.py`: warmer ivory bones (`BoneIvory` with a low emission floor), deeper `BoneShadow`/`EyeSocket`, crimson `MohawkMagenta`, vivid `GuitarHotPink`, brighter chrome/frame and richer strap/tyres. Geometry, 52 joints, 4 clips, 71 meshes, 12 material names, landmark names and `minZ = 0.000` are byte-contract unchanged. QA reviewer **APPROVED** (4,062 verts / 7,354 faces / 0 non-manifold / IoU 1.0); GLB budget 95/100 (the unresolved uncompressed-geometry advisory is the accepted Godot 4.3 no-Draco constraint). Root `index.*` refreshed **locally only** (pck 4,279,840 bytes; `web_hygiene OK`) — no push, no Vercel deploy. Out-of-scope lint finding deferred: shipped `index.html` `#canvas:focus{outline:none}` needs a `:focus-visible` replacement plus export-preset `head_include` sync.

## 2026-11-25 — Evan audit remediation

Source report: [audits/kiepie-quad-surgical-audit-evan-2026-11-25.md](audits/kiepie-quad-surgical-audit-evan-2026-11-25.md) (62/100 HIGH, 0 P0 / 3 P1 / 10 P2 / 9 P3). Every fix was proved red-first (or by mechanical revert) and followed by `bash godot/tools/run_gates.sh` green; one concern per commit.

| Finding | Fix / evidence | Commit |
| --- | --- | --- |
| P1 shot trust boundary | `ArenaNet` rejects non-roster ids, validates `w` before the rate-log append, dedups bounded tokens and caps global strikes; forged-id regression added to `verify_multiplayer.gd` | `778db4d` |
| P1 vacuous gates | `verdict()` requires evidence lines + rejects `Parse Error`; empty-log proof flips from PASS to FAIL | `b2e9ad4` |
| P1 deploy sync / artifact blindness | atomic per-file replace with rollback snapshot, all-bundle live hash check, `index.pck` + SW precache assertions in `web_hygiene`; dry-run export verified | `fa64fcd` |
| P2 remote speed divergence | delta-normalised clamped smoothing; gate observed ~10⁸⁷ before the fix, 30.0 after | `d255b03` |
| P2 lethal victim authority | fail-closed identity guard in `apply_lethal_blast`; remote-proxy stub stays untouched | `3a82f1b` |
| P2 boomerang hit conflation | `hit` emits only for actionable enemy contact; scenery-contact regression | `3f76fd7` |
| P2 unsanitised kill radius | rejects non-finite damage, clamps radius to 7.5 m, removes dead branch | `b2b4c47` |
| P2 fail-open model commit | local + remote identity committed only after GLB load, bounded retry | `d20eac3` |
| P2 stale pooled callbacks | explicit `on_hit`/visibility/physics reset on reuse; regression via forced slot reuse | `0f98278` |
| P2 spawn slot / lobby mode | spawn slot re-syncs when roster fills and rejects unknown uid; all three lobby-entry paths carry `pending_game_mode` | `cd3a6cb`, `d1b92f5` |
| P2 test pathology | removed drag-only return OR; added 7.5 m radius boundary, zero-direction, real clip tracks and invoked recoil hook | `f930b47` |
| P3 hardening | squared-distance radius filters, negative-tick rejection, atomic collider toggle, atomic manifest writes / validated `--previews`, tightened viewport/splash/CORP hygiene | `9dd4e38`, `d82f5ad`, `24bebba` |

Deliberately not changed: `apply_blast` keeps its existing synthetic-fixture damage contract (a guard there broke `verify_deathrace.gd`, so the domain rule was restored rather than the fixture edited); the hand-maintained vehicle-id vocabulary and duplicated resolution pipeline remain as a documented P3 refactor; no push and no live deploy.

## 2026-11-25 — Disappearing visuals fix & Death Race track upgrade (`28651c2`, `983c0d0`, live `eee389a`)

### Disappearing visuals (Death Race mobile: sky only, 0 km/h)
- **Root cause:** Freezing a `VehicleBody3D` in Godot 4.3 while its wheels and collision are active produces a `NaN` transform, and `FollowCam` then latches onto the `NaN` (rendering only sky/horizon and `0 km/h`), compounded by Godot 4.3 `gl_compatibility` mobile WebGL2 sub-FBO scaling drops.
- **Fixes:**
  - `FollowCam.gd`: `NaN` guards (`_vec_ok()`, `_ensure_clean_basis()`, `_safe_look_at()`, `_process()`), `snap_to_target()`, `_cam.current` & finite transform recovery, and `near`/`far` clamps.
  - `KiepieBike.gd`: `_is_pose_valid()` (including `y > 45.0` sky-launch bound), `_safe_spawn()`, recovery in `_integrate_forces()`, and velocity clamps.
  - `CombatController.gd`: in `_die()` / `_respawn()` / `reset_state()`, disable collision and zero velocities before freezing, plus post-unfreeze deferred `_notify_camera_snap`.
  - Finite-value guards in `LoopZone.gd` and the `MatchHud` radar.
  - `Settings.gd`: keep mobile WebGL2 auto `scaling_3d_scale` at `1.0` and disable `msaa_3d` on Web / sub-1.0 scale.
  - Regression tests in `verify_deathrace.gd` section 7.

### Death Race track upgrade
- **Circuit:** 550.6 m closed uniform cubic B-spline (29 control points, 180 arc-length samples), with dark-charcoal `TrackRibbon`, dashed `TrackCenterLine`, amber `TrackEdgeLines`, 3D beveled alternating red/white `TrackKerbs`, and `GridBox0..7`.
- **Features:** Serpent Esses, Furnace Bend, Canyon Switchback, and Victory Carousel with physical black-and-yellow `>>>` chevron turn boards, continuous mitered concrete jersey barriers (`BarrierConcrete` + `BarrierTopRail` + impact attenuators), curved split pit lane with `PitGantry`, `LoopApron0/1` and `LoopBackstop0/1`, tiered stadium grandstands, and high-contrast jump ramps.
- **Bounds:** 28 m collision-only containment walls on all four sides; desert-turf stadium floor expanded to 250×210 with a 560×560 horizon skirt.
- **Layout:** Checkpoints, loops, finish line (non-Z-fighting dark fascia + 5 start-light pods), spline-anchored pickups/drums, and spawns repositioned.
- **Gate result:** `run_gates.sh` passes **29/29** (`28651c2`, `983c0d0`); `index.pck` = 4,063,712 bytes (`eee389a`).

## Audit remediation — Surgical Audit Rev 2 (2026-11-24 · landed in `28651c2`)

Source report: [audits/kiepie-quad-surgical-audit-2026-11-24-rev2.md](audits/kiepie-quad-surgical-audit-2026-11-24-rev2.md) + [SARIF 2.1.0](audits/kiepie-quad-surgical-audit-2026-11-24-rev2.sarif).

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| P1-1..2 | `_join_gen` self-invalidation on zombie-room eviction; unprotected `join_lobby_channel()` | `leave_lobby_channel(bump_join_gen: bool = true)` + `false` at eviction sites; `_join_gen` + sequence reset in `join_lobby_channel()` | `TaloBackend.gd` + `verify_talo_backend.gd`, `verify_audit_regressions.gd` |
| P1-3 | Stale `LobbyService` cleanup cancels newer in-flight `create_lobby`/`join_*` | `_pending_requests` + `cleanup_gen == _session_gen` guard in `_enter_if_current()` | `LobbyService.gd` + `verify_match_rules.gd` |
| P1-4 | `patch_web_sw.py` silent-skip on 5/6 blocks + non-idempotent hash append | Fail-fast `RuntimeError` on all 8 markers + double-patch guard + `test_patch_web_sw.py` wired into `check_web_hygiene.py` | `patch_web_sw.py`, `test_patch_web_sw.py`, `check_web_hygiene.py` |
| P1-5 | Fresh-checkout / CI `talo_backend` failure when `addons/talo/settings.cfg` is absent | `run_gates.sh` writes offline-safe `settings.cfg` (`0600`) when absent; `verify_talo_backend.gd` also checks `inject_talo_key.py` template | `run_gates.sh`, `verify_talo_backend.gd` |
| P2-1..6 | `SideCannons` pool eviction (`24`→`48` + inactive-slot scan); `NetworkedBike` invalid first `"p"` guard; `TaloBackend` `max_players` cap; `Settings.reload()` in `_gate_settings_guard.gd`; 3 strengthened `verify_audit_regressions.gd` checks; `check_scene_sync.py` SubResource content hashing | All remediated and gated | `SideCannons.gd`, `NetworkedBike.gd`, `TaloBackend.gd`, `Settings.gd`, `_gate_settings_guard.gd`, `verify_audit_regressions.gd`, `check_scene_sync.py` |
| P3-1..7 | `JSON.parse_string()` + `_kill_last_base.erase(uid)`; `LoopZone.loop_half_width`; `CombatController` cold-boot `TestRide` attribution; `TouchControls` widen restore; `VfxCore`/`VfxHeavy` quality & `reduced_motion` guards; `build_testride.gd` persistent `"bike"` group; wildcard `Settings.changed` + `fmod` bounded `_jet_t`/`_breathe_t` | Cleaned up and verified | `TaloBackend.gd`, `LoopZone.gd`, `CombatController.gd`, `TouchControls.gd`, `VfxCore.gd`, `VfxHeavy.gd`, `build_testride.gd`, `AmbientVfx.gd`, `FollowCam.gd`, `KiepieBike.gd`, `PogoVisual.gd` |

## 2026-11-23 — Rocket contract + vehicle-specific launchers + BIG-BEN ground clearance

| Change | Detail | Evidence |
| --- | --- | --- |
| NARDUS cigar launcher | `RocketProjectile` `"cigar"` style — **1.9 m** fat wrapper (vs 0.52 m rocket), gold band, glowing cherry + ash cap, heavy smoke trail and 3.0-scale blast — wired only for `weapon_profile == "pogo"`; HUD reads `CIGAR LAUNCHER`. Visually proven side-by-side against the standard rocket under the real renderer | `SideCannons.gd`, `ArenaNet.gd`, `verify_pogo.gd`, `verify_deathrace.gd` |
| Distinct launcher identities | BIG-BEN keeps `CASH BAG LAUNCHER` / `CASH BAG DROP`; Quad keeps plain `ROCKET LAUNCHER` / `LIGHTNING STRIKE`; no cross-vehicle style bleed | `SideCannons.weapon_display_name()`, `verify_aston.gd` |
| Universal rocket damage | Direct hit → `CombatController.take_lethal_hit()` (bypasses shield/spawn invuln); near miss → flat `RocketProjectile.BLAST_DAMAGE = 90.0` (90% of 100 HP), no falloff; client-authoritative so remote rockets hit the local victim too | `RocketProjectile._detonate()`, `CombatAoe.apply_blast()`, `verify_deathrace.gd` |
| BIG-BEN ground drag | `src/build_aston_martin.py` lifts the body shell `BODY_LIFT = 0.06` (chassis min_y 0.016 → 0.076) while wheels/steer pivots stay at minZ 0.000; suspension rods excluded so they still bridge body↔hub | rebuilt `Aston_Martin.blend` / `Aston_Martin.glb` (177 KB, 0 non-manifold), `verify_aston.gd` |
| Independent review fixes | direct-hit token now `"<base>:v<victim>"` so a same-shot AOE kill cannot steal the host's 1 s rate-limit slot; shooter-side AOE skips the directly-hit proxy so the victim's authoritative `-100` number shows; `take_damage`/`take_lethal_hit` share `_commit_hit()` | code review, `verify_deathrace.gd` token + damage assertions |

## Audit remediation — Surgical Audit Rev 2 (2026-11-23)

Source report: [audits/kiepie-quad-surgical-audit-2026-11-23-rev2.md](audits/kiepie-quad-surgical-audit-2026-11-23-rev2.md) + [SARIF 2.1.0](audits/kiepie-quad-surgical-audit-2026-11-23-rev2.sarif).

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| P1-1..3 | Guest `12 s` lap throttle vs `3 s` retry; `RaceTracker` non-final lap recovery; missing post-`await` channel/lobby guards | `GUEST_LAP_RETRY_S = 2.5`; `_arm_lap_recovery()` on all pending laps; `op_channel`/`expected_id` guards | `TaloBackend.gd`, `MatchState.gd`, `RaceTracker.gd` + `verify_talo_backend.gd`, `verify_deathrace.gd` |
| P1-4 | `ArenaNet._on_broadcast("kill")` lacks token dedupe, roster check, `Match.is_playing()` gate | Token dedupe (`MAX_SEEN_KILL_TOKENS=128`), victim cooldown, roster & playing gates | `ArenaNet.gd` + `verify_multiplayer.gd` |
| P1-5..6 | `VfxFactory.cash_explosion` animated `_ring_quad` under `reduced_motion`; `repair_and_verify.py` skips `EMPTY` anchors/front wheels | `_static_cue` + `bolt_root` cleanup; shift all `parent is None` roots in collection | `VfxFactory.gd`, `repair_and_verify.py` + `verify_vfx.gd` |
| P2-1..9 | `BananaProjectile._build_tracer` visibility/process reset; 36-VBO lightning & unwarmed `CashBagVisual`; `Particles=0.0` bypass; `MatchHud._fps_label` overlap; `last_auth_error` unset; freed `owner_node`; late `"join"`; `3.47 MiB` splash; `CombatAoe` & `UiTheme.apply_safe_area` extraction | All remediated and gated; splash re-encoded at `-crf 25` | `BananaProjectile.gd`, `CashBagVisual.gd`, `VfxFactory.gd`, `MatchHud.gd`, `MainMenu.gd`, `CombatAoe.gd`, `UiTheme.gd`, `build_intro_splash.py` |
| P3-1..5 | `#victory-splash` 10 s timeout; `build_intro_splash.py` portability/cleanup; `verify_talo_backend.gd` `"roster"` key; `SideCannons` `_aim_mat` cache; docs sync | Cleaned up and verified | `index.html`, `export_presets.cfg`, `build_intro_splash.py`, `SideCannons.gd`, `verify_talo_backend.gd`, docs |

## Audit remediation — Surgical Audit Rev 2 (2026-11-22)

Source report: [audits/kiepie-quad-surgical-audit-2026-11-22.md](audits/kiepie-quad-surgical-audit-2026-11-22.md) + [SARIF 2.1.0](audits/kiepie-quad-surgical-audit-2026-11-22.sarif).

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| P0-1 | `2.5 s` cold-boot Talo socket timeout permanently bricks multiplayer | `10 s` timeout, late `v1.players.identify.success` promotion, `Supabase.reconnect()`, `MainMenu` `BtnRetry` | `TaloBackend.gd`, `SupabaseClient.gd`, `MainMenu.gd` + `verify_talo_backend.gd` |
| P1-1..2 | Host self-echo `"state"` rollback; `LobbyService` ghost-lobby leak on cancel | `_state_seq` monotonic sequence + host echo skip; `_session_gen` bumped unconditionally in `LobbyService.leave()` + `_enter_if_current()` | `TaloBackend.gd`, `LobbyService.gd` + `verify_audit_regressions.gd` |
| P1-3..6 | `5.0 m` muzzle lag drop; unfrozen dead bike free-fall; `RaceTracker` guest rollback; `NetworkedBike` pre-`_kill_lock_until` mutation | `16.0 m` lag window; `bike.freeze = true` in `_die()`; `current_lap` recomputed + 3 s final-lap recovery; `_kill_lock_until` checked before mutation | `ArenaNet.gd`, `CombatController.gd`, `RaceTracker.gd`, `NetworkedBike.gd` + gates |
| P1-7..10 | 5 hollow gate checks; `auto_connect_socket=true` live `401`s in offline gates; waiting-lobby host-loss soft-lock; `MainMenu` mobile clipping | Repaired all 5 gate blocks; `auto_connect_socket=false` in `settings.cfg`; waiting-lobby `_poll_host_alive` + `LobbyMenu._on_host_lost`; `MainMenu` `ScrollContainer` | `settings.cfg`, `LobbyMenu.gd`, `build_menus.gd` + `verify_*.gd` |
| P2-1..13 | `join_lobby_channel` missing `"vehicle"`, solo Death Race banner & PlayAgain DOM leak, inverted radar, `SettingsMenu` preset flush, `LoopZone` stall/leak, `KiepieTime` `NaN`, `PogoVisual` Euler yaw, `SideCannons`/`Projectile` pooling, `TestRide` `Cone#24` impaling `RampRight` + HUD contrast/gaps, `FollowCam` 180° reverse snap, world-anchored dodge dust, `qb_core._cap_holes` `used_edges`, doc sync | All remediated and gated | `MatchHud.gd`, `SettingsMenu.gd`, `LoopZone.gd`, `KiepieTime.gd`, `PogoVisual.gd`, `SideCannons.gd`, `Projectile.gd`, `build_testride.gd`, `TouchOverlayKit.gd`, `FollowCam.gd`, `KiepieBike.gd`, `qb_core.py`, docs |
| P3-1..6 | Dead fields, `FuelDrum` `_ignited` skip, `scorch` elevated `pos.y`, `TouchControls` `touch_force` reactivity & StyleBox cache, `Hud` click SFX, `check_web_hygiene.py` outside `.git`, `build_menus._verify` full paths | Cleaned up and verified | `FuelDrum.gd`, `VfxFactory.gd`, `TouchControls.gd`, `Hud.gd`, `check_web_hygiene.py`, `build_menus.gd` |

## Audit remediation — Surgical Audit v3.0 (2026-11-21)

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| P1-1..2 | Invalid `COEP: "none"` in `vercel.json`, flattened `check_web_hygiene.py`, missing `web_hygiene` gate, stale `index.pck` | Removed invalid COEP, route-scoped `check_web_hygiene.py`, added `web_hygiene` to `run_gates.sh` (28 gates), re-exported `index.*` | `vercel.json`, `check_web_hygiene.py`, `run_gates.sh`, `index.pck` |
| P1-3..6 | `TaloBackend` `_apply_props` drain, `leaving_id` host handoff, `_poll_host_alive`/`_on_socket_closed` gen guards, guest `_register_lap` & `RaceTracker` roster sync | `_apply_drained` signal, `leaving_id` URL binding, gen/channel checks, guest `MIN_LAP_SECONDS` + `RaceTracker._on_roster_changed()` | `TaloBackend.gd`, `RaceTracker.gd` + `verify_talo_backend.gd` |
| P1-7 | `KiepieTime.trigger_hitstop()` ignores `Node` callers & leaks expired `_scales` | Unwrap `Node.get_tree()`, remove expired `scale` from `_scales` | `KiepieTime.gd` + `verify_combat.gd` |
| P1-8 | `SettingsMenu._refresh_all()` clobbers 350 ms debounced writes | `_effective_val()` consulting `_pending_writes`; clear on quality preset | `SettingsMenu.gd` + `verify_settings.gd` |
| P1-9 | `ArenaNet` & `SideCannons` projectile pool thrash on Quad/Nardus swap | Script-matched pool reuse in `ArenaNet._acquire_remote_proj()`; clear `_proj_pool` in `SideCannons.setup()` | `ArenaNet.gd`, `SideCannons.gd` + `verify_vfx.gd` |
| P1-10 | Inverted `one_pole_lp()` in `generate_sfx.py` | Fixed to `prev + (1.0 - a) * (value - prev)` | `generate_sfx.py` |
| P2-1..11 | `res is Dictionary` guards, `HazardPit` remote proxy filter, AOE ignited drum skip, `VfxFactory`/`DestructibleBuilding` debris caps & natural group removal, `NetworkedBike.update_identity()` re-tint + `"t"` turbo, `SideCannons.fire()` post-`await` VFX/SFX, `Hud`/`TouchControls`/`FollowCam`/`AmbientVfx` lifecycle & live `Settings.changed`, `repair_and_verify.py` GLB sync, `verify_smash_impact`/`verify_stability` `_check()` + `free()`, `Sfx.play_ui()` menu wiring (`MatchHud`, `FuelDrum`/`DestructibleBuilding` `play_3d`, `deploy_web.sh` SW md5 verified already clean) | All fixes landed and gated | `HazardPit.gd`, `RocketProjectile.gd`, `MeteorStrike.gd`, `VfxFactory.gd`, `DestructibleBuilding.gd`, `NetworkedBike.gd`, `SideCannons.gd`, `Hud.gd`, `TouchControls.gd`, `FollowCam.gd`, `AmbientVfx.gd`, `MainMenu.gd`, `LobbyMenu.gd`, `repair_and_verify.py` + `verify_deathrace.gd`, `verify_multiplayer.gd`, `verify_vfx.gd`, `verify_smash_impact.gd`, `verify_stability.gd` |
| P3-1..5 | `VfxFactory` `MUSHROOM_AABB` / duplicate `wreck.transform`, dead `_chip`/`_button_style` in builders, `qb_core.apply_modifiers` + `build_quad.finalize`, `build_pogo_nardus` `blend_method` + `main()` guard, atomic `patch_web_html.py` (`P3-6` `docs/plans/review_plan.md` intentionally untouched) | Cleaned up | `VfxFactory.gd`, `build_*.gd`, `qb_core.py`, `build_quad.py`, `build_pogo_nardus.py`, `patch_web_html.py` |

## Audit remediation — 10 Principal Engineer Surgical Audit (2026-11-20)

Source report: [audits/kiepie-quad-surgical-audit-2026-11-20.md](audits/kiepie-quad-surgical-audit-2026-11-20.md) + [SARIF 2.1.0](audits/kiepie-quad-surgical-audit-2026-11-20.sarif) (`4d3c049`, health score 64/100 → ≥ 92/100).

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| P0-1 | Forged `"join"` frame injects `laps`/`kills`/`score`/`is_ready` | Strict allowlist on `"join"` preserving trusted prior stats | `c64759f`, `dcacfe9` · `TaloBackend.gd` + `verify_audit_regressions.gd` |
| P0-2 | `.vercelignore` absent — repo sources & audits published on Vercel | Runtime-only allowlist (`.vercelignore`: `index.*`, `favicon.ico`, `web-assets/**`) | Deploy commit · `.vercelignore` |
| P1-1 | Overlapping hitstop freezes `Engine.time_scale = 0.25` | Refcounted `KiepieTime.trigger_hitstop()` / `reset_hitstop()` + `_exit_tree()` cleanup | `29f42e0` · `KiepieTime.gd`, `ArenaNet.gd`, `CombatController.gd` + `verify_combat.gd` |
| P1-2 | `Lobby.leave()` leaves `Match.lobby` stale (`is_playing() == true`) | Synchronous `Match.clear_lobby()` in `LobbyService.leave()` + `time_up` race guard | `29f42e0` · `MatchState.gd`, `LobbyService.gd` + `verify_match_rules.gd` |
| P1-3 | `TaloBackend` drops only partial frames after `leave_lobby_channel()` | Guard `leave_lobby_channel()` `_channel != null`, drop ALL frames when `_channel_id <= 0`, reconnect channel resync | `c64759f`, `1c133fd` · `TaloBackend.gd` + `verify_talo_backend.gd` |
| P1-4 | `MatchHud._name_for()` parse error (`Dictionary.new()`) + 60 Hz polling + unclosed victory splash | O(1) `Match.players.get()` lookup, `Settings.changed`-cached `_show_fps`, `__kiepieDropVictory()` on leave | `1c133fd` · `MatchHud.gd` |
| P1-5 | AOE weapons hit hidden/respawning bikes; unplaced `NetworkedBike` sits at origin on layer 1 | `not visible or get("is_respawning") == true` in Rocket/Meteor/FuelDrum; `NetworkedBike` starts on layer 0 until first live state | `a4cd1ea` · `RocketProjectile.gd`, `MeteorStrike.gd`, `FuelDrum.gd`, `NetworkedBike.gd` + `verify_deathrace.gd`, `verify_multiplayer.gd` |
| P1-6 | `RaceTracker` fails open when `issue_shot()` returns empty token | Explicit `if tok == "": _finishing_lap = false; return` before `register_lap` | `1c133fd` · `RaceTracker.gd` + `verify_deathrace.gd` |
| P1-7 | `VfxFactory` mushroom AABB clipping, Wilson ring & `smash_burst` reduced-motion leaks, uncapped damage numbers, orphan lights/casings | `mushroom_aabb`, reduced-motion guards, `MAX_DAMAGE_NUMBERS = 18` + outline fade, `_release_light()`, `casing` `queue_free()`, quality-scaled wreck/exhaust plumes | `a4cd1ea` · `VfxFactory.gd`, `RocketProjectile.gd`, `MeteorStrike.gd`, `Projectile.gd`, `BananaProjectile.gd`, `KiepieBike.gd`, `Pickup.gd` + `verify_vfx.gd` |
| P1-8 | `ArenaNet` non-orthonormal quaternion + unbounded per-peer rate maps | `.orthonormalized()` basis in `_send_state()`; erase departed peer IDs from all 5 tracking dicts in `_sync_roster()` | `1c133fd` · `ArenaNet.gd` |
| P2-1..5 | `SideCannons`/`VehicleRegistry` drift & `_process` raycast; desktop `AnalogSteer` hint overlap; `MobileTextInput` keyboard focus; `Settings` first-visit reduced-motion & reset timer race; unpinned CI | Unified `_profile_for()` + `_cooldown` getter/setter + pure-math reticle fallback; desktop `AnalogSteer` `-56px`; JS `input.blur()`; Web `matchMedia` seed; `_pending_writes.clear()` on defaults; `MainMenu._exit_tree()`; `FollowCam` `_safe_look_at` + child-cam shake; `PogoVisual` cached `_settings`; CI SHA-512 + commit SHA pin | `8b61c52` · `verify_accessibility.gd`, `verify_controls.gd`, `.github/workflows/gates.yml` |
| LIVE-1 | Live Chrome DevTools elevation pass: Web tofu boxes (`⚔`/`🏁`/`✓`/`▴`/`▾`/`■`), stretched & mobile-overflowing `MainMenu` card, `VfxFactory` freed-lambda errors, duplicate `self_respawn_at` connect, unpooled `Sfx` voices, chained drum cooldown, `qb_core.py` silent catches, missing `vercel.json` headers & duplicate viewport meta | Replaced all 6 unsupported glyphs + 6-scene fallback-font & `390px` mobile-fit gate in `verify_accessibility.gd`; centered `MainMenu` `Card` + wrapped `Subtitle`; `WeakRef` VFX timers; guarded `CombatController` signal; pooled 16×2D / 8×3D `Sfx` voices; chained `:c` drum burst in `TaloBackend`; `warnings.warn()` in `qb_core.py`; `vercel.json` COOP/COEP/security headers; `patch_web_html.py` + `check_web_hygiene.py` CI check | `61dacf2`, `acd44e2`, `baeee4a` + this commit |

## Audit remediation — 10 Principal Engineer (2026-11-18)

Source report: [audits/10 Principal Engineer.txt](audits/10%20Principal%20Engineer.txt)
(81 files audited, health score 78/100 at audit time).
Remediation commits: **`1494b0d`** (P0/P1 pass) + **`60a8b82`** (remaining verified
findings). Web re-export + deploy: **`f09c80e`**. Earlier surgical audit:
[kiepie-quad-surgical-audit-2026-11-18.md](audits/kiepie-quad-surgical-audit-2026-11-18.md)
(its regressions are locked by `verify_audit_regressions.gd`).

### Fixed — CI / deploy / PWA

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| CI-1 | `mktemp -d` without parent dir crashes fresh runners (P0) | `mkdir -p "${TMPDIR:-/tmp}/opencode"` first | `1494b0d` · `run_gates.sh` |
| CI-2 | ubuntu-24.04 xvfb missing `xauth`/X11 libs (P0/P2) | apt install `xauth libgl1 libegl1 libxcursor1 libxinerama1 libxrandr2 libxi6` | `1494b0d` · `.github/workflows/gates.yml` |
| SW-1 | 70.8 MB double WASM download (P0) | `index.wasm` stripped from `CACHED_FILES`; `ENGINE_CACHE` seeded only when missing | `1494b0d` · `patch_web_sw.py` |
| DEP-1 | Unscoped git staging, no branch assert, staging races, live key left on disk (P0) | `flock`, clean `web/` staging, `main`-branch assert, `commit --only`, `settings.cfg` backup/restore trap | `1494b0d` · `deploy_web.sh` |
| BLD-1 | Awning material typo drops `awning_mat` on 4 TestRide buildings (P2) | `awning_mesh.material = awning_mat` | `1494b0d` · `build_testride.gd` |
| BLD-2 | Arena `HUD/Turbo` label baked but never updated (P1) | `MatchHud` drives visibility from `turbo_active` | `1494b0d` · `MatchHud.gd` |
| DX-1 | `_check_scripts.gd` orphaned; `screenshot.gd` hardcoded machine path (P2) | `check_scripts` gate added (24 → 25 gates); `res://`-derived renders path | `1494b0d` / `60a8b82` |

### Fixed — physics / vehicle

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| PHY-1 | `center_of_mass_mode = AUTO` strips CoM −0.32 m from scene (P0) | `CENTER_OF_MASS_MODE_CUSTOM` serialized | `1494b0d` · `build_bike.gd` + `KiepieBike.tscn` |
| PHY-2 | Reverse-gear self-braking oscillation > 2.0 m/s (P0) | signed forward speed `dot(basis.z)` | `1494b0d` · `KiepieBike.gd` |
| PHY-1b | Frame-rate-dependent damping / righting step (P1) | `state.step`-scaled, frame-rate invariant | `1494b0d` · `KiepieBike.gd` |

### Fixed — netcode / backend

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| NET-1 | Every kill re-emits `match_started`, wiping respawn countdown (P0) | transitions-only emission in `apply_lobby` | `1494b0d` · `MatchState.gd` |
| NET-2 | Dead bikes never broadcast `d:true` (P0) | visible early-return dropped | `1494b0d` · `ArenaNet.gd` |
| NET-3 | Twin-barrel rapid fire trips 12/s shot cap (P1) | cap raised to **24/s** (legit ≈ 22/s) | `1494b0d` · `ArenaNet.gd` |
| GAM-4 | Self-kill via drum grants killer rewards (P1) | `victim != own id` guard | `1494b0d` · `ArenaNet.gd` |
| NET-4 | Mid-match host leave strands guests 90–105 s (P1) | host-leave voids guests immediately | `60a8b82` · `TaloBackend.gd` |
| NET-5 | `join_by_code` skips liveness handshake; reconnect skips re-identify (P2) | fresh heartbeat + host ack; socket identification before "connected" | `60a8b82` · `TaloBackend.gd` |
| NET-6 | Transform relay out-of-order drift (P2) | monotonic tick, stale snapshots dropped (tolerates old peers). Residual: interpolation clamp → TS-005 | `60a8b82` · `ArenaNet.gd` / `NetworkedBike.gd` |

### Fixed — input / touch

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| INP-1 | Emulated `MOUSE_LEFT` on `MOUSE_FILTER_IGNORE` fires cannons / starves auto-fire (P0) | physical-key-only manual fire while auto-fire enabled | `1494b0d` · `CombatController.gd` |
| INP-2 | Canceled touch leaks emulated pointer hold (P0) | `touch.canceled` releases paired pointer; `pointer_up` releases analog **and** button halves | `1494b0d` · `TouchCapture.gd` / `TouchControls.gd` |
| INP-3 | Opposing analog pad vectors latch turbo + move_back, cancelling drive (P1) | newest pad finger owns arbitration; stale opposing vector ignored; dual-touch regression assertions | `b35bae7` · `TouchControls.gd` + `verify_touch_multitouch.gd`; shipped in `a3ec39c` |
| INP-4 | Feature change: mobile GAS button + L/R dodge buttons + auto-fire replaced by a right analog | `AnalogDrive.gd` right pad: touch=gas, UP=manual fire, L/R=cartwheel; auto-fire + target scan deleted; real touch outranks emulated mouse | `this commit` · `AnalogDrive.gd` / `TouchControls.gd` / `CombatController.gd` / `TouchOverlayKit.gd` |
| INP-5 | Requested layout change: gas off the right pad; right pad becomes a PlayStation D-pad | Gas (`move_forward`) moved to the left analog pad under the same resting-finger rule; `AnalogDrive.gd` rewritten as a 4-arm D-pad with tiny FIRE/SWAP/DODGE L/DODGE R labels; all touch gates flipped left/right; right D-pad has no gas state | `this commit` · `TouchControls.gd`, `AnalogSteer.gd`, `AnalogDrive.gd`, `verify_touch*.gd`, `verify_practice.gd`, `verify_deathrace.gd`, GdUnit pad test |
| ENV-1 | Requested mobile frame cap 50 fps | `Settings.MOBILE_MAX_FPS = 50` with public `apply_mobile_fps_cap()` called from `_apply_resolution_scale()` for mobile WebGL2; gate-locked through the headless-safe seam | `this commit` · `Settings.gd`, `verify_settings.gd` |
| LVL-1 | Requested all obstacles destructible, ramps included | New `DestructibleObstacle.gd` duck-types the building smash contract for ramps, cover blocks and kerb/jersey barriers in Arena/TestRide/DeathRace; HUD smash counter stays building-only; barrier segments skip debris; containment walls stay solid | `this commit` · `DestructibleObstacle.gd`, three `build_*.gd`, regenerated scenes, `verify_vfx.gd`, `verify_deathrace.gd` |

### Fixed — HUD / UI / lifecycle

| ID | Finding (severity) | Fix | Evidence |
| --- | --- | --- | --- |
| UI-1 | `announce()` tween snaps faded banner back forever (P0) | in-flight tween killed, text cleared | `1494b0d` · `MatchHud.gd` |
| UI-2 | `window.__kiepieVk.close()` missing (Back gesture) (P0) | `close()` exported | `1494b0d` · `MobileTextInput.gd` |
| MEM-1 | Dangling inline lambdas on persistent singletons (P1) | named handlers, disconnect in `_exit_tree` | `1494b0d` · `LobbyMenu.gd` / `SettingsMenu.gd` |
| GAM-2 | Dead bike stays a layer-1 obstacle; respawn skips physics reset (P1) | layers 0 while dead; upright `reset_bike()` respawn | `1494b0d` · `CombatController.gd` |
| GAM-3 | Projectile raycast self-hit tunneling (P1) | owner rid excluded | `1494b0d` · `Projectile.gd` |
| GAM-1a | Auto-fire spams indestructible buildings (P1) | `destructible` dropped from target list | `1494b0d` · `CombatController.gd` |
| GAM-1b | Lobby "Pickups" toggle never honored (P1) | `Match.pickups_enabled()` + `lobby_changed` re-apply | `1494b0d` · `Pickup.gd` |
| GAM-5 | Overdrive exhaust flames overwritten next frame (P2) | bike `overdrive_active` mirrors CombatController for full duration | `60a8b82` · `KiepieBike.gd` |
| VFX-1 | Muzzle holder freed at 0.14 s kills 0.75 s smoke (P1) | holder outlives smoke (0.9 s tree) | `1494b0d` · `VfxFactory.gd` |
| VFX-2 | Per-burst gradient/curve GPU uploads (P2) | ramps/curves cached by content | `60a8b82` · `VfxFactory.gd` |
| VFX-3 | Inconsistent `reduced_motion` shake guards (P3) | guarded at the sink: `FollowCam.add_shake` | `60a8b82` · `FollowCam.gd` |
| GAM-6 | World-space tire smoke ignores heading (P2) | smoke offset in bike space | `1494b0d` · `CombatController.gd` |

### Fixed — gate hardening (false-confidence gates)

| Gate | Fix | Evidence |
| --- | --- | --- |
| `verify_practice.gd` | real synthetic touch + mouse pairing; gas-only ⇒ 0 shots (no auto-fire), right-pad UP ⇒ continuous shots | `1494b0d` / `this commit` |
| `verify_settings.gd` | `reset_defaults` before default assertions | `1494b0d` |
| `verify_smash_impact.gd` | `up_after > 0.80` now asserted, not just printed | `1494b0d` |
| `verify_touch_multitouch.gd` | cancel tests include the paired emulated mouse; opposing-vector arbitration assertions (INP-3) | `1494b0d` / `this commit` |
| `check_scene_sync.py` | resource ids mapped to path/type identity, not collapsed to `X` | `1494b0d` |

### Verified not-applicable / historical

| Finding | Disposition | Evidence |
| --- | --- | --- |
| Showcase `.glb` duplication inflating pck (P3) | Root showcase files live **outside** the Godot project; `godot/assets/` holds exactly one runtime `Kiepie_Bike.glb` | `ls godot/assets/*.glb` (2026-11-19) |
| Monolithic merge diffs bypass review (P1) | Historical: PR #6 merge completed; keep future PRs under the review ceiling | process note |
| Client-authoritative scoring spoofing (P2) | Design constraint of Talo v1 (no SQL RPC). Mitigations: per-killer 1 s / 20 min caps, join/leave alias binding, score clamping, shot-payload validation | AGENTS.md · `TaloBackend.gd` |


## Feature — NARDUS pogo vehicle (renamed from PRINCESS) + TURBO banner removal (2026-11-19)

New vehicle, dealt randomly to every rider (nobody picks), plus removal of the TURBO
flash banner from both HUDs.

| ID | Change | Evidence |
| --- | --- | --- |
| POG-1 | `VehicleRegistry.gd`: deterministic vehicle draw (FNV-1a-32 hash of player id; high-middle-bit mixer — exact-integer audit: raw low bit ~50/50 over sequential Talo alias ids, so bit 15 is the robust bin; measured ~53% pogo over sequential ids, ~49% over random/uuid); mock-host, user-42 → QUAD; peer-1/2/3/5 → NARDUS; zero wire traffic; future vehicles extend the table | `godot/src/game/VehicleRegistry.gd` · `verify_pogo.gd` |
| POG-2 | Blender sculpt `src/build_pogo_nardus.py` + `src/gen_decal_nardus.py`: NARDUS — stylized smooth-shaded pogo brawler in a tight crimson-magenta athletic shirt with curved conformal gold **NARDUS** decal on the shirt back (image-texture, never text geometry), sporty shorts, symmetric arms, expressive face, consolidated multi-material meshes (47 → 18 draw calls), belly split into a `Belly` pivot | `Pogo_Nardus.blend` · `godot/assets/Pogo_Nardus.glb` (6.4 k verts, minZ = 0.000, 0 non-manifold) |
| POG-3 | Runtime swap in `KiepieBike._enter_tree` (parent-first): model shell swap, physics/wheels/mass/collision byte-identical to the bike; `PogoVisual.gd` cosmetic bounce + belly slosh + landing squash | `KiepieBike.gd` · gates unchanged (bike default under mock backend) |
| POG-4 | Weapons: profile-based `SideCannons` (`bike`/`pogo`) — banana projectile (`BananaProjectile.gd`, procedural crescent), 60 dmg (2× cannon), 0.40 s / 0.18 s rapid cooldown, `pop` SFX; remote/ArenaNet path applies the same profile by hash | `SideCannons.gd` · `BananaProjectile.gd` · `ArenaNet.gd` · `Sfx.gd` · `verify_practice/pogo` green |
| POG-5 | Remote proxies (`NetworkedBike.gd`) load the GLB for the peer's hashed vehicle (deterministic mix across peers) | `NetworkedBike.gd` · `verify_multiplayer` green |
| POG-6 | TURBO HUD flash banner removed from Arena + TestRide builders and runtime toggles in `Hud.gd`/`MatchHud.gd`; turbo mechanic, flames and FOV kick unchanged; scenes rebuilt (`.tscn` committed with builders) | `build_arena.gd` · `build_testride.gd` · rebuilt scenes · gates stay green |
| POG-7 | New gate `verify_pogo.gd` (26th gate): hash determinism, runtime swap, weapon profile, GLB integrity, ground datum | `godot/tools/verify_pogo.gd` · `.github/workflows/gates.yml` (via run_gates.sh) |

| Docs | Synced: README, SOURCE.md, AGENTS.md, project-plan constants (26 gates; QUAD/PRINCESS cooldowns) | this commit |

## Pending and blocked

| ID | Item | Status | Owner | Action needed |
| --- | --- | --- | --- | --- |
| TS-001 | **GitHub Actions billing lock** — every CI run fails at startup: "The job was not started because your account is locked due to a billing issue" (run [44373734263](https://github.com/TeacherEvan/kiepie-quad-web/actions/runs/44373734263), verified 2026-11-19). Code-side CI fixes (CI-1/CI-2) are already landed. | **BLOCKED — human action** | Evan | Resolve billing at github.com/settings/billing, then re-run the `gates` workflow (`workflow_dispatch`) and confirm 33/33 green on CI. |
| TS-002 | VFX ring-buffer pooling (audit P1) | Deferred — needs dedicated plan + Web frame-time profiling; pooling bugs are worse than allocation. Content-cache mitigation landed (`60a8b82`). | Evan / future plan | Profile WebGL frame times during sustained combat first. |
| TS-003 | HUD single signal bus (audit P2) | Deferred — no proven defect after UI-1/BLD-2; redesign, not a fix. | — | Revisit only if a desync is demonstrated. |
| TS-004 | Typed DTO wrappers for net/backend payloads (audit P2) | Partial — malformed shapes locked by `verify_audit_regressions.gd`; static typing refactor open. | — | Optional refactor; keep validation gates green. |
| TS-005 | Velocity-clamped dead reckoning / 250 ms interpolation buffer (audit P2 residual) | Partial — monotonic ticks + stale-drop landed (`60a8b82`); clamp not implemented. | — | Implement if rubber-banding is observed at 80–150 ms jitter. |
| TS-006 | Cannons vs destructible buildings | **Design decision** — auto-fire no longer targets indestructible shells (GAM-1a); whether cannons should smash buildings belongs to the owner. | Evan / Lea | Decide; then wire damage + gate. |
| TS-007 | Replace Yamaha-mark decals before commercial use | Standing constraint (portfolio use only meanwhile). | Lea | Swap `assets/decal_*.png`, rebuild, re-export. |

## Completed milestones

- [x] Single-repo merge (archived `kiepie-quad` → `kiepie-quad-web`), PR #6 — `839b21e`
- [x] Rollover immunity (lockout + righting spring), dodge Q/E, steering sensitivity — locked by `verify_rollover/dodge/controls`
- [x] Talo backend cutover + `protocol_version` handshake — `8d94cbb`
- [x] Surgical audit 2026-11-18 regressions locked — `verify_audit_regressions.gd`
- [x] 10-Principal-Engineer audit remediation — `1494b0d` + `60a8b82` + INP-3 arbitration (`b35bae7`), 25/25 gates
- [x] Web re-export + auto-deploy of remediated build — `f09c80e`, live HTTP 200
- [x] INP-3 arbitration re-export + auto-deploy — `a3ec39c`, live HTTP 200
- [x] Documentation sync (plan / index / task-status / README / AGENTS constants sweep) — prior milestone
- [x] Separate Backend & Frontend Principal-10 surgical audits + SARIF 2.1.0 — `0fe330a`
- [x] Backend surgical audit remediation (B-P0-1..2, B-P1-1..7, B-P2-1..5, B-P3-1; `PROTOCOL_VERSION = 2`, `MIN_LAP_SECONDS = 12.0`, separated `kills`/`laps`, heavy-weapon remote rate limits, SW timer/206 fix) — `a933f20`
- [x] Frontend surgical audit remediation (F-P0-1..2, F-P1-1..8, F-P2-1..9, F-P3-1..4; `DestructibleBuilding.smash(impulse)`, Death Race pit-launcher ramp rotations + outer loop aprons, checkpoint respawn preservation, zero-overlap HUD relayout, WebGL2 OmniLight budget `<= 8`, vertical-loop `FollowCam`, Victory Splash audio fallback/grace/a11y) — `f357883` + deploy `8046001`
- [x] Explosion VFX overhaul + Nardus v4.2 plastic-surgery sculpt & ballistic pogo animation (`VfxFactory.gd` turbulent fire/crater sprites, 3D plasma core, daylight alpha-blended fireball, velocity-aligned spark streaks, irregular shrapnel; `build_pogo_nardus.py` fuller fat silhouette + modular `Head`/`SpringCoil`/`StickUpper`/`StickLower` pivots; `PogoVisual.gd` 4 procedural animations with sub-stepped springs & `expDecay`) — this commit
- [x] Implementation plan: faster reversing (265.0), 1.5 s Rocket Launcher reload, victim-authoritative cross-player floating damage numbers (`"hurt"` wire event + attacker-side gold numbers + 280 ms dedup), rocket/meteor/death VFX upgrades (`particle_explosion` with 6-stage meteor mushroom cloud: Mach ground rings, 34-billow dust skirt, buoyant 3.2 s stem, delayed toroidal cap beats t=0.14/0.30 s, Wilson condensation ring at t=0.10 s; `dramatic_death_explosion`: 1.65× kill detonation + launch shockwave + tumbling cosmetic wreck `MAX_WRECKS=6` + two staggered cook-offs t=0.24/0.52 s), Nardus hot-pink Borat mankini sculpt (`MankiniPink` pouch/V-straps/shoulder straps/Y-back/gold O-ring/rear thong; `ButtCheekRed` cheeks; bare skin pelvis/torso/arms; 15 materials, 0 non-manifold, minZ = 0.000) — `66a1cf5`
- [x] WebGL/mobile polish, pooling & review-corrective hardening (`551c7ef..HEAD`): AOE/twin-barrel multi-kill sub-tokens, `NetworkedBike` death-lock, meteor/enemy-safe inward respawns, `844×390` landscape `MainMenu` fit, global `WeakRef` timer hygiene, local+remote primary projectile & muzzle flash pooling, mobile auto-glow disable, 3D spatial explosions, dynamic engine RPM pitch, elevated `dust_ring` landing dust, and regression gates (`ec1c69c..645058f`, `ff21fd3`)
- [x] 2026-12-07 10-lens surgical audit remediation + offline PWA install & internet-free play: fixed dead `MainMenu` paylock FSM + `Settings.reset_defaults()` purchase retention + WCAG checkout pages, fixed DeathRace z-fighting / HUD overlaps / floating TestRide cones / `DestructibleObstacle` ground-blocked respawn / per-bolt `OmniLight3D` budget / swapped `EvanVisual` SFX args, and added PWA offline precaching + `BtnInstall` + `SideCannons` offline firing + `BtnSoloArena` (`docs/audits/kiepie-quad-surgical-audit-2026-12-07.md`).
