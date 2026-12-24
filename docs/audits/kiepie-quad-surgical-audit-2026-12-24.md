# Surgical Audit Report: Kiepie Quad (`kiepie-quad-web`)

**Date:** 2026-12-24 · **Scope:** hand-written surface — `api/**`, `pay/*.html`, `web-assets/kiepie-extra-games.js`, `vercel.json`, `godot/src/ui/MainMenu.gd` payment paths
**Excluded:** `index.js`, `index.wasm`, `index.pck` — Emscripten/Godot build output, not editable source.

## Findings

### P1 — Dead payment rail still shipped (fixed)
`pay/start.html:163-168` rendered a **"Donate via PayPal"** button whenever `KIEPIE_DONATE_PAYPAL_URL` was set, and `api/paystack/config.js` published `donations.paypal`. The PayPal account is permanently closed (see ShapeKeeper `docs/PAYMENT_PLATFORMS_AUDIT.md`) — a rail that can only fail.
**Fix:** config publishes `donations.wise` + `donations.kofi` only; the start page renders "Tip on Ko-fi". Tests updated to assert `paypal` is absent.

### P1 — Evan Skeleton is not gated in the running game (documented, blocked on export)
`godot/src/ui/MainMenu.gd` `PRODUCT_BY_VEHICLE` maps `LeaUnicorn → lea` and `AstonMartin → bigben`; `_pay_allow_vehicle()` returns `true` for any vehicle not in that map, so **EvanSkeleton is currently free in the shipped `.pck`**. Added `"EvanSkeleton": "evan"` to the map and `evan` (USD 1000 / ZAR 20000) to `api/_lib/pricing.js` — the purchase works on `pay/start.html` today, but the menu card only appears after a Godot web export (needs the Talo game key + Godot on the build machine).

### P2 — Webhook revocation is per-instance (accepted, documented)
`api/paystack/webhook.js` verifies HMAC-SHA512 timing-safely and logs refunds/disputes, but a revocation cannot invalidate a cached unlock on another Lambda (no shared KV). Logged honestly as `revoked: false`; tracked as plan O8.

### P3 — Pricing map duplicated across JS and GDScript
`api/_lib/pricing.js` `PRODUCTS[*].vehicle` and `MainMenu.gd` `PRODUCT_BY_VEHICLE` must agree. Guarded by `godot/tools/verify_payment_pricing.gd` (now asserts the `evan` entry on both sides).

## Verified clean
- HMAC shape validation before `timingSafeEqual` (no RangeError on malformed signatures); 16 KB body cap; no-store on `/api/*` and `/pay/callback.html`.
- CSP with `frame-ancestors 'none'`, `base-uri 'self'`, no wildcard script origin; `X-Content-Type-Options: nosniff`.
- Reference grammar `kp-<product>-<currency>-<32hex>` parsed and price-asserted server-side — the client never sends an amount.
- `pay/start.html` builds DOM with `textContent` (no innerHTML injection from `?p=`); non-HTTPS donation URLs dropped.

## Tests run
`node --test api/tests/*.mjs` → 20 passed, 0 failed (includes the new `evan` product test and the updated config/donation assertions).
