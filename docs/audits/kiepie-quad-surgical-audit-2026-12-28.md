# Surgical Audit Report: Kiepie Quad Web (Paystack Integration)

| Audit Metadata | Specification |
| :--- | :--- |
| **Audit Date** | 2026-12-28 |
| **Audited Scope** | Paystack surface: `api/_lib/pricing.js`, `api/_lib/http.js`, `api/paystack/{config,initialize,verify,restore,webhook}.js`, `godot/src/ui/MainMenu.gd`, `godot/src/core/Settings.gd`, `index.service.worker.js` (`10` impl files, `2,281` code eff LOC) + `pay/start.html` (`185` LOC) + `pay/callback.html` (`93` LOC) + `pay/restore.html` (`131` LOC) = **`2,690` effective LOC**; `4` paired test/gate files (`241` assertions) |
| **Tech Stack & Runtime** | Vercel Node.js CommonJS serverless functions (`api/`), static HTML/JS checkout pages (`pay/`), Godot 4.3 GDScript Web client (`godot/`), `node:test`, Python hygiene gate, 36-gate headless + xvfb suite |
| **Pre/Post Audit SHA-256** | `ad5aee0f09928eeb / ad5aee0f09928eeb (VERIFIED ZERO MUTATION)` (`ad5aee0f09928eeb6fae88ddf8166c86165df46f9dacbbaf63a80d52cc040f51`) |
| **Deterministic Health Score** | **`64 / 100`** (`D_raw = 50`, `scale_factor = 0.609711`, `P_test = 5.625`, `M_kill = 62.5%` [`20/32` across `8` critical Paystack modules]) |
| **Vibe-Debt Risk Level** | **`HIGH`** |

> **Local verification note:** No live Paystack secret key exists in local `.env*` files. Live Paystack API transactions and production Vercel env bindings cannot be verified locally and are marked unverifiable.

## 1. Executive Architecture & Vibe-Debt Triage

Kiepie Quad Web sells three supporter rides (`lea` = R20 / $1, `evan` = R200 / $10, `bigben` = R1000 / $50) via Paystack with server-side pricing (`api/_lib/pricing.js`) and reference-encoded product/currency grammar (`kp-<product>-<currency>-<32hex>`). Webhook HMAC verification, pre-parsed body handling, and `pay/restore.html` hardening are solid. Five P1 issues remain: stored receipts are never revalidated online on boot (`void refs;`) and arbitrary `localStorage` strings unlock vehicles; `initialize`/`verify`/`restore` lack CORS Origin checks, global/per-reference rate limits, and a production guard on `KIEPIE_RATE_DISABLE`; `assertPayMatches` does not bind `tx.reference` or metadata, `verify.js` skips trimming, and `initialize.js` skips server-side `authorization_url` host checks; `MainMenu.gd` still checks retired `donations.get("paypal")` instead of `"kofi"`; and `webhook.js` omits `charge.refunded`/`charge.dispute.resolve`, nested `data.transaction.reference`, and a 64 KiB cap across all body branches.

| Severity Tier | Count | Deduction Weight | Primary Failure Domains |
| :--- | :---: | :--- | :--- |
| **P0 — Critical (Crash / Data Loss / Security / Leak)** | `0` | `-18 pts ea` | None identified |
| **P1 — High (Frame-Budget / Race / Logic Bug)** | `5` | `-8 pts ea` | Client boot revalidation & ref validation (`MainMenu.gd`), Origin/CORS & RL bypass (`http.js`, `initialize/verify/restore.js`), `tx.reference`/metadata binding & redirect URL check (`pricing.js`, `verify.js`, `initialize.js`), retired `paypal` donate lookup (`MainMenu.gd`), webhook event/body-size gaps (`webhook.js`) |
| **P2 — Medium (God File / Split-Brain State / Debt)** | `3` | `-3 pts ea` | `callback.html` outage misclassification & timeout, `start.html` double-submit & fetch error handling, missing HSTS / `X-Frame-Options` / `no-store` on `/pay/start.html` & dead `sessionStorage` write |
| **P3 — Low (Magic Constants / DX / Portability)** | `1` | `-1 pt ea` | Deferred shared KV/DB revocation ledger (plan O8 — honest log-only webhook, no cross-Lambda revocation claimed) |

### High-Risk File Telemetry Hotspots

