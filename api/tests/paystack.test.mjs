// Tier-1 payment gate: zero dependencies, node:test + node:assert only.
// Run from the repo root: node --test api/tests/paystack.test.mjs

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { EventEmitter } from 'node:events';
import { Readable } from 'node:stream';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const http = require('../_lib/http.js');
const pricing = require('../_lib/pricing.js');
const initialize = require('../paystack/initialize.js');
const config = require('../paystack/config.js');
const verify = require('../paystack/verify.js');
const restore = require('../paystack/restore.js');
const webhook = require('../paystack/webhook.js');
const paystackDir = path.dirname(fileURLToPath(new URL('../paystack/initialize.js', import.meta.url)));
const apiPkgPath = fileURLToPath(new URL('../package.json', import.meta.url));
const startHtmlPath = fileURLToPath(new URL('../../pay/start.html', import.meta.url));

function restoreEnv(name, value) {
	if (value === undefined) delete process.env[name];
	else process.env[name] = value;
}

function mockRes() {
	return {
		statusCode: 200,
		headers: {},
		setHeader(k, v) { this.headers[k] = v; },
		end(body) { this.body = body; },
	};
}

test('every api/paystack/*.js loads and exports a function (zero .cjs, CommonJS api/package.json)', () => {
	const cjsFiles = fs.readdirSync(paystackDir).filter((f) => f.endsWith('.cjs'));
	assert.deepEqual(cjsFiles, [], 'Vercel ignores .cjs functions; use .js');
	const pkg = JSON.parse(fs.readFileSync(apiPkgPath, 'utf8'));
	assert.equal(pkg.type, 'commonjs');
	const files = fs.readdirSync(paystackDir).filter((f) => f.endsWith('.js')).sort();
	assert.deepEqual(files, ['config.js', 'initialize.js', 'restore.js', 'verify.js', 'webhook.js']);
	for (const file of files) {
		const mod = require(path.join(paystackDir, file));
		assert.equal(typeof mod, 'function', file + ' must export a Vercel handler function');
	}
	assert.deepEqual(webhook.config, { api: { bodyParser: false } });
	assert.equal(typeof webhook.computeHmac, 'function');
	assert.equal(typeof webhook.verifyHmac, 'function');
});

test('readJsonBody: raw stream', async () => {
	const req = Readable.from([Buffer.from('{"product":"lea","currency":"ZAR"}')]);
	assert.deepEqual(await http.readJsonBody(req, 1024), { product: 'lea', currency: 'ZAR' });
});

test('readJsonBody: Vercel pre-parsed req.body with readableEnded=true', async () => {
	const objectBody = { product: 'bigben' };
	const req = {
		body: objectBody,
		readableEnded: true,
		on() { throw new Error('must not attach stream listeners to a consumed body'); },
	};
	assert.equal(await http.readJsonBody(req, 1024), objectBody);
	const stringReq = { body: '{"a":1}', readableEnded: true };
	assert.deepEqual(await http.readJsonBody(stringReq, 1024), { a: 1 });
	const bufferReq = { body: Buffer.from('{"b":2}'), readableEnded: true };
	assert.deepEqual(await http.readJsonBody(bufferReq, 1024), { b: 2 });
});

test('readJsonBody: >maxBytes rejects TOO_LARGE exactly once even if destroy emits an error', async () => {
	let destroys = 0;
	const req = new EventEmitter();
	req.destroy = () => {
		destroys += 1;
		req.emit('error', new Error('destroyed'));
	};
	let rejections = 0;
	const promise = http.readJsonBody(req, 4).catch((e) => { rejections += 1; return e; });
	req.emit('data', Buffer.from('12345'));
	const err = await promise;
	assert.equal(err.code, 'TOO_LARGE');
	assert.equal(destroys, 1);
	assert.equal(rejections, 1);
	// Pre-parsed branches enforce the same byte cap.
	await assert.rejects(
		() => http.readJsonBody({ body: 'x'.repeat(65) }, 64),
		(e) => e.code === 'TOO_LARGE',
	);
	await assert.rejects(
		() => http.readJsonBody({ body: { blob: 'x'.repeat(64) } }, 8),
		(e) => e.code === 'TOO_LARGE',
	);
});

test('readJsonBody: invalid JSON rejects BAD_JSON', async () => {
	await assert.rejects(
		() => http.readJsonBody({ body: '{not json' }, 1024),
		(e) => e.code === 'BAD_JSON',
	);
	await assert.rejects(
		() => http.readJsonBody(Readable.from([Buffer.from('{not json')]), 1024),
		(e) => e.code === 'BAD_JSON',
	);
});

test('readJsonBody: empty body resolves {}', async () => {
	assert.deepEqual(await http.readJsonBody({ readableEnded: true }, 1024), {});
	assert.deepEqual(await http.readJsonBody({ body: '' }, 1024), {});
	assert.deepEqual(await http.readJsonBody(Readable.from([]), 1024), {});
});

test('rateLimit: 5000 distinct IPs stay within the 4096-bucket high-water mark', () => {
	const before = process.env.KIEPIE_RATE_DISABLE;
	delete process.env.KIEPIE_RATE_DISABLE;
	try {
		for (let i = 0; i < 5000; i += 1) http.rateLimit('203.0.113.test-' + i, 'init', 10, 60000);
		assert.ok(http._buckets.size > 0, 'limiter must actually record buckets');
		assert.ok(http._buckets.size <= 4096, 'limiter grew to ' + http._buckets.size + ' buckets');
	} finally {
		restoreEnv('KIEPIE_RATE_DISABLE', before);
	}
});

test('clientIp: authoritative headers win over spoofed x-forwarded-for[0]', () => {
	const spoof = '9.9.9.9, 8.8.8.8';
	assert.equal(http.clientIp({ headers: {
		'x-real-ip': '1.2.3.4',
		'x-vercel-forwarded-for': '203.0.113.9, 198.51.100.2',
		'x-forwarded-for': spoof,
		socket: {},
	} }), '1.2.3.4');
	assert.equal(http.clientIp({ headers: {
		'x-vercel-forwarded-for': '203.0.113.9, 198.51.100.2',
		'x-forwarded-for': spoof,
	} }), '198.51.100.2');
	assert.equal(http.clientIp({ headers: { 'x-forwarded-for': spoof } }), '8.8.8.8');
	assert.equal(http.clientIp({ headers: {}, socket: { remoteAddress: '127.0.0.1' } }), '127.0.0.1');
	assert.equal(http.clientIp({ headers: {} }), 'unknown');
});

