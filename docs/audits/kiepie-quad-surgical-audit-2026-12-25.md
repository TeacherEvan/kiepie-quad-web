# Kiepie Quad — 10-Lens Surgical Audit & Remediation (2026-12-25)

**Target:** `/home/leandi-duplessis/github/3D builds/kiepie-quad/kiepie-quad-web`
**Base commit:** `2e746cb` (origin/main at audit start; the local clone was 3 commits behind and was fast-forwarded first)
**Scope:** whole repository — `godot/src/**`, `godot/tools/**`, `api/**`, `pay/*.html`, `web-assets/*.js`, `vercel.json`, `.vercelignore`, `docs/**` (387 files scanned, 60,942 effective LOC; telemetry tree sha256 `421828a6a37629a8…` at audit start)
**Health score:** **89 / 100 (LOW)** baseline → **91 / 100 (LOW)** post-remediation (`D_raw` 24 → 3; `M_kill` 45.0%, 9/20)

## Findings

### P1 — Gate suite red since the EvanSkeleton commit (FIXED, `6e4eae6`)

- `godot/tools/verify_payment_pricing.gd:63` still asserted the pre-evan grammar in `pay/callback.html`:
  `callback.contains("kp-(lea|bigben)-(ZAR|USD)")`, while `pay/callback.html` (commit `01acf7e`, 2026-12-24) and
  `api/_lib/pricing.js` now accept `kp-(lea|bigben|evan)-…`.
- Evidence: `payment_pricing.log` → `FAIL callback validates minted reference grammar` / `PAYMENT PRICING: 1 failure(s)`
  → the suite reported 35/36 and `godot/tools/deploy_web.sh` aborts at its `run_gates.sh` step, so the gated release path
  was blocked and the two Dec-24 commits went in alongside a red gate.
- Fix: assertion updated to the evan-inclusive grammar. Evidence: `PAYMENT PRICING: 0 failure(s)`; full suite 36/36.

### P1 — Shipped web bundle predated the EvanSkeleton unlock gate (FIXED, `642307b`)

- `index.pck` was last exported 2026-12-08 (`df7dcb9`) while `godot/src/ui/MainMenu.gd:20` gained
  `"EvanSkeleton": "evan"` in `PRODUCT_BY_VEHICLE` on 2026-12-24 (`01acf7e`).
- In the live `.pck`, `_pay_allow_vehicle("EvanSkeleton")` hit the `not PRODUCT_BY_VEHICLE.has(vid)` early return →
  `true` → the ride stayed free, while live `/api/paystack/config` sells `evan` at R200 / $10
  (verified live: products `lea`, `bigben`, `evan`).
- Fix: gated `godot/tools/deploy_web.sh --apply` (full gates → Talo key → export → patch HTML/SW → hygiene → sync →
  commit → push → live md5 verify). Bundle commit `642307b`; live `index.pck` md5 matches repo.

### P2 — Paywall handshake budget was 50 s, not 5 min (FIXED, `172fc62`)

- `godot/src/ui/MainMenu.gd:681-697` polled at `0.25 s` while `PayState.IN_FLIGHT`, and `_pay_poll_tick()` stopped
  after `_pay_polls > 200` — 200 × 0.25 s ≈ **50 s**, not the "≈ 5 min" the comment claimed.
- On a slow config/verify handshake the budget expired, `_pay_cfg` stayed empty and `_pay_allow_vehicle()` failed
  open: supporter rides unlocked for the whole session.
- Fix: wall-clock budget `PAY_WAIT_BUDGET_S := 300.0`, accumulated from `_process(delta)`;
  `verify_payment_pricing.gd` now asserts the wall-clock budget and that the tick cap is gone.
  Bundle re-exported (`6c64606`) and deployed; live md5 verified.

### P2 — Uncommitted CSP widening in the working tree (REVERTED)