| File Path | Effective LOC | Est. Cyclomatic Complexity / Branch Density | Silent Catches | Primary Vibe-Debt Signature |
| :--- | :---: | :---: | :---: | :--- |
| `godot/src/ui/MainMenu.gd` | `1040` | `85 / 0.0808` | `2` | God menu script; `void refs;` skips revalidation; stale `paypal` lookup |
| `godot/src/core/Settings.gd` | `435` | `23 / 0.0506` | `1` | God settings autoload; clean v2→v3 legacy migration |
| `api/_lib/http.js` | `186` | `25 / 0.1290` | `0` | Missing CORS helper; unguarded `KIEPIE_RATE_DISABLE` |
| `api/paystack/webhook.js` | `117` | `17 / 0.1368` | `0` | 16 KiB stream cap bypassed on pre-parsed bodies; missing `charge.refunded` |
| `api/paystack/initialize.js` | `83` | `24 / 0.2771` | `0` | No global RL; no `authorization_url` host check |
| `api/_lib/pricing.js` | `74` | `8 / 0.0946` | `0` | `assertPayMatches` omits `tx.reference` & metadata checks |
| `api/paystack/restore.js` | `68` | `16 / 0.2206` | `0` | No CORS; no global/per-ref RL |
| `api/paystack/verify.js` | `60` | `17 / 0.2667` | `0` | No CORS; no trim; no global/per-ref RL |

## 2. The 10-Principal-Engineer Deep Audit

### Lens 1: Systems Architect

- **[P1-4] `MainMenu._pay_update_ui()` Checks Retired `paypal` Key Instead of `kofi`** — `godot/src/ui/MainMenu.gd:L920`
  - **Root Cause Mechanism:** `api/paystack/config.js` publishes `donations: { wise, kofi }` (PayPal was permanently closed), but `MainMenu.gd` still evaluates `donations.get("paypal", "") != "" || donations.get("wise", "") != ""`.
  - **Deterministic Trigger & Failure Mode:** When only `KIEPIE_DONATE_KOFI_URL` is configured, `BtnDonate` stays permanently hidden inside `MenuWindow`.
  - **Surgical Fix Specification:** Change `donations.get("paypal", "")` to `donations.get("kofi", "")`.

### Lens 2: Frame-Budget & Performance

N/A — Audited payment endpoints and HTML pages execute only on user checkout/restore/boot transitions, not inside Godot's 60 Hz frame loop.

### Lens 3: Mathematical, Physics & Algorithmic

N/A — Payment math is exact integer minor-unit equality (`tx.amount === defs.prices[currency]`); no floating-point physics or shader math is in scope.

### Lens 4: Concurrency, Async & Determinism

- **[P2-1] `pay/callback.html` Misclassifies HTTP `502`/`429` as Unconfirmed Payment & Lacks Timeout** — `pay/callback.html:L44-L88`
  - **Root Cause Mechanism:** `fetch('/api/paystack/verify')` omits an `AbortController` timeout and does not check `r.ok` before parsing JSON. A `502`/`429` body `{ ok: false }` falls into the `else` branch displaying `"PAYMENT NOT CONFIRMED"` rather than `"CONNECTION PROBLEM"`.
  - **Deterministic Trigger & Failure Mode:** Transient Paystack outage during redirect return frightens paying buyers into thinking their payment failed, and a stalled fetch hangs on `"CHECKING PAYMENT…"`.
  - **Surgical Fix Specification:** Add a 20 s `AbortController` timeout, throw on `!r.ok || j.ok !== true`, trim `ref` once, and remove dead `sessionStorage.setItem('kiepie_payment', ref)`.

- **[P2-2] `pay/start.html` Missing Double-Submit Guard, Config `!r.ok` Check & Fetch Timeouts** — `pay/start.html:L122-L180`
  - **Root Cause Mechanism:** `start()` and initial `/api/paystack/config` fetch omit `AbortController` timeouts; `/api/paystack/config` omits `r.ok` validation.
  - **Deterministic Trigger & Failure Mode:** Hung network calls keep the pay button disabled or fail without clear status messaging.
  - **Surgical Fix Specification:** Add a `busy` guard + 20 s timeout to `start()`, and 15 s timeout + `if (!r.ok) throw` to the config fetch.

### Lens 5: Memory & Resource Lifecycle

N/A — In-memory `rateLimit` buckets are bounded at 4,096 entries in `api/_lib/http.js` and verified by `api/tests/paystack.test.mjs`; no undisposed listeners/timers or GPU leaks were found in the payment scope.

### Lens 6: Security & Trust-Boundary (Heavy Weight)