test('siteOrigin: rejects spoofed X-Forwarded-Host / X-Forwarded-Proto', () => {
	const prevEnv = process.env.KIEPIE_SITE_ORIGIN;
	delete process.env.KIEPIE_SITE_ORIGIN;
	try {
		assert.equal(pricing.siteOrigin({ headers: {
			host: 'evil.example',
			'x-forwarded-host': 'attacker.example',
			'x-forwarded-proto': 'http',
		} }), '');
		assert.equal(pricing.siteOrigin({ headers: {
			'x-forwarded-host': 'attacker.example',
			'x-forwarded-proto': 'https',
		} }), '');
		assert.equal(pricing.siteOrigin({ headers: { host: 'KIEPIE-QUAD-WEB.VERCEL.APP' } }),
			'https://kiepie-quad-web.vercel.app');
		process.env.KIEPIE_SITE_ORIGIN = 'https://custom.example';
		assert.equal(pricing.siteOrigin({ headers: { 'x-forwarded-host': 'evil.example' } }),
			'https://custom.example');
		process.env.KIEPIE_SITE_ORIGIN = 'javascript:alert(1)';
		assert.equal(pricing.siteOrigin({ headers: { host: 'kiepie-quad-web.vercel.app' } }),
			'https://kiepie-quad-web.vercel.app');
	} finally {
		restoreEnv('KIEPIE_SITE_ORIGIN', prevEnv);
	}
});

test('initialize: PAYWALL_ENABLED=0 short-circuits with 503 before rate limiting', async () => {
	const prevEnabled = process.env.PAYWALL_ENABLED;
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	process.env.PAYWALL_ENABLED = '0';
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	try {
		const before = http._buckets.size;
		const res = mockRes();
		await initialize({ method: 'POST', headers: {}, body: {} }, res);
		assert.equal(res.statusCode, 503);
		assert.equal(JSON.parse(res.body).ok, false);
		assert.equal(http._buckets.size, before, 'kill switch must not consume rate-limit slots');
	} finally {
		restoreEnv('PAYWALL_ENABLED', prevEnabled);
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
	}
});

test('config: never exposes a webhook field and drops non-HTTPS donation URLs', async () => {
	const keys = ['KIEPIE_WEBHOOK_URL', 'KIEPIE_DONATE_KOFI_URL', 'KIEPIE_DONATE_WISE_URL'];
	const saved = keys.map((k) => process.env[k]);
	process.env.KIEPIE_WEBHOOK_URL = 'https://attacker.example/hook';
	process.env.KIEPIE_DONATE_KOFI_URL = 'javascript:alert(1)';
	process.env.KIEPIE_DONATE_WISE_URL = 'https://wise.example/donate';
	try {
		const res = mockRes();
		await config({ method: 'GET' }, res);
		const j = JSON.parse(res.body);
		assert.equal(res.statusCode, 200);
		assert.deepEqual(Object.keys(j.donations).sort(), ['kofi', 'wise']);
		assert.ok(!JSON.stringify(j).includes('attacker.example'));
		assert.ok(!('paypal' in j.donations), 'retired PayPal rail must not be published');
		assert.equal(j.donations.kofi, '');
		assert.equal(j.donations.wise, 'https://wise.example/donate');
	} finally {
		keys.forEach((k, i) => restoreEnv(k, saved[i]));
	}
});

test('webhook: HMAC helpers reject missing/malformed signatures without throwing', () => {
	const prev = process.env.PAYSTACK_SECRET_KEY;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	try {
		const raw = '{"event":"refund.processed"}';
		const sig = webhook.computeHmac(raw);
		assert.match(sig, /^[0-9a-f]{128}$/);
		assert.equal(webhook.verifyHmac(raw, sig), true);
		for (const bad of [undefined, null, '', 'abc', 'z'.repeat(128), sig.slice(1), sig + 'a']) {
			assert.equal(webhook.verifyHmac(raw, bad), false, 'bad signature must be false: ' + bad);
		}
		delete process.env.PAYSTACK_SECRET_KEY;
		assert.equal(webhook.computeHmac(raw), null);
		assert.equal(webhook.verifyHmac(raw, sig), false);
	} finally {
		restoreEnv('PAYSTACK_SECRET_KEY', prev);
	}
});

test('webhook: verifies raw body, reads data.reference and allowlists events', async () => {
	const prev = process.env.PAYSTACK_SECRET_KEY;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	try {
		const ref = 'kp-lea-ZAR-' + 'b'.repeat(32);
		const body = JSON.stringify({ event: 'refund.processed', data: { reference: ref } });
		const res = mockRes();
		await webhook({ method: 'POST', headers: { 'x-paystack-signature': webhook.computeHmac(body) }, body }, res);
		assert.equal(res.statusCode, 200);
		const j = JSON.parse(res.body);
		assert.equal(j.ok, true);
		assert.equal(j.reference, ref);
		assert.equal(j.event, 'refund.processed');
		assert.equal(j.revoked, false);
		assert.equal(j.action, 'logged');

		const ignoredBody = JSON.stringify({ event: 'charge.success', data: { reference: ref } });
		const ignoredRes = mockRes();
		await webhook({ method: 'POST', headers: {
			'x-paystack-signature': webhook.computeHmac(ignoredBody),
		}, body: ignoredBody }, ignoredRes);
		assert.equal(ignoredRes.statusCode, 200);
		assert.equal(JSON.parse(ignoredRes.body).ignored, true);

		const badRes = mockRes();
		await webhook({ method: 'POST', headers: { 'x-paystack-signature': 'deadbeef' }, body }, badRes);
		assert.equal(badRes.statusCode, 401);

		const txRefBody = JSON.stringify({ event: 'refund.processed', data: { transaction_reference: ref } });
		const txRefRes = mockRes();
		await webhook({ method: 'POST', headers: { 'x-paystack-signature': webhook.computeHmac(txRefBody) }, body: txRefBody }, txRefRes);
		assert.equal(txRefRes.statusCode, 200);
		assert.equal(JSON.parse(txRefRes.body).reference, ref);
		assert.equal(txRefRes.headers['X-Content-Type-Options'], 'nosniff');
	} finally {
		restoreEnv('PAYSTACK_SECRET_KEY', prev);
	}
});

test('sendJson sets X-Content-Type-Options: nosniff', () => {
	const res = mockRes();
	http.sendJson(res, 200, { ok: true });
	assert.equal(res.headers['X-Content-Type-Options'], 'nosniff');
});