- The checkout carried an uncommitted `vercel.json` change (dated Dec 9): `script-src` + `https://js.paystack.co`,
  `connect-src` + `https://api.paystack.co`, new `frame-src …`, plus `Cache-Control: no-store` for `/pay/start.html`.
  It was never committed; the live edge serves the stricter CSP.
- Not required: the Paystack flow is a top-level redirect (`pay/start.html` → `window.location.assign(authorization_url)`
  to `checkout.paystack.com`). No Paystack script, frame or API call runs on our origin, so the widened policy only
  adds attack surface. Reverted to keep the CSP minimal.

### P3 — Extra Games modal had `aria-modal` without a focus trap (FIXED in this commit)

- `web-assets/kiepie-extra-games.js:93-99,121,175`: the only key handling was Escape; Tab could move focus behind the
  overlay. Added a Tab/Shift+Tab trap over the dialog's focusable items (wraps first ↔ last, pulls stray focus back in).

### P3 — `deploy_web.sh` cleanup was not idempotent (FIXED in this commit)

- The first 2026-12-25 deploy exited with `mv: cannot stat …/talo-settings.XXXXXX` and left the injected Talo key in
  the git-ignored `godot/addons/talo/settings.cfg`. `cleanup()` now guards `[ -f "$SETTINGS_BAK" ]` and clears the
  variable; the working-tree settings file was reset to the offline-safe default.

### P3 — Ledger + docs index drift (FIXED in this commit)

- `docs/task-status.md` "Last verified: 2026-12-06" — no entries for the Dec 7 audit remediation (`7639c31`), the Dec 8
  dashboard overhaul (`37fe407`, `9c5adb5`) or the Dec 24 payment commits (`7b4d3ad`, `01acf7e`, `2e746cb`).
  `docs/index.md` had no audit rows after 2026-11-25.

### Accepted / external (not counted)

- Refund/dispute webhook only logs (`revoked:false`) — no shared KV; plan O8.
- Client-side unlock refs (`localStorage` / Settings `purchases/refs`) are honour-based — the static host has no licence store.
- GitHub Actions `gates.yml` is still blocked by the account billing lock (TS-001) — local gates are the active authority.
- Ko-fi rail: live `donations.kofi` is `""` (`KIEPIE_DONATE_KOFI_URL` unset) → the "Tip on Ko-fi" link renders only when set.
- `index.pck` 5,153,312 B (4.91 MiB) vs 5.0 MiB budget; `index.wasm` 35,376,909 B.

## Verification

- `bash godot/tools/run_gates.sh --no-build` → 36/36 gates green (was 35/36), full gates during deploy_web.sh pass
- `node --test api/tests/paystack.test.mjs` → 20/20
- `python3 -B godot/tools/check_web_hygiene.py` → `web_hygiene OK`
- Live: `/api/paystack/config` → products `lea`, `bigben`, `evan`; live `index.pck` md5 == repo at `6c64606`;
  CSP header unchanged (strict).

## Telemetry hotspots (unchanged by this pass)

| File | Effective LOC | CC | Silent catches | Hot loops |
| :--- | ---: | ---: | ---: | ---: |
| `src/build_intro_splash.py` | 2357 | 73 | 0 | 5 |
| `godot/tools/build_deathrace.gd` | 1549 | 13 | 0 | 0 |
| `src/build_lea_unicorn.py` | 1329 | 104 | 0 | 12 |
| `src/build_evan_skeleton.py` | 1215 | 115 | 0 | 12 |
| `godot/src/net/TaloBackend.gd` | 1011 | 57 | 0 | 1 |
| `godot/src/ui/MainMenu.gd` | 878 | 75 | 2 | 1 |

## Commits from this pass

- `6e4eae6` fix(gate): callback reference-grammar assertion includes the evan product
- `642307b` Kiepie Quad: web export refresh (EvanSkeleton gate live)
- `172fc62` fix(paywall): wall-clock config handshake budget (5 min, was 200 ticks ~50 s)
- `6c64606` Kiepie Quad: web export refresh (budget fix live)
- docs commit: this report + ledger/index sync
