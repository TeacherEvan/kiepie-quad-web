'use strict';

const { assertPayMatches, parseReference } = require('../_lib/pricing.js');
const { badRequest, checkOrigin, clientIp, logLine, rateLimit, readJsonBody, sendJson, sendTooManyRequests, hasUsableSecret } = require('../_lib/http.js');
const SECRET = () => (hasUsableSecret(process.env.PAYSTACK_SECRET_KEY) ? process.env.PAYSTACK_SECRET_KEY.trim() : '');

module.exports = async (req, res) => {
	const cors = checkOrigin(req, res, 'POST, OPTIONS');
	if (!cors.allowed || cors.preflight) return;
	if (req.method !== 'POST') {
		res.statusCode = 405;
		res.setHeader('Allow', 'POST');
		res.end();
		return;
	}
	if (!SECRET()) {
		sendJson(res, 503, { ok: false, error: 'Verification unavailable' });
		return;
	}
	if (!rateLimit(clientIp(req), 'verify', 60, 60_000)) {
		sendTooManyRequests(res, 'Slow down and try again shortly.');
		return;
	}

	let body;
	try {
		body = await readJsonBody(req, 1024);
	} catch (_e) {
		badRequest(res, 'Bad request body');
		return;
	}

	// The reference travels in the POST body, never the URL — it is the plain
	// bearer token for this purchase.
	const reference = String(body.reference || '').trim();
	const order = parseReference(reference);
	if (!order) {
		sendJson(res, 200, { ok: true, valid: false });
		return;
	}
	if (
		!rateLimit('__global__', 'verify_global', 240, 60_000) ||
		!rateLimit(reference, 'verify_ref', 15, 60_000)
	) {
		sendTooManyRequests(res, 'Slow down and try again shortly.');
		return;
	}

	const { paystackFetch } = require('../_lib/http.js');
	let tx = null;
	try {
		const r = await paystackFetch('/transaction/verify/' + encodeURIComponent(reference), SECRET());
		// 4xx with {status:false} means an unknown reference (invalid receipt);
		// 429/5xx is a transient Paystack outage and must surface as 502, not as
		// "payment not found".
		if (typeof r.status === 'number' && (r.status === 429 || r.status >= 500)) {
			logLine('verify_upstream_error', { status: r.status });
			sendJson(res, 502, { ok: false, error: 'Verification is temporarily unavailable' });
			return;
		}
		const j = await r.json();
		tx = j && j.status === true ? j.data : null;
	} catch (e) {
		logLine('verify_error', { kind: e.name });
		sendJson(res, 502, { ok: false, error: 'Verification is temporarily unavailable' });
		return;
	}

	if (!tx) {
		sendJson(res, 200, { ok: true, valid: false });
		return;
	}

	// ONE shared assertion, straight from the constants — status + amount + currency + reference.
	const valid = assertPayMatches(order.product, order.currency, tx, reference);
	logLine('verified', { product: order.product, currency: order.currency, valid });
	sendJson(res, 200, {
		ok: true,
		valid,
		product: valid ? order.product : null,
		vehicle: valid ? require('../_lib/pricing.js').PRODUCTS[order.product].vehicle : null,
	});
};