test('initialize: returns 400 with ZAR guidance when Paystack rejects unsupported currency', async () => {
	const prevEnabled = process.env.PAYWALL_ENABLED;
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	delete process.env.PAYWALL_ENABLED;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	globalThis.fetch = async () => ({
		json: async () => ({ status: false, message: 'Currency not supported by merchant' }),
	});
	try {
		const res = mockRes();
		await initialize({
			method: 'POST',
			headers: { host: 'kiepie-quad-web.vercel.app' },
			body: { product: 'lea', currency: 'USD' },
		}, res);
		assert.equal(res.statusCode, 400);
		const j = JSON.parse(res.body);
		assert.equal(j.ok, false);
		assert.match(j.error, /ZAR/);
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYWALL_ENABLED', prevEnabled);
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('hasUsableSecret rejects [SENSITIVE] placeholder across config/initialize/verify/restore/webhook', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevEnabled = process.env.PAYWALL_ENABLED;
	process.env.PAYSTACK_SECRET_KEY = '[SENSITIVE]';
	delete process.env.PAYWALL_ENABLED;
	try {
		assert.equal(http.hasUsableSecret('[SENSITIVE]'), false);
		assert.equal(http.hasUsableSecret('short'), false);
		assert.equal(http.hasUsableSecret('sk_live_' + 'a'.repeat(40)), true);

		const cfgRes = mockRes();
		await config({ method: 'GET' }, cfgRes);
		assert.equal(cfgRes.statusCode, 200);
		assert.equal(JSON.parse(cfgRes.body).enabled, false);

		for (const handler of [initialize, verify, restore, webhook]) {
			const res = mockRes();
			await handler({ method: 'POST', headers: {}, body: {} }, res);
			assert.equal(res.statusCode, 503);
		}
	} finally {
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('PAYWALL_ENABLED', prevEnabled);
	}
});

test('pay/start.html: product cards select lea/bigben in a DOM stub', async () => {
	const html = fs.readFileSync(startHtmlPath, 'utf8');
	assert.match(html, /<div id="products" role="radiogroup"/);
	const match = html.match(/<script>([\s\S]*?)<\/script>/);
	assert.ok(match, 'start.html must carry an inline script');

	function makeEl(tag) {
		const el = {
			tag,
			children: [],
			attrs: {},
			handlers: {},
			className: '',
			tabIndex: 0,
			disabled: false,
			hidden: false,
			value: '',
			href: '',
			_text: '',
			setAttribute(k, v) { this.attrs[k] = String(v); },
			getAttribute(k) { return this.attrs[k]; },
			addEventListener(type, fn) { (this.handlers[type] || (this.handlers[type] = [])).push(fn); },
			appendChild(child) { this.children.push(child); return child; },
			dispatch(type, ev = {}) { for (const fn of this.handlers[type] || []) fn(ev); },
		};
		Object.defineProperty(el, 'textContent', {
			get() { return this._text; },
			set(v) { this._text = String(v); this.children.length = 0; },
		});
		return el;
	}

	const ids = ['products', 'currow', 'go', 'email', 'err', 'note', 'don', 'donlinks', 'donnote'];
	const byId = Object.fromEntries(ids.map((id) => [id, makeEl(id)]));
	const documentStub = {
		getElementById(id) { return byId[id] || (byId[id] = makeEl(id)); },
		createElement(tag) { return makeEl(tag); },
	};
	const cfgPayload = {
		ok: true,
		enabled: true,
		note: 'supporter note',
		currencies: ['ZAR', 'USD'],
		products: {
			lea: { label: 'Lea Unicorn', prices: { ZAR: 2000, USD: 100 } },
			bigben: { label: 'Big Ben', prices: { ZAR: 100000, USD: 5000 } },
		},
		donations: { kofi: 'https://ko-fi.example/tip', wise: 'javascript:alert(1)' },
	};
	const fetchStub = async (url) => ({
		json: async () => (url === '/api/paystack/config' ? cfgPayload : { ok: false }),
	});
	const windowStub = { location: { search: '' } };
	const ctx = vm.createContext({
		window: windowStub,
		document: documentStub,
		fetch: fetchStub,
		URLSearchParams,
		console,
	});

	// Inject a pure observer into the IIFE so sel/cur can be asserted directly.
	const marker = '})();';
	const at = match[1].lastIndexOf(marker);
	assert.ok(at >= 0, 'inline script must end with the IIFE invocation');
	const instrumented = match[1].slice(0, at)
		+ 'window.__payState = function () { return { sel: sel, cur: cur }; };\n'
		+ match[1].slice(at);
	vm.runInContext(instrumented, ctx);
	await new Promise((resolve) => setImmediate(resolve));

	assert.equal(ctx.window.__payState().sel, null);
	assert.equal(byId.go.disabled, true);
	const cards = byId.products.children;
	assert.equal(cards.length, 2);
	assert.equal(cards[0].getAttribute('role'), 'radio');

	cards[0].dispatch('click');
	assert.equal(ctx.window.__payState().sel, 'lea');
	assert.equal(byId.go.disabled, false);
	assert.equal(byId.products.children[0].getAttribute('aria-checked'), 'true');

	byId.products.children[1].dispatch('click');
	assert.equal(ctx.window.__payState().sel, 'bigben');
	assert.equal(byId.go.disabled, false);
	assert.equal(byId.products.children[1].getAttribute('aria-checked'), 'true');

	// Donation links: only the https:// URL is published.
	assert.equal(byId.donlinks.children.length, 1);
	assert.equal(byId.donlinks.children[0].href, 'https://ko-fi.example/tip');

	// Radiogroup keyboard navigation: ArrowDown cycles selection to bigben.
	byId.products.children[0].dispatch('keydown', { key: 'ArrowDown', preventDefault() {} });
	assert.equal(ctx.window.__payState().sel, 'bigben');
	assert.equal(byId.products.children[1].getAttribute('aria-checked'), 'true');
});

test('readJsonBody normalizes JSON array payloads to {}', async () => {
	const rawReq = Readable.from([Buffer.from('[1,2,3]')]);
	assert.deepEqual(await http.readJsonBody(rawReq), {});
	const parsedReq = { body: ['a', 'b'], readableEnded: true };
	assert.deepEqual(await http.readJsonBody(parsedReq), {});
});

test('pay/callback.html reveals #act back link on missing reference and failure', async () => {
	const html = fs.readFileSync(fileURLToPath(new URL('../../pay/callback.html', import.meta.url)), 'utf8');
	const match = html.match(/<script>([\s\S]*?)<\/script>/);
	assert.ok(match, 'callback.html must contain an inline <script>');

	function runCallback(search, fetchImpl) {
		const byId = {};
		const getEl = (id) => byId[id] || (byId[id] = { id, hidden: id === 'act' || id === 'retry' || id === 'note', textContent: '' });
		const ctx = vm.createContext({
			window: { location: { search } },
			history: { replaceState() {} },
			document: { getElementById: getEl },
			fetch: fetchImpl,
			URLSearchParams,
			console,
		});
		vm.runInContext(match[1], ctx);
		return byId;
	}

	const noRef = runCallback('', async () => ({ json: async () => ({}) }));
	assert.equal(noRef.act.hidden, false);

	const unconfirmed = runCallback('?reference=kp-lea-ZAR-' + 'a'.repeat(32), async () => ({
		json: async () => ({ ok: true, valid: false }),
	}));
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(unconfirmed.act.hidden, false);
	assert.equal(unconfirmed.retry.hidden, false);

	const netErr = runCallback('?reference=kp-lea-ZAR-' + 'b'.repeat(32), async () => {
		throw new Error('offline');
	});
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(netErr.act.hidden, false);
	assert.equal(netErr.retry.hidden, false);
});

test('evan product: Evan the Skeleton is a $10 (R200) supporter unlock with its own reference grammar', () => {
	const p = pricing.PRODUCTS.evan;
	assert.ok(p, 'evan product exists');
	assert.equal(p.vehicle, 'EvanSkeleton');
	assert.equal(p.prices.USD, 1000, '$10 in minor units');
	assert.equal(p.prices.ZAR, 20000, 'R200 in minor units');

	const ref = pricing.mintReference('evan', 'USD');
	const parsed = pricing.parseReference(ref);
	assert.equal(parsed.product, 'evan');
	assert.equal(parsed.currency, 'USD');

	// One shared assertion: success + exact amount + exact currency only.
	assert.equal(pricing.assertPayMatches('evan', 'USD', { status: 'success', amount: 1000, currency: 'USD' }), true);
	assert.equal(pricing.assertPayMatches('evan', 'USD', { status: 'success', amount: 100, currency: 'USD' }), false);
	assert.equal(pricing.assertPayMatches('evan', 'ZAR', { status: 'success', amount: 1000, currency: 'ZAR' }), false);
});

test('restore: re-verifies a paid receipt reference and returns the vehicle to re-grant', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	const ref = 'kp-evan-USD-' + 'c'.repeat(32);
	let calledUrl = '';
	globalThis.fetch = async (url) => {
		calledUrl = String(url);
		return {
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 1000, currency: 'USD', reference: ref },
			}),
		};
	};
	try {
		const res = mockRes();
		await restore({ method: 'POST', headers: {}, body: { reference: ref } }, res);
		assert.equal(res.statusCode, 200);
		const j = JSON.parse(res.body);
		assert.equal(j.ok, true);
		assert.equal(j.valid, true);
		assert.equal(j.product, 'evan');
		assert.equal(j.vehicle, 'EvanSkeleton');
		assert.equal(j.label, 'Evan the Skeleton');
		assert.equal(j.reference, ref);
		assert.match(calledUrl, /\/transaction\/verify\/kp-evan-USD-c{32}$/);

		// Wrong amount for the encoded product/currency must not restore.
		globalThis.fetch = async () => ({
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 100, currency: 'USD', reference: ref },
			}),
		});
		const badRes = mockRes();
		await restore({ method: 'POST', headers: {}, body: { reference: ref } }, badRes);
		assert.equal(badRes.statusCode, 200);
		assert.equal(JSON.parse(badRes.body).valid, false);
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('restore: rejects unknown reference grammar without calling Paystack; non-POST is 405', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	let fetched = false;
	globalThis.fetch = async () => { fetched = true; return { json: async () => ({}) }; };
	try {
		const res = mockRes();
		await restore({ method: 'POST', headers: {}, body: { reference: 'not-a-reference' } }, res);
		assert.equal(res.statusCode, 200);
		assert.equal(JSON.parse(res.body).valid, false);
		assert.equal(fetched, false);

		const methodRes = mockRes();
		await restore({ method: 'GET', headers: {} }, methodRes);
		assert.equal(methodRes.statusCode, 405);
		assert.equal(methodRes.headers.Allow, 'POST');
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('pay/restore.html: validates the reference, calls restore endpoint and writes the durable mirror', () => {
	const html = fs.readFileSync(fileURLToPath(new URL('../../pay/restore.html', import.meta.url)), 'utf8');
	assert.match(html, /\/api\/paystack\/restore/);
	assert.match(html, /kiepie_purchases_v1/);
	assert.match(html, /kp-\(lea\|bigben\|evan\)-\(ZAR\|USD\)/);
	assert.match(html, /localStorage\.setItem/);
});

test('pay/restore.html: valid receipt reference restores into localStorage and survives a mixed-case paste', async () => {
	const html = fs.readFileSync(fileURLToPath(new URL('../../pay/restore.html', import.meta.url)), 'utf8');
	const match = html.match(/<script>([\s\S]*?)<\/script>/);
	assert.ok(match, 'restore.html must contain an inline <script>');
	const ref = 'kp-evan-ZAR-' + 'a'.repeat(32);
	const store = {};
	const byId = {};
	const makeEl = (id) => ({
		id,
		value: '',
		textContent: '',
		hidden: id === 'back',
		disabled: false,
		handlers: {},
		addEventListener(type, fn) { (this.handlers[type] || (this.handlers[type] = [])).push(fn); },
	});
	const getEl = (id) => byId[id] || (byId[id] = makeEl(id));
	let fetchBody = null;
	const ctx = vm.createContext({
		window: {
			localStorage: {
				getItem: (k) => (k in store ? store[k] : null),
				setItem: (k, v) => { store[k] = String(v); },
			},
		},
		document: { getElementById: getEl },
		fetch: async (url, opts) => {
			fetchBody = { url, body: JSON.parse(opts.body) };
			return { ok: true, json: async () => ({ ok: true, valid: true, product: 'evan', reference: ref }) };
		},
		JSON,
		console,
	});
	vm.runInContext(match[1], ctx);
	// Mixed-case paste (receipt copy) must normalise to canonical grammar.
	byId.reference.value = 'KP-EVAN-zar-' + 'A'.repeat(32);
	byId.go.handlers.click[0]();
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(fetchBody.url, '/api/paystack/restore');
	assert.equal(fetchBody.body.reference, ref);
	assert.match(store.kiepie_purchases_v1 || '', new RegExp(ref));
	assert.equal(JSON.parse(store.kiepie_purchases_v1).evan, ref);
	assert.equal(byId.back.hidden, false);
	assert.match(byId.ok.textContent, /EVAN THE SKELETON/);
});

test('restore: refunded or disputed transactions (status reversed / reversal pending) never restore', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	const ref = 'kp-evan-ZAR-' + 'd'.repeat(32);
	try {
		for (const status of ['reversed', 'reversal pending']) {
			globalThis.fetch = async () => ({
				json: async () => ({ status: true, data: { status, amount: 20000, currency: 'ZAR', reference: ref } }),
			});
			const res = mockRes();
			await restore({ method: 'POST', headers: {}, body: { reference: ref } }, res);
			assert.equal(res.statusCode, 200);
			assert.equal(JSON.parse(res.body).valid, false, status + ' must not restore');
		}
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('restore/verify: transient Paystack 429/5xx answer 502 (not "payment not found"); unknown reference stays invalid', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	const ref = 'kp-evan-ZAR-' + 'e'.repeat(32);
	try {
		for (const code of [429, 500, 503]) {
			globalThis.fetch = async () => ({
				status: code,
				json: async () => ({ status: false, message: 'upstream error' }),
			});
			const res = mockRes();
			await restore({ method: 'POST', headers: {}, body: { reference: ref } }, res);
			assert.equal(res.statusCode, 502, 'HTTP ' + code + ' must surface as a transient 502');
			assert.equal(JSON.parse(res.body).ok, false);
		}
		// Paystack answers an unknown reference with 400 {status:false}: that is
		// a legitimately invalid receipt, not an outage.
		globalThis.fetch = async () => ({
			status: 400,
			json: async () => ({ status: false, message: 'Transaction reference not found' }),
		});
		const notFound = mockRes();
		await restore({ method: 'POST', headers: {}, body: { reference: ref } }, notFound);
		assert.equal(notFound.statusCode, 200);
		assert.equal(JSON.parse(notFound.body).valid, false);

		// verify.js shares the same transient-error handling.
		globalThis.fetch = async () => ({ status: 500, json: async () => ({ status: false }) });
		const vres = mockRes();
		await verify({ method: 'POST', headers: {}, body: { reference: ref } }, vres);
		assert.equal(vres.statusCode, 502);
		assert.equal(JSON.parse(vres.body).ok, false);
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('pay/restore.html: reports a blocked localStorage write instead of claiming success', async () => {
	const html = fs.readFileSync(fileURLToPath(new URL('../../pay/restore.html', import.meta.url)), 'utf8');
	const match = html.match(/<script>([\s\S]*?)<\/script>/);
	assert.ok(match, 'restore.html must contain an inline <script>');
	const ref = 'kp-lea-ZAR-' + 'b'.repeat(32);
	const byId = {};
	const makeEl = (id) => ({
		id,
		value: '',
		textContent: '',
		hidden: id === 'back',
		disabled: false,
		handlers: {},
		addEventListener(type, fn) { (this.handlers[type] || (this.handlers[type] = [])).push(fn); },
	});
	const getEl = (id) => byId[id] || (byId[id] = makeEl(id));
	const ctx = vm.createContext({
		window: {
			localStorage: {
				getItem: () => null,
				setItem: () => { throw new Error('QuotaExceededError'); },
			},
		},
		document: { getElementById: getEl },
		fetch: async () => ({ ok: true, json: async () => ({ ok: true, valid: true, product: 'lea', reference: ref }) }),
		JSON,
		console,
	});
	vm.runInContext(match[1], ctx);
	byId.reference.value = ref;
	byId.go.handlers.click[0]();
	await new Promise((resolve) => setImmediate(resolve));
	assert.match(byId.err.textContent, /blocked saving the unlock/);
	assert.equal(byId.ok.textContent, '');
	assert.ok(!byId.back || byId.back.hidden === true, 'BACK TO THE GAME link must stay hidden');
	assert.equal(byId.go.disabled, false);
});

test('P1-2/P1-3/P1-5: origin allowlist, prod rate-limit guard, tx reference/metadata binding, redirect host check, and webhook hardening', async () => {
	const saved = {
		PAYSTACK_SECRET_KEY: process.env.PAYSTACK_SECRET_KEY,
		PAYWALL_ENABLED: process.env.PAYWALL_ENABLED,
		KIEPIE_RATE_DISABLE: process.env.KIEPIE_RATE_DISABLE,
		VERCEL_ENV: process.env.VERCEL_ENV,
		KIEPIE_SITE_ORIGIN: process.env.KIEPIE_SITE_ORIGIN,
	};
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret-key-12345';
	delete process.env.PAYWALL_ENABLED;
	process.env.KIEPIE_SITE_ORIGIN = 'https://kiepie-quad-web.vercel.app';
	try {
		// 1. Disallowed Origin rejected with 403 and no ACAO header across initialize, verify, restore
		for (const handler of [initialize, verify, restore]) {
			const res = mockRes();
			await handler({
				method: 'POST',
				headers: { host: 'kiepie-quad-web.vercel.app', origin: 'https://evil.example' },
				body: {},
			}, res);
			assert.equal(res.statusCode, 403);
			assert.equal(res.headers['Access-Control-Allow-Origin'], undefined);
		}
		// Allowlisted Origin reflected with Vary: Origin
		const preflight = mockRes();
		await verify({
			method: 'OPTIONS',
			headers: { host: 'kiepie-quad-web.vercel.app', origin: 'https://kiepie-quad-web.vercel.app' },
		}, preflight);
		assert.equal(preflight.statusCode, 204);
		assert.equal(preflight.headers['Access-Control-Allow-Origin'], 'https://kiepie-quad-web.vercel.app');
		assert.equal(preflight.headers.Vary, 'Origin');

		// 2. KIEPIE_RATE_DISABLE=1 is ignored when VERCEL_ENV=production
		process.env.VERCEL_ENV = 'production';
		process.env.KIEPIE_RATE_DISABLE = '1';
		http._buckets.clear();
		for (let i = 0; i < 10; i += 1) {
			assert.equal(http.rateLimit('198.51.100.42', 'prod_test', 10, 60000), true);
		}
		assert.equal(http.rateLimit('198.51.100.42', 'prod_test', 10, 60000), false);
		delete process.env.VERCEL_ENV;
		process.env.KIEPIE_RATE_DISABLE = '1';

		// 3. assertPayMatches binds tx.reference and tx.metadata.product/app
		const ref = 'kp-lea-ZAR-' + '1'.repeat(32);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: ref,
		}, ref), true);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: 'kp-lea-ZAR-' + '2'.repeat(32),
		}, ref), false);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: ref, metadata: { product: 'bigben' },
		}, ref), false);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: ref, metadata: { app: 'shapekeeper' },
		}, ref), false);

		// verify.js trims whitespace on reference
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 2000, currency: 'ZAR', reference: ref },
			}),
		});
		const trimRes = mockRes();
		await verify({ method: 'POST', headers: {}, body: { reference: `  ${ref}  ` } }, trimRes);
		assert.equal(trimRes.statusCode, 200);
		assert.equal(JSON.parse(trimRes.body).valid, true);

		// 4. initialize rejects non-checkout.paystack.com authorization_url with 502
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { authorization_url: 'https://evil.example/pay' },
			}),
		});
		const badUrlRes = mockRes();
		await initialize({
			method: 'POST',
			headers: { host: 'kiepie-quad-web.vercel.app' },
			body: { product: 'lea', currency: 'ZAR' },
		}, badUrlRes);
		assert.equal(badUrlRes.statusCode, 502);

		// 5. webhook handles charge.refunded, nested data.transaction.reference, and rejects >64KiB pre-parsed body
		const chargeRefBody = JSON.stringify({ event: 'charge.refunded', data: { reference: ref } });
		const chargeRefRes = mockRes();
		await webhook({
			method: 'POST',
			headers: { 'x-paystack-signature': webhook.computeHmac(chargeRefBody) },
			body: chargeRefBody,
		}, chargeRefRes);
		assert.equal(chargeRefRes.statusCode, 200);
		assert.equal(JSON.parse(chargeRefRes.body).action, 'logged');

		const disputeNestedBody = JSON.stringify({
			event: 'charge.dispute.create',
			data: { transaction: { reference: ref } },
		});
		const disputeRes = mockRes();
		await webhook({
			method: 'POST',
			headers: { 'x-paystack-signature': webhook.computeHmac(disputeNestedBody) },
			body: disputeNestedBody,
		}, disputeRes);
		assert.equal(disputeRes.statusCode, 200);
		assert.equal(JSON.parse(disputeRes.body).action, 'logged');
		assert.equal(JSON.parse(disputeRes.body).reference, ref);

		const bigStringRes = mockRes();
		await webhook({
			method: 'POST',
			headers: {},
			body: 'a'.repeat(70000),
		}, bigStringRes);
		assert.equal(bigStringRes.statusCode, 413);
	} finally {
		globalThis.fetch = prevFetch;
		for (const [k, v] of Object.entries(saved)) restoreEnv(k, v);
	}
});

