'use strict';

// Restore a previously purchased supporter ride from its Paystack transaction
// reference (the same bearer-ish reference shown on the receipt). Paystack is
// the durable licence ledger — this host has no KV/DB store — so a player who
// cleared browser storage, reinstalled the PWA or switched devices can re-verify
// the exact payment (status + price + currency) and re-grant the local unlock.

const { assertPayMatches, parseReference, PRODUCTS } = require('../_lib/pricing.js');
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
		sendJson(res, 503, { ok: false, error: 'Restore unavailable' });
		return;
	}
	if (!rateLimit(clientIp(req), 'restore', 20, 60_000)) {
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

	const reference = String(body.reference || '').trim();
	const order = parseReference(reference);
	if (!order) {
		sendJson(res, 200, { ok: true, valid: false });
		return;
	}
	if (
		!rateLimit(reference, 'restore_ref', 15, 60_000) ||
		!rateLimit('__global__', 'restore_global', 100, 60_000)
	) {
		sendTooManyRequests(res, 'Slow down and try again shortly.');
		return;
	}

	const { paystackFetch } = require('../_lib/http.js');
	let tx = null;
	try {
		const r = await paystackFetch('/transaction/verify/' + encodeURIComponent(reference), SECRET());
		// Paystack answers 4xx with {status:false} for an unknown reference (a
		// normal invalid receipt), but 429/5xx are transient upstream failures —
		// those must never be reported to the buyer as "no payment matched".
		if (typeof r.status === 'number' && (r.status === 429 || r.status >= 500)) {
			logLine('restore_upstream_error', { status: r.status });
			sendJson(res, 502, { ok: false, error: 'Restore is temporarily unavailable' });
			return;
		}
		const j = await r.json();
		tx = j && j.status === true ? j.data : null;
	} catch (e) {
		logLine('restore_error', { kind: e.name });
		sendJson(res, 502, { ok: false, error: 'Restore is temporarily unavailable' });
		return;
	}

	if (!tx) {
		sendJson(res, 200, { ok: true, valid: false });
		return;
	}

	const valid = assertPayMatches(order.product, order.currency, tx, reference);
	logLine('restored', { product: order.product, currency: order.currency, valid });
	if (!valid) {
		sendJson(res, 200, { ok: true, valid: false });
		return;
	}

	const defs = PRODUCTS[order.product];
	sendJson(res, 200, {
		ok: true,
		valid: true,
		product: order.product,
		vehicle: defs.vehicle,
		label: defs.label,
		reference,
	});
};
