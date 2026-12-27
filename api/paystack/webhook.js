'use strict';

// Kiepie-quad Paystack webhook — raw-body HMAC-SHA512 verification with
// timing-safe comparison and honest, structured audit logging.
//
// There is no shared KV/DB store on this static host, so a webhook instance
// cannot revoke an unlock cached in another Lambda (plan O8 is deferred).
// We verify, allowlist the event, log it, and ACK — no /tmp tombstones and no
// claim of cross-instance revocation.

const crypto = require('node:crypto');
const { parseReference } = require('../_lib/pricing.js');
const { sendJson, logLine, hasUsableSecret } = require('../_lib/http.js');

// Shared secret from env; empty or [SENSITIVE] placeholder → webhook disabled (returns 503).
const SECRET = () => (hasUsableSecret(process.env.PAYSTACK_SECRET_KEY) ? process.env.PAYSTACK_SECRET_KEY.trim() : '');

const MAX_BODY_BYTES = 65536;

// Events that affect an already-issued unlock. Everything else is ACKed with
// ignored:true so Paystack stops retrying; no side effects are taken.
const RELEVANT_EVENTS = new Set([
	'charge.refunded',
	'refund.processed',
	'refund.success',
	'charge.dispute.create',
	'charge.dispute.success',
	'charge.dispute.resolve',
]);

function computeHmac(rawBody) {
	const key = SECRET();
	if (!key) return null;
	return crypto.createHmac('sha512', key).update(rawBody).digest('hex');
}

function verifyHmac(rawBody, signature) {
	const expected = computeHmac(rawBody);
	if (expected === null) return false;
	// Validate shape BEFORE timingSafeEqual: Buffer.from(x, 'hex') silently
	// truncates malformed/odd-length input and timingSafeEqual then throws a
	// RangeError on mismatched lengths. Missing/short/non-hex => false.
	const sig = typeof signature === 'string' ? signature.trim() : '';
	if (!/^[0-9a-f]{128}$/i.test(sig)) return false;
	const a = Buffer.from(expected, 'hex');
	const b = Buffer.from(sig, 'hex');
	if (a.length !== b.length) return false;
	return crypto.timingSafeEqual(a, b);
}

async function readRawBody(req) {
	if (Buffer.isBuffer(req.body)) {
		if (req.body.length > MAX_BODY_BYTES) {
			throw Object.assign(new Error('payload too large'), { code: 'TOO_LARGE' });
		}
		return req.body;
	}
	if (typeof req.body === 'string') {
		const buf = Buffer.from(req.body, 'utf8');
		if (buf.length > MAX_BODY_BYTES) {
			throw Object.assign(new Error('payload too large'), { code: 'TOO_LARGE' });
		}
		return buf;
	}
	if (req.body && typeof req.body === 'object') {
		const buf = Buffer.from(JSON.stringify(req.body), 'utf8');
		if (buf.length > MAX_BODY_BYTES) {
			throw Object.assign(new Error('payload too large'), { code: 'TOO_LARGE' });
		}
		return buf;
	}
	if (req.readableEnded) return Buffer.alloc(0);
	const chunks = [];
	let total = 0;
	for await (const chunk of req) {
		total += chunk.length;
		if (total > MAX_BODY_BYTES) {
			throw Object.assign(new Error('payload too large'), { code: 'TOO_LARGE' });
		}
		chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
	}
	return Buffer.concat(chunks);
}

async function webhookHandler(req, res) {
	if (req.method !== 'POST') {
		res.statusCode = 405;
		res.setHeader('Allow', 'POST');
		res.end();
		return;
	}
	if (!SECRET()) {
		sendJson(res, 503, { ok: false, error: 'Webhook unavailable' });
		return;
	}

	let raw;
	try {
		raw = await readRawBody(req);
	} catch (_e) {
		sendJson(res, 413, { ok: false, error: 'Payload too large' });
		return;
	}

	const signature = (req.headers && req.headers['x-paystack-signature']) || '';
	if (!verifyHmac(raw, signature)) {
		logLine('webhook_invalid_hmac', { signature_len: String(signature).length });
		sendJson(res, 401, { ok: false, error: 'Invalid signature' });
		return;
	}

	let body;
	try {
		body = JSON.parse(raw.toString('utf8'));
	} catch (_e) {
		logLine('webhook_malformed_json');
		sendJson(res, 400, { ok: false, error: 'Malformed JSON' });
		return;
	}

	// Paystack wraps the transaction in data; refund.processed uses transaction_reference
	// and dispute events carry nested data.transaction.reference.
	const data = body && typeof body.data === 'object' && body.data ? body.data : {};
	const nestedRef = data.transaction && typeof data.transaction === 'object' ? data.transaction.reference : '';
	const rawRef = data.transaction_reference || nestedRef || data.reference;
	const reference = typeof rawRef === 'string' ? rawRef.trim() : '';
	const event = typeof body.event === 'string' ? body.event : '';

	if (!reference) {
		logLine('webhook_no_reference', { event });
		sendJson(res, 200, { ok: true, ignored: true, reason: 'no-reference' });
		return;
	}
	const parsed = parseReference(reference);
	if (!parsed) {
		logLine('webhook_bad_reference_format', { event });
		sendJson(res, 200, { ok: true, ignored: true, reason: 'bad-reference' });
		return;
	}
	if (!RELEVANT_EVENTS.has(event)) {
		logLine('webhook_event_ignored', { event, product: parsed.product });
		sendJson(res, 200, { ok: true, ignored: true, event, reference });
		return;
	}

	// Honest audit record only. No tombstone file, no assertion that another
	// instance's cached unlock is revoked — shared revocation is plan O8 and
	// needs a KV/DB store before it can be claimed.
	logLine('webhook_revocation_pending', {
		event,
		reference,
		product: parsed.product,
		currency: parsed.currency,
	});
	sendJson(res, 200, {
		ok: true,
		event,
		reference,
		product: parsed.product,
		action: 'logged',
		revoked: false,
		note: 'Refund/dispute logged; shared revocation (O8) deferred until a KV/DB store exists.',
	});
}

module.exports = webhookHandler;
module.exports.config = { api: { bodyParser: false } };
module.exports.computeHmac = computeHmac;
module.exports.verifyHmac = verifyHmac;