- **[P1-1] Stored Receipts Never Revalidated on Boot (`void refs;`) & Unvalidated `localStorage` Refs Unlock Rides** — `godot/src/ui/MainMenu.gd:L653-L680,L755-L785,L830-L890`
  - **Root Cause Mechanism:** `window.__kiepiePayStart()` discards `window.__kiepieSessionRefs` with `void refs;`, so refunded/revoked rides stay unlocked forever on that device. Meanwhile `_pay_merge_ref(pid, ref)` accepts *any* non-empty string in `localStorage.kiepie_purchases_v1` or `purchases/refs` (including `"grandfathered"` even when `Settings.legacy_rides_entitled()` is `false`), unlocking rides without matching the `kp-<pid>-<CURRENCY>-<32hex>` grammar.
  - **Deterministic Trigger & Failure Mode:** Setting `localStorage.setItem('kiepie_purchases_v1', '{"lea":"fake"}')` or `{"lea":"grandfathered"}` on a fresh v3 install unlocks Lea Unicorn permanently; refunded purchases are never revoked on boot.
  - **Surgical Fix Specification:** Add `_pay_is_valid_ref(pid, ref)` checking known `pid`, `Settings.legacy_rides_entitled()` for `"grandfathered"`, and `^kp-<pid>-(ZAR|USD)-[0-9a-f]{32}$` otherwise; revalidate stored non-grandfathered refs in `__kiepiePayStart()` and only revoke on confirmed `r.ok && chk.ok && chk.valid === false`; add `__kiepieRemovePurchases` and handle `revoked` in `_pay_handle_result()`.

- **[P1-2] Missing CORS Origin Checks, Global/Per-Ref Rate Limits & Unguarded `KIEPIE_RATE_DISABLE`** — `api/_lib/http.js:L159`, `api/paystack/initialize.js:L9-L31`, `api/paystack/verify.js:L7-L22`, `api/paystack/restore.js:L14-L28`
  - **Root Cause Mechanism:** None of `initialize`, `verify`, or `restore` enforces `Origin` allowlisting; all three lack global and per-reference caps (and `Retry-After` on `429`); `KIEPIE_RATE_DISABLE === '1'` disables rate limiting even when `VERCEL_ENV === 'production'`.
  - **Deterministic Trigger & Failure Mode:** Cross-origin browser abuse and IP-rotation enumeration against `/api/paystack/{initialize,verify,restore}`.
  - **Surgical Fix Specification:** Add `checkOrigin()` (allowing `siteOrigin(req)`, `https://kiepie-quad-web.vercel.app`, and non-prod localhost) and `sendTooManyRequests()` (`Retry-After: 60`) in `http.js`; guard `KIEPIE_RATE_DISABLE` with `VERCEL_ENV !== 'production'`; add global caps (`init`: 60/min, `verify`: 240/min, `restore`: 100/min) and per-ref caps (`verify`/`restore`: 15/min).

- **[P1-3] Missing `tx.reference` / Metadata Binding, `verify.js` Untrimmed Ref & Unchecked `authorization_url` Host** — `api/_lib/pricing.js:L71-L82`, `api/paystack/verify.js:L34-L66`, `api/paystack/initialize.js:L84-L95`
  - **Root Cause Mechanism:** `assertPayMatches()` does not check `tx.reference === expectedRef` or `tx.metadata.product`/`app`; `verify.js` omits `.trim()` on `body.reference`; `initialize.js` forwards `paystack.data.authorization_url` without verifying `https://checkout.paystack.com` server-side.
  - **Deterministic Trigger & Failure Mode:** Mismatched/cross-app transaction metadata or an untrusted redirect URL returned upstream could pass through the API boundary.
  - **Surgical Fix Specification:** Extend `assertPayMatches(product, currency, tx, expectedRef)` (preserving exact 3 grepped expressions for `verify_payment_pricing.gd`); trim `reference` in `verify.js`; validate `authorization_url` protocol + hostname server-side in `initialize.js`.

- **[P1-5] Webhook Omits `charge.refunded`/`charge.dispute.resolve`, Nested Reference & Pre-Parsed Size Cap** — `api/paystack/webhook.js:L17-L27,L48-L65,L103-L108`
  - **Root Cause Mechanism:** `RELEVANT_EVENTS` omits `charge.refunded` and `charge.dispute.resolve`; reference extraction misses `data.transaction.reference`; `readRawBody` enforces `MAX_BODY_BYTES` only on the raw stream branch (bypassed for pre-parsed `Buffer`/`string`/`object`); `16 KiB` is tight for full dispute payloads.
  - **Deterministic Trigger & Failure Mode:** Large dispute webhooks or `charge.refunded` events are silently dropped/ignored; oversized pre-parsed bodies bypass the cap.
  - **Surgical Fix Specification:** Raise `MAX_BODY_BYTES` to `65536` and enforce across all branches; add `'charge.refunded'` and `'charge.dispute.resolve'`; extract `data.transaction_reference || data.transaction?.reference || data.reference`.

