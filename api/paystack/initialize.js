'use strict';

const { isProduct, isCurrency, mintReference, siteOrigin } = require('../_lib/pricing.js');
const { badRequest, checkOrigin, clientIp, logLine, rateLimit, readJsonBody, sendJson, sendTooManyRequests, hasUsableSecret } = require('../_lib/http.js');
const SECRET = () => (hasUsableSecret(process.env.PAYSTACK_SECRET_KEY) ? process.env.PAYSTACK_SECRET_KEY.trim() : '');

const EMAIL_RE = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,20}$/;

module.exports = async (req, res) => {
	const cors = checkOrigin(req, res, 'POST, OPTIONS');
	if (!cors.allowed || cors.preflight) return;
	if (req.method !== 'POST') {
		res.statusCode = 405;
		res.setHeader('Allow', 'POST');
		res.end();
		return;
	}
	// Documented kill switch: a disabled paywall is short-circuited before any
	// rate-limit bookkeeping or upstream call.
	if (process.env.PAYWALL_ENABLED === '0') {
		sendJson(res, 503, { ok: false, error: 'Checkout unavailable' });
		return;
	}
	if (!SECRET()) {
		sendJson(res, 503, { ok: false, error: 'Checkout unavailable' });
		return;
	}
	if (
		!rateLimit('__global__', 'init_global', 60, 60_000) ||
		!rateLimit(clientIp(req), 'init', 10, 60_000)
	) {
		sendTooManyRequests(res, 'Too many initiation attempts — try again in a minute.');
		return;
	}

	let body;
	try {
		body = await readJsonBody(req, 2048);
	} catch (_e) {
		badRequest(res, 'Bad request body');
		return;
	}

	const product = String(body.product || '');
	const currency = String(body.currency || '').toUpperCase();
	const email = String(body.email || '').trim().slice(0, 254);

	if (!isProduct(product) || !isCurrency(currency)) {
		badRequest(res, 'Unknown product');
		return;
	}
	if (email && !EMAIL_RE.test(email)) {
		badRequest(res, 'Check the email address');
		return;
	}

	// Price + currency NEVER come from the client: constants only.
	const defs = require('../_lib/pricing.js').PRODUCTS[product];
	const amount = defs.prices[currency];
	const origin = siteOrigin(req);
	if (!origin) {
		sendJson(res, 500, { ok: false, error: 'Server origin not resolvable' });
		return;
	}

	const reference = mintReference(product, currency);
	let paystack;
	try {
		const { paystackFetch } = require('../_lib/http.js');
		const r = await paystackFetch('/transaction/initialize', SECRET(), {
			method: 'POST',
			body: {
				email: email || 'player-' + reference.slice(-12) + '@kiepie.players',
				amount,
				currency,
				reference,
				callback_url: origin + '/pay/callback.html',
				metadata: { product, currency, vehicle: defs.vehicle, app: 'kiepie-quad' },
			},
		});
		paystack = await r.json();
	} catch (e) {
		logLine('init_error', { kind: e.name });
		sendJson(res, 502, { ok: false, error: 'Checkout is temporarily unavailable' });
		return;
	}

	if (!paystack || paystack.status !== true || !paystack.data || typeof paystack.data.authorization_url !== 'string') {
		logLine('init_rejected', { product, currency });
		if (paystack && typeof paystack.message === 'string' && /currency/i.test(paystack.message)) {
			sendJson(res, 400, { ok: false, error: 'Selected currency is not enabled — please pay in ZAR.' });
			return;
		}
		sendJson(res, 502, { ok: false, error: 'Checkout is temporarily unavailable' });
		return;
	}

	let authUrl;
	try {
		const parsedUrl = new URL(paystack.data.authorization_url);
		if (parsedUrl.origin !== 'https://checkout.paystack.com' || parsedUrl.username || parsedUrl.password) {
			throw new Error('unexpected_host');
		}
		authUrl = parsedUrl.href;
	} catch (_e) {
		logLine('init_bad_redirect_url', { product, currency });
		sendJson(res, 502, { ok: false, error: 'Checkout is temporarily unavailable' });
		return;
	}

	logLine('initialized', { product, currency, reference });
	sendJson(res, 200, { ok: true, authorization_url: authUrl });
};
