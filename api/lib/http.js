// Minimal HTTP helpers for the Vercel functions — zero npm dependencies.

'use strict';

const API_PREFIX = '/api/paystack/';

function sendJson(res, status, obj) {
	const body = JSON.stringify(obj);
	res.statusCode = status;
	res.setHeader('Content-Type', 'application/json; charset=utf-8');
	res.setHeader('Cache-Control', 'no-store');
	res.end(body);
}

function badRequest(res, msg) {
	sendJson(res, 400, { ok: false, error: msg });
}

function logLine(event, fields) {
	// Structured, secret-free logging: references, products, statuses only.
	const safe = {};
	for (const [k, v] of Object.entries(fields || {})) {
		const s = typeof v === 'string' ? v.slice(0, 96) : v;
		if (!/key|secret|token|authorization/i.test(k)) safe[k] = s;
	}
	console.log(JSON.stringify({ t: new Date().toISOString(), event, ...safe }));
}

/** Read a JSON body with a hard size cap. Resolves {} when empty. */
function readJsonBody(req, maxBytes = 4096) {
	return new Promise((resolve, reject) => {
		const chunks = [];
		let total = 0;
		req.on('data', (c) => {
			total += c.length;
			if (total > maxBytes) {
				reject(Object.assign(new Error('payload too large'), { code: 'TOO_LARGE' }));
				req.destroy();
				return;
			}
			chunks.push(c);
		});
		req.on('end', () => {
			if (total === 0) return resolve({});
			try {
				const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
				resolve(parsed && typeof parsed === 'object' ? parsed : {});
			} catch (_e) {
				reject(Object.assign(new Error('bad json'), { code: 'BAD_JSON' }));
			}
		});
		req.on('error', reject);
	});
}

function clientIp(req) {
	const fwd = String(req.headers['x-forwarded-for'] || '');
	const first = fwd.split(',')[0].trim();
	return first || 'unknown';
}

// In-memory limiter: per Lambda instance. Serverless instances are short-lived
// and few at Kiepie traffic levels; this blunts burst abuse. A shared store
// (Upstash) arrives together with the refund ledger (plan O8).
const buckets = new Map();

function rateLimit(ip, key, max, windowMs) {
	if (process.env.KIEPIE_RATE_DISABLE === '1') return true;
	const now = Date.now();
	const slot = ip + ':' + key;
	let arr = buckets.get(slot);
	if (!arr) {
		arr = [];
		buckets.set(slot, arr);
	}
	while (arr.length && now - arr[0] > windowMs) arr.shift();
	if (buckets.size > 4096) {
		for (const [k, v] of buckets) if (!v.length) buckets.delete(k);
	}
	if (arr.length >= max) return false;
	arr.push(now);
	return true;
}

/** fetch with timeout to Paystack */
module.exports = { API_PREFIX, sendJson, badRequest, logLine, readJsonBody, clientIp, rateLimit };

/** convenience passthrough to keep callers terse */
module.exports.paystackFetch = async function paystackFetch(path, secret, opts = {}) {
	const ctrl = new AbortController();
	const timer = setTimeout(() => ctrl.abort(), 10000);
	try {
		return await fetch('https://api.paystack.co' + path, {
			method: opts.method || 'GET',
			headers: {
				Authorization: 'Bearer ' + secret,
				'Content-Type': 'application/json',
			},
			body: opts.body ? JSON.stringify(opts.body) : undefined,
			signal: ctrl.signal,
		});
	} finally {
		clearTimeout(timer);
	}
};