- **[P3-1] Cross-Lambda Revocation Ledger Deferred (Open / Plan O8)** — `api/paystack/webhook.js:L125-L141`
  - **Root Cause Mechanism:** Vercel static hosting has no shared KV/DB store yet; webhook logs refunds honestly with `revoked: false`.
  - **Deterministic Trigger & Failure Mode:** Server-side revocation across Lambda instances awaits Upstash/KV (boot-time Paystack revalidation under `[P1-1]` mitigates client persistence in the interim).
  - **Surgical Fix Specification:** Keep deferred as documented in `AGENTS.md` (plan O8).

### Lens 7: Reliability & Fault Tolerance

- **[P2-3] Missing HSTS, `X-Frame-Options`, `no-store` on `/pay/start.html` & Silent `localStorage` Failure on Callback** — `vercel.json:L4-L28`, `pay/callback.html:L64-L68`
  - **Root Cause Mechanism:** `vercel.json` omits `Strict-Transport-Security`, `X-Frame-Options: DENY`, and `Cache-Control: no-store` for `/pay/start.html`. `pay/callback.html` silently catches `localStorage.setItem('kiepie_pending_payment', ref)` failures and still claims the unlock is ready.
  - **Deterministic Trigger & Failure Mode:** Buyers in strict privacy modes leave `callback.html` without their reference or persisted unlock.
  - **Surgical Fix Specification:** Add HSTS, `X-Frame-Options: DENY`, and `/pay/start.html` `no-store` to `vercel.json`; surface a storage-blocked warning with the copyable `ref` and `/pay/restore.html` link in `callback.html`.

### Lens 8: Type Systems, Schema & Contracts

Covered directly by `[P1-1]` (reference grammar enforcement on client stores), `[P1-3]` (`tx.reference`/`metadata` validation), and `[P1-5]` (size caps across all `readRawBody` types).

### Lens 9: Platform, Viewport & Portability

N/A — Payment HTML pages and `MainMenu` responsive layouts were verified in prior 390×844 / 844×390 / 1280×720 audits (`docs/audits/kiepie-quad-surgical-audit-2026-12-26.md`).

### Lens 10: Cognitive Load & AI Maintainability

`MainMenu.gd` (`1,040` eff LOC) combines menu layout, 3D garage showcase, lobby launching, PWA install, and Paystack FSM in one script; paywall helpers are cleanly prefixed `_pay_*` and well-isolated for targeted editing without breaking the 36-gate contract.

## 3. Existing Test Suite Comparison & Mutation Truth Table

- **Test-to-Code File Ratio:** `4 / 10` (`0.40`)
- **Estimated Mutation Kill Score ($M_{\text{kill}}$):** **`62.5%`** (`20 / 32` mutants killed across `8` critical Paystack modules; `241` `assert.*`/`_check()` assertions)

| Implementation Module | Critical Functions / Branches | Paired Test File | Pathologies Detected | Mental Mutants Killed (`M1-M4`) | High-Priority Missing Assertions |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `api/_lib/pricing.js` | `assertPayMatches()`, `parseReference()` | `api/tests/paystack.test.mjs` | Missing Ref/Meta | `3/4 (75%)` | `tx.reference` & `metadata` mismatch |
| `api/_lib/http.js` | `rateLimit()`, `clientIp()`, `readJsonBody()` | `api/tests/paystack.test.mjs` | Missing Origin/Prod Guard | `3/4 (75%)` | `KIEPIE_RATE_DISABLE` ignored in prod; `checkOrigin` |
| `api/paystack/initialize.js` | handler | `api/tests/paystack.test.mjs` | Happy-Path Redirect | `2/4 (50%)` | CORS 403, global RL, non-`checkout.paystack.com` URL |
| `api/paystack/verify.js` | handler | `api/tests/paystack.test.mjs` | Missing Trim/CORS | `2/4 (50%)` | CORS 403, whitespace trim, per-ref RL |
| `api/paystack/restore.js` | handler | `api/tests/paystack.test.mjs` | Missing CORS/RL | `3/4 (75%)` | CORS 403, global/per-ref RL |
| `api/paystack/webhook.js` | `webhookHandler()`, `readRawBody()` | `api/tests/paystack.test.mjs` | Pre-Parsed Size Gap | `2/4 (50%)` | `charge.refunded`, nested `data.transaction.reference`, >64 KiB pre-parsed |
| `pay/callback.html` | inline script | `api/tests/paystack.test.mjs` | Happy-Path `r.ok` | `2/4 (50%)` | HTTP 502 misclassification, blocked `localStorage` |
| `godot/src/ui/MainMenu.gd` | `_pay_merge_ref()`, `_pay_update_ui()`, `_pay_handle_result()` | `godot/tools/verify_payment_pricing.gd` | Stale `paypal` Fixture | `3/4 (75%)` | Invalid ref rejection, fresh `grandfathered` rejection, `revoked` handling, `kofi` button |