test('P2-1/P2-2/P2-3: pay/callback.html handles 502 and blocked localStorage; pay/start.html handles non-OK config', async () => {
	const cbHtml = fs.readFileSync(fileURLToPath(new URL('../../pay/callback.html', import.meta.url)), 'utf8');
	const cbScript = cbHtml.match(/<script>([\s\S]*?)<\/script>/)[1];
	const ref = 'kp-lea-ZAR-' + 'f'.repeat(32);

	function runCb(fetchImpl, storageImpl) {
		const byId = {};
		const getEl = (id) => byId[id] || (byId[id] = { id, hidden: id === 'act' || id === 'retry' || id === 'note' || id === 'restore', textContent: '' });
		const ctx = vm.createContext({
			window: { location: { search: '?reference=' + ref } },
			localStorage: storageImpl,
			sessionStorage: { setItem() {} },
			history: { replaceState() {} },
			document: { getElementById: getEl },
			fetch: fetchImpl,
			URLSearchParams,
			AbortController,
			setTimeout,
			clearTimeout,
			console,
		});
		vm.runInContext(cbScript, ctx);
		return byId;
	}

	assert.match(cbHtml, /<a id="restore" class="big sec" href="\/pay\/restore\.html" hidden>/);

	const outage = runCb(
		async () => ({ ok: false, status: 502, json: async () => ({ ok: false, error: 'upstream' }) }),
		{ setItem() {} },
	);
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(outage.title.textContent, 'CONNECTION PROBLEM');
	assert.equal(outage.act.hidden, false);
	assert.equal(outage.retry.hidden, false);
	assert.ok(!outage.restore || outage.restore.hidden === true);
	assert.ok(outage.sub.textContent.includes(ref) || outage.help.textContent.includes(ref));

	const blocked = runCb(
		async () => ({ ok: true, status: 200, json: async () => ({ ok: true, valid: true, product: 'lea', vehicle: 'LeaUnicorn' }) }),
		{ setItem() { throw new Error('QuotaExceededError'); } },
	);
	await new Promise((resolve) => setImmediate(resolve));
	assert.ok(!/is ready/i.test(blocked.sub.textContent), 'must not claim ready when localStorage failed');
	assert.equal(blocked.restore.hidden, false, 'clickable /pay/restore.html link must be revealed when save is blocked');
	assert.ok(blocked.sub.textContent.includes(ref) || blocked.help.textContent.includes(ref));
	assert.match(blocked.sub.textContent + ' ' + blocked.help.textContent, /restore/i);

	const startHtml = fs.readFileSync(startHtmlPath, 'utf8');
	const startScript = startHtml.match(/<script>([\s\S]*?)<\/script>/)[1];
	const byId = {};
	const getEl = (id) => byId[id] || (byId[id] = {
		id, value: '', textContent: '', hidden: false, disabled: false, children: [],
		addEventListener() {}, appendChild() {}, setAttribute() {},
	});
	const startCtx = vm.createContext({
		window: { location: { search: '' } },
		document: { getElementById: getEl, createElement: () => getEl('el') },
		fetch: async () => ({ ok: false, status: 503, json: async () => ({ ok: false }) }),
		URLSearchParams,
		AbortController,
		setTimeout,
		clearTimeout,
		console,
	});
	vm.runInContext(startScript, startCtx);
	await new Promise((resolve) => setImmediate(resolve));
	assert.match(byId.note.textContent, /could not reach/i);
});

