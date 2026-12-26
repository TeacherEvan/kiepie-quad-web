# Plan — Paystack Supporter Unlocks + Donations (Kiepie Quad Web)

Author: Fenrie · Requested: 2026-12-03 (E T) · Status: IN PROGRESS
Scope: kiepie-quad-web (static Godot 4 web build + zero-dependency Vercel functions).

## Products (fixed per operator instruction — no live FX drift)

| Product id | Vehicle id | Display | ZAR (cents) | USD (cents) |
|---|---|---|---|---|
| `lea` | `LeaUnicorn` | LEA UNICORN | 2000 (R20) | 100 ($1) |
| `bigben` | `AstonMartin` | BIG-BEN F1 | 100000 (R1000) | 5000 ($50) |

Player-facing line (menu, checkout, callback, donate panel): *“All proceeds go to
developing Kiepie — new vehicles, arenas, and modes. ❤”* — configured in one place.

## Objectives

- [x] O1 — Plan doc committed (this file) with objectives + gate ledger.
- [x] O2 — `api/_lib/pricing.js`: single source of price constants, product↔vehicle map,
  reference mint/parse (`kp-<product>-<currency>-<uuid>`), pure `assertPayMatches`
  (status+amount+currency in ONE helper, shared by every route).
- [x] O3 — `api/_lib/http.js`: JSON body reader with 4 KB cap, IP extract, in-memory
  rate limits (documented per-instance caveat), safe JSON responses, no internal errors leaked.
- [x] O4 — `api/paystack/config.js`: GET — paywall enabled only when
  `PAYSTACK_SECRET_KEY` present AND `PAYWALL_ENABLED !== "0"`; products + currencies +
  donation URLs (empty URL ⇒ hidden) + support note. No secrets ever serialized.
- [x] O5 — `api/paystack/initialize.js`: POST `{product,currency,email?}` — price and
  currency resolved and validated **server-side** from O2 constants (client price input
  ignored); mints reference; calls Paystack hosted-checkout initialize with
  `callback_url = <origin>/pay/callback.html`; returns only `authorization_url`;
  redirects guarded to `https://checkout.paystack.com/…` on the client.
- [x] O6 — `api/paystack/verify.js`: POST `{reference}` → Paystack verify →
  `assertPayMatches` → `{valid,product,vehicle}`. Rate-limited. Same-origin (no CORS headers).
- [x] O7 — `pay/start.html` + `pay/callback.html`: email-optional, currency toggle
  (ZAR default / USD), reference scrubbed from address bar (history.replaceState),
  reference lands in `localStorage["kiepie_pending_payment"]` + sessionStorage.
- [ ] O8 — Webhook + refund ledger: **deferred v1** (no server storage on static host).
  A refunded Paystack transaction may still verify `success` — refund handling is manual
  runbook (see “Refund runbook” below) until a store backend is approved.
- [x] O9 — Godot: `MainMenu.gd` paywall bridge (web-only, JS fetch → `window.__kiepiePayResult`
  handshake mirroring `__kiepieBack*` idiom), locked-vehicle interception, support/donate
  buttons, grandfathering of saved paid-vehicle preferences.
- [x] O10 — `build_menus.gd` scene gen: `PayStatus` label + `BtnSupport` + `BtnDonate`
  added to main menu (regenerate `.tscn` via gates build step — never hand-edit `.tscn`).
- [x] O11 — Gate: `verify_payment_pricing.gd` (offline): exact price table, product↔vehicle
  map, reference regex, “all proceeds” note present in pay pages, **no hardcoded amounts
  in game scripts** (server owns prices). Register in `run_gates.sh` → suite 33→34.
- [x] O12 — Mutation test: flip a price constant in a scratch copy of `api/_lib/pricing.js`,
  confirm the pricing gate fails (rc=1 observed), restore (rc=0).
- [ ] O13 — Vercel wiring: `.vercelignore` gains `!api/**` + `!pay/**` ✅;
  `vercel.json` adds `no-store` headers for `/api/(.*)` ✅. Env on `kiepie-quad-web`:
  `PAYSTACK_SECRET_KEY` (secret) + `KIEPIE_DONATE_PAYPAL_URL` — **BLOCKED on explicit
  operator consent** (the "copy the secret" sign-off).
- [x] O14 — Gates 34/34 green → commit `feat/paystack-kiepie-unlocks` (eba9d49) → merge
  to `main` (`cae3762`) → **pushed `2b3e8b4..f628475`** → live probes green (config/prices/
  proceeds note exact; initialize/verify clean 503 fail-safe; buttons hidden). Web-export
  refresh of `index.pck` now running via `deploy_web.sh --apply` so players receive the
  new menu.
- [ ] O15 — Live-state report: which gates remain human (Paystack dashboard webhook URL
  optional v1, real R20/R1000 charge by Evan, PayPal/Wise URLs, Yamaha decal replacement
  before public marketing).

## Non-goals / invariants honoured

- FNV deal pool untouched (`VehicleRegistry.VEHICLES` unchanged) — paid vehicles stay
  preference-only; no Protocol bump; `verify_pogo`/`verify_aston` hashes unaffected.
- `.tscn` files are generated only (via `build_menus.gd` inside gate build step).
- Gates stay offline (`KIEPIE_MOCK_BACKEND=1`).
- Zero new npm dependencies (Node stdlib only) — supply-chain surface unchanged.
- No card data ever touches our code (hosted checkout only).

## Grandfather rule (no retraction) — v3 migration (2026-12-26)

Pre-v3 profiles are migrated once (`Settings.VERSION 3` → `purchases/legacy_rides = true`)
and `MainMenu._pay_load_state()` converts that into `grandfathered` refs for every supporter
product (Lea, Big-Ben, Evan) — pre-paywall players owned every ride and new v3 installs have
no legacy claim. The old per-boot `_grandfather()` sniff of the single saved ride was removed:
it left later-gated rides (EvanSkeleton) locked for legacy players and could be farmed by
selecting a locked ride during a config outage.

## Entitlement durability

- `MainMenu` merges `purchases/refs` from Godot Settings **and** the browser
  `localStorage["kiepie_purchases_v1"]` mirror on every boot, and writes both on unlock.
  `Settings.reset_defaults()` preserves `purchases/refs`.
- `pay/restore.html` + `POST /api/paystack/restore` re-verify a Paystack receipt reference
  (shared `assertPayMatches`, status + exact amount + currency) and re-write the local
  mirror — recovery for a cleared browser, reinstalled PWA or new device. Paystack remains
  the durable ledger until a shared KV/DB store (O8) exists.

## Refund runbook (manual, v1)

1. Refund is issued in the Paystack dashboard.
2. Ask the player to clear the unlock in game Settings (future: in-app reset), or
   manually publish a block via `PAYWALL_ENABLED=0` (kill-switch) until a storage
   backend (KV/Postgres) is provisioned, at which point O8 is built for real:
   webhook `charge.success` + refund tombstones inside the atomic issuance write.

## Gate ledger (evidence)

| # | Gate | Evidence |
|---|---|---|
| 1 | `payment_pricing` (new) | run_gates line + 3+ evidence lines |
| 2 | Mutation test O12 | scratch-copy flip → gate FAILS → restored |