### Why Existing Tests Missed Discovered P1 Defects

- **P1-1:** `verify_payment_pricing.gd` never seeded an invalid ref or a `"grandfathered"` claim with `legacy_rides = false`, and never passed a `"revoked"` array to `_pay_handle_result()`.
- **P1-2:** `api/tests/paystack.test.mjs` never sent disallowed `Origin` headers or tested `KIEPIE_RATE_DISABLE=1` under `VERCEL_ENV=production`.
- **P1-3:** No test passed mismatched `tx.reference`, foreign `metadata`, untrimmed whitespace to `verify.js`, or a non-Paystack `authorization_url` from upstream.
- **P1-4:** `verify_payment_pricing.gd` mirrored the stale `"paypal": ""` key in its mock fixture.
- **P1-5:** Webhook tests only sent small `refund.processed` payloads with flat `reference`/`transaction_reference`.

### Minimal Viable Test Harness (MVTH) Specifications

1. **Tier 1 (`api/tests/paystack.test.mjs`):** Origin 403/preflight, `VERCEL_ENV=production` RL guard, `Retry-After`, `tx.reference`/metadata mismatch, `authorization_url` host check, `charge.refunded`/`charge.dispute.create` + nested ref + 64 KiB pre-parsed cap, `callback.html` 502/storage failure, `start.html` non-OK config.
2. **Tier 2 (`godot/tools/verify_payment_pricing.gd`):** `kofi` visibility, invalid ref rejection, fresh-v3 `grandfathered` rejection, and `revoked` array cleanup + vehicle snapback.

## 4. Surgical Refactoring Blueprints (Zero-Mutation Drafts)

### Refactor R1: Receipt Revalidation & Strict Ref Grammar in `MainMenu.gd`

- **Target Scope:** `godot/src/ui/MainMenu.gd:L653-L680,L755-L785,L830-L890`
- **Engineering ROI:** Closes client-side `localStorage` forgery and enables automatic boot-time revocation for refunded receipts while staying offline-safe.

**Current Pattern (Audited Code):**

```gdscript
func _pay_merge_ref(pid: String, ref: String) -> bool:
	if pid == "" or ref == "":
		return false
	_unlocked[pid] = true
```

**Target Pattern (Surgical Blueprint):**

```gdscript
func _pay_is_valid_ref(pid: String, ref: String) -> bool:
	if not PRODUCT_BY_VEHICLE.values().has(pid):
		return false
	if ref == "grandfathered":
		return Settings.legacy_rides_entitled()
	var re := RegEx.new()
	re.compile("^kp-" + pid + "-(ZAR|USD)-[0-9a-f]{32}$")
	return re.search(ref) != null
```

## 5. Phased Execution Roadmap & Scoped Agent Prompts

1. **Phase 1 — Server Trust Boundary & Webhook Hardening (`P1-2`, `P1-3`, `P1-5`, `P2-3`)**
2. **Phase 2 — Checkout & Callback UX Fault Tolerance (`P2-1`, `P2-2`, `P2-3`)**
3. **Phase 3 — Godot Entitlement Revalidation, Validation & Ko-fi Fix + Web Re-Export (`P1-1`, `P1-4`)**

### Copy-Paste Surgical Prompts for Coding Agents

> **Prompt P1-1 (`godot/src/ui/MainMenu.gd`, `godot/tools/verify_payment_pricing.gd`):**
> "Add `_pay_is_valid_ref`, revalidate stored non-grandfathered refs in `__kiepiePayStart`, revoke only on confirmed `valid === false`, erase revoked refs from Settings + `localStorage`, switch `donations.get('paypal')` to `donations.get('kofi')`, and add failing-first assertions in `verify_payment_pricing.gd`."