test('Finding 3: assertPayMatches fails closed when expectedRef is given and tx.reference is missing/invalid', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	const prevRate = process.env.KIEPIE_RATE_DISABLE;
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	process.env.KIEPIE_RATE_DISABLE = '1';
	const ref = 'kp-lea-ZAR-' + '3'.repeat(32);
	try {
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR',
		}, ref), false);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: null,
		}, ref), false);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: '',
		}, ref), false);
		assert.equal(pricing.assertPayMatches('lea', 'ZAR', {
			status: 'success', amount: 2000, currency: 'ZAR', reference: 123,
		}, ref), false);

		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 2000, currency: 'ZAR' },
			}),
		});
		const res = mockRes();
		await verify({ method: 'POST', headers: {}, body: { reference: ref } }, res);
		assert.equal(res.statusCode, 200);
		assert.equal(JSON.parse(res.body).ok, true);
		assert.equal(JSON.parse(res.body).valid, false);
	} finally {
		globalThis.fetch = prevFetch;
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
		restoreEnv('KIEPIE_RATE_DISABLE', prevRate);
	}
});

test('Finding 4/6: rateLimit preserves __global__ buckets under eviction; global/per-ref 429 caps set Retry-After: 60', async () => {
	const saved = {
		PAYSTACK_SECRET_KEY: process.env.PAYSTACK_SECRET_KEY,
		PAYWALL_ENABLED: process.env.PAYWALL_ENABLED,
		KIEPIE_RATE_DISABLE: process.env.KIEPIE_RATE_DISABLE,
		KIEPIE_SITE_ORIGIN: process.env.KIEPIE_SITE_ORIGIN,
	};
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	delete process.env.PAYWALL_ENABLED;
	delete process.env.KIEPIE_RATE_DISABLE;
	process.env.KIEPIE_SITE_ORIGIN = 'https://kiepie-quad-web.vercel.app';
	try {
		// 1. __global__ bucket survives >4096-bucket eviction flood
		http._buckets.clear();
		for (let i = 0; i < 60; i += 1) {
			assert.equal(http.rateLimit('__global__', 'init_global', 60, 60000), true);
		}
		assert.equal(http.rateLimit('__global__', 'init_global', 60, 60000), false);
		for (let i = 0; i < 5000; i += 1) {
			http.rateLimit('203.0.113.evict-' + i, 'init', 10, 60000);
		}
		assert.equal(http._buckets.has('__global__:init_global'), true);
		assert.equal(http.rateLimit('__global__', 'init_global', 60, 60000), false);
		assert.ok(http._buckets.size <= 4096, 'limiter grew to ' + http._buckets.size + ' buckets');

		// 2. initialize global cap returns 429 + Retry-After: 60 without allocating per-IP bucket
		http._buckets.clear();
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { authorization_url: 'https://checkout.paystack.com/ok' },
			}),
		});
		for (let i = 1; i <= 60; i += 1) {
			const res = mockRes();
			await initialize({
				method: 'POST',
				headers: { host: 'kiepie-quad-web.vercel.app', 'x-real-ip': '203.0.113.' + i },
				body: { product: 'lea', currency: 'ZAR' },
			}, res);
			assert.equal(res.statusCode, 200, 'init #' + i + ' must succeed');
		}
		const initOver = mockRes();
		await initialize({
			method: 'POST',
			headers: { host: 'kiepie-quad-web.vercel.app', 'x-real-ip': '203.0.113.61' },
			body: { product: 'lea', currency: 'ZAR' },
		}, initOver);
		assert.equal(initOver.statusCode, 429);
		assert.equal(initOver.headers['Retry-After'], '60');
		assert.equal(http._buckets.has('203.0.113.61:init'), false);

		// 3. verify per-ref cap (15 -> 16th 429 + Retry-After: 60)
		http._buckets.clear();
		const vref = 'kp-lea-ZAR-' + '4'.repeat(32);
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 2000, currency: 'ZAR', reference: vref },
			}),
		});
		for (let i = 1; i <= 15; i += 1) {
			const res = mockRes();
			await verify({
				method: 'POST',
				headers: { 'x-real-ip': '198.51.100.' + i },
				body: { reference: vref },
			}, res);
			assert.equal(res.statusCode, 200, 'verify #' + i + ' must succeed');
		}
		const verifyOver = mockRes();
		await verify({
			method: 'POST',
			headers: { 'x-real-ip': '198.51.100.99' },
			body: { reference: vref },
		}, verifyOver);
		assert.equal(verifyOver.statusCode, 429);
		assert.equal(verifyOver.headers['Retry-After'], '60');

		// 4. restore per-ref cap (15 -> 16th 429 + Retry-After: 60)
		http._buckets.clear();
		const rref = 'kp-evan-ZAR-' + '5'.repeat(32);
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({
				status: true,
				data: { status: 'success', amount: 20000, currency: 'ZAR', reference: rref },
			}),
		});
		for (let i = 1; i <= 15; i += 1) {
			const res = mockRes();
			await restore({
				method: 'POST',
				headers: { 'x-real-ip': '192.0.2.' + i },
				body: { reference: rref },
			}, res);
			assert.equal(res.statusCode, 200, 'restore per-ref #' + i + ' must succeed');
		}
		const restoreRefOver = mockRes();
		await restore({
			method: 'POST',
			headers: { 'x-real-ip': '192.0.2.99' },
			body: { reference: rref },
		}, restoreRefOver);
		assert.equal(restoreRefOver.statusCode, 429);
		assert.equal(restoreRefOver.headers['Retry-After'], '60');

		// 5. restore global cap (100 -> 101st 429 + Retry-After: 60, no restore_ref bucket allocated)
		http._buckets.clear();
		globalThis.fetch = async (_url) => {
			const m = String(_url).match(/(kp-evan-ZAR-[0-9a-f]{32})$/);
			return {
				status: 200,
				json: async () => ({
					status: true,
					data: { status: 'success', amount: 20000, currency: 'ZAR', reference: m ? m[1] : '' },
				}),
			};
		};
		for (let i = 0; i < 100; i += 1) {
			const gRef = 'kp-evan-ZAR-' + i.toString(16).padStart(32, '0');
			const res = mockRes();
			await restore({
				method: 'POST',
				headers: { 'x-real-ip': '10.0.0.' + i },
				body: { reference: gRef },
			}, res);
			assert.equal(res.statusCode, 200, 'restore global #' + i + ' must succeed');
		}
		const overRef = 'kp-evan-ZAR-' + (100).toString(16).padStart(32, '0');
		const restoreGlobalOver = mockRes();
		await restore({
			method: 'POST',
			headers: { 'x-real-ip': '10.0.0.200' },
			body: { reference: overRef },
		}, restoreGlobalOver);
		assert.equal(restoreGlobalOver.statusCode, 429);
		assert.equal(restoreGlobalOver.headers['Retry-After'], '60');
		assert.equal(http._buckets.has(overRef + ':restore_ref'), false);
	} finally {
		http._buckets.clear();
		globalThis.fetch = prevFetch;
		for (const [k, v] of Object.entries(saved)) restoreEnv(k, v);
	}
});

test('Finding 5: initialize rejects non-default port and embedded credentials on checkout.paystack.com', async () => {
	const saved = {
		PAYSTACK_SECRET_KEY: process.env.PAYSTACK_SECRET_KEY,
		PAYWALL_ENABLED: process.env.PAYWALL_ENABLED,
		KIEPIE_RATE_DISABLE: process.env.KIEPIE_RATE_DISABLE,
		KIEPIE_SITE_ORIGIN: process.env.KIEPIE_SITE_ORIGIN,
	};
	const prevFetch = globalThis.fetch;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	delete process.env.PAYWALL_ENABLED;
	process.env.KIEPIE_RATE_DISABLE = '1';
	process.env.KIEPIE_SITE_ORIGIN = 'https://kiepie-quad-web.vercel.app';
	try {
		for (const badUrl of [
			'https://checkout.paystack.com:8443/pay',
			'https://user:pass@checkout.paystack.com/pay',
		]) {
			globalThis.fetch = async () => ({
				status: 200,
				json: async () => ({ status: true, data: { authorization_url: badUrl } }),
			});
			const res = mockRes();
			await initialize({
				method: 'POST',
				headers: { host: 'kiepie-quad-web.vercel.app' },
				body: { product: 'lea', currency: 'ZAR' },
			}, res);
			assert.equal(res.statusCode, 502, 'must reject ' + badUrl);
		}
		globalThis.fetch = async () => ({
			status: 200,
			json: async () => ({ status: true, data: { authorization_url: 'https://checkout.paystack.com/pay123' } }),
		});
		const okRes = mockRes();
		await initialize({
			method: 'POST',
			headers: { host: 'kiepie-quad-web.vercel.app' },
			body: { product: 'lea', currency: 'ZAR' },
		}, okRes);
		assert.equal(okRes.statusCode, 200);
		assert.equal(JSON.parse(okRes.body).authorization_url, 'https://checkout.paystack.com/pay123');
	} finally {
		globalThis.fetch = prevFetch;
		for (const [k, v] of Object.entries(saved)) restoreEnv(k, v);
	}
});

test('Finding 6: webhook logs charge.dispute.resolve with nested data.transaction.reference', async () => {
	const prevSecret = process.env.PAYSTACK_SECRET_KEY;
	process.env.PAYSTACK_SECRET_KEY = 'test-secret';
	try {
		const ref = 'kp-lea-ZAR-' + '6'.repeat(32);
		const body = JSON.stringify({
			event: 'charge.dispute.resolve',
			data: { transaction: { reference: ref } },
		});
		const res = mockRes();
		await webhook({
			method: 'POST',
			headers: { 'x-paystack-signature': webhook.computeHmac(body) },
			body,
		}, res);
		assert.equal(res.statusCode, 200);
		const j = JSON.parse(res.body);
		assert.equal(j.ok, true);
		assert.equal(j.action, 'logged');
		assert.equal(j.revoked, false);
		assert.equal(j.reference, ref);
	} finally {
		restoreEnv('PAYSTACK_SECRET_KEY', prevSecret);
	}
});

test('Finding 2: pay/start.html start() surfaces HTTP 400 error JSON, falls back on unparseable 502, and handles network error', async () => {
	const html = fs.readFileSync(startHtmlPath, 'utf8');
	const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

	async function runStart(initFetch) {
		function makeEl(tag) {
			const el = {
				tag,
				children: [],
				attrs: {},
				handlers: {},
				className: '',
				tabIndex: 0,
				disabled: false,
				hidden: false,
				value: '',
				href: '',
				_text: '',
				setAttribute(k, v) { this.attrs[k] = String(v); },
				getAttribute(k) { return this.attrs[k]; },
				addEventListener(type, fn) { (this.handlers[type] || (this.handlers[type] = [])).push(fn); },
				appendChild(child) { this.children.push(child); return child; },
				dispatch(type, ev = {}) { for (const fn of this.handlers[type] || []) fn(ev); },
			};
			Object.defineProperty(el, 'textContent', {
				get() { return this._text; },
				set(v) { this._text = String(v); this.children.length = 0; },
			});
			return el;
		}
		const ids = ['products', 'currow', 'go', 'email', 'err', 'note', 'don', 'donlinks', 'donnote'];
		const byId = Object.fromEntries(ids.map((id) => [id, makeEl(id)]));
		const ctx = vm.createContext({
			window: { location: { search: '', assign() {} } },
			document: {
				getElementById(id) { return byId[id] || (byId[id] = makeEl(id)); },
				createElement(tag) { return makeEl(tag); },
			},
			fetch: async (url) => {
				if (url === '/api/paystack/config') {
					return {
						ok: true,
						status: 200,
						json: async () => ({
							ok: true,
							enabled: true,
							note: 'supporter note',
							currencies: ['ZAR', 'USD'],
							products: { lea: { label: 'Lea Unicorn', prices: { ZAR: 2000, USD: 100 } } },
							donations: {},
						}),
					};
				}
				return initFetch();
			},
			URLSearchParams,
			AbortController,
			setTimeout,
			clearTimeout,
			console,
		});
		vm.runInContext(script, ctx);
		await new Promise((resolve) => setImmediate(resolve));
		byId.products.children[0].dispatch('click');
		byId.go.dispatch('click');
		await new Promise((resolve) => setTimeout(resolve, 10));
		return byId;
	}

	const http400 = await runStart(async () => ({
		ok: false,
		status: 400,
		json: async () => ({ ok: false, error: 'Selected currency is not enabled — please pay in ZAR.' }),
	}));
	assert.equal(http400.err.textContent, 'Selected currency is not enabled — please pay in ZAR.');
	assert.equal(http400.go.disabled, false);

	const http502 = await runStart(async () => ({
		ok: false,
		status: 502,
		json: async () => { throw new SyntaxError('Unexpected token <'); },
	}));
	assert.match(http502.err.textContent, /Checkout is not available/);
	assert.equal(http502.go.disabled, false);

	const netErr = await runStart(async () => { throw new Error('offline'); });
	assert.match(netErr.err.textContent, /Network hiccup/);
	assert.equal(netErr.go.disabled, false);
});
