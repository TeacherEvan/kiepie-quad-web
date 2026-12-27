// Minimal HTTP helpers for the Vercel functions — zero npm dependencies.

'use strict';

const API_PREFIX = '/api/paystack/';

function sendJson(res, status, obj) {
	const body = JSON.stringify(obj);
	res.statusCode = status;
	res.setHeader('Content-Type', 'application/json; charset=utf-8');
	res.setHeader('Cache-Control', 'no-store');
	res.setHeader('X-Content-Type-Options', 'nosniff');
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
		let settled = false;
		const succeed = (value) => {
			if (settled) return;
			settled = true;
			resolve(value);
		};
		const fail = (code, msg) => {
			if (settled) return;
			settled = true;
			reject(Object.assign(new Error(msg), { code }));
		};
		const parse = (raw) => {
			try {
				const parsed = JSON.parse(raw);
				succeed(parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {});
			} catch (_e) {
				fail('BAD_JSON', 'bad json');
			}
		};

		// Vercel pre-parses the body and consumes the stream. Inspect req.body
		// FIRST: attaching 'data' to a consumed stream would hang until a 504.
		if (req.body !== undefined) {
			if (req.body === null) {
				succeed({});
				return;
			}
			if (Buffer.isBuffer(req.body)) {
				if (req.body.length > maxBytes) {
					fail('TOO_LARGE', 'payload too large');
					return;
				}
				if (!req.body.length) {
					succeed({});
					return;
				}
				parse(req.body.toString('utf8'));
				return;
			}
			if (typeof req.body === 'string') {
				if (Buffer.byteLength(req.body, 'utf8') > maxBytes) {
					fail('TOO_LARGE', 'payload too large');
					return;
				}
				if (!req.body) {
					succeed({});
					return;
				}
				parse(req.body);
				return;
			}
			if (typeof req.body === 'object') {
				// Already parsed by the platform — only the byte cap applies.
				let size;
				try {
					size = Buffer.byteLength(JSON.stringify(req.body), 'utf8');
				} catch (_e) {
					fail('BAD_JSON', 'bad json');
					return;
				}
				if (size > maxBytes) {
					fail('TOO_LARGE', 'payload too large');
					return;
				}
				succeed(Array.isArray(req.body) ? {} : req.body);
				return;
			}
		}

		// Direct Node invocation: no pre-parsed body, stream may still be live.
		if (req.readableEnded) {
			succeed({});
			return;
		}

		const chunks = [];
		let total = 0;
		req.on('data', (c) => {
			if (settled) return;
			total += c.length;
			if (total > maxBytes) {
				fail('TOO_LARGE', 'payload too large');
				req.destroy();
				return;
			}
			chunks.push(c);
		});
		req.on('end', () => {
			if (settled) return;
			if (total === 0) {
				succeed({});
				return;
			}
			parse(Buffer.concat(chunks).toString('utf8'));
		});
		req.on('error', (e) => {
			if (settled) return;
			settled = true;
			reject(e);
		});
	});
}

// x-forwarded-for is set by proxies *and* by clients: the leftmost hop is
// spoofable, so only platform-authoritative headers (or the socket) are used.
function lastHop(value) {
	const hops = String(value || '').split(',').map((s) => s.trim()).filter(Boolean);
	return hops.length ? hops[hops.length - 1] : '';
}

function clientIp(req) {
	const h = req.headers || {};
	const real = String(h['x-real-ip'] || '').trim();
	if (real) return real;
	const vercel = lastHop(h['x-vercel-forwarded-for']);
	if (vercel) return vercel;
	const fwd = lastHop(h['x-forwarded-for']);
	if (fwd) return fwd;
	const remote = req.socket && req.socket.remoteAddress;
	return remote ? String(remote) : 'unknown';
}

// In-memory limiter: per Lambda instance. Serverless instances are short-lived
// and few at Kiepie traffic levels; this blunts burst abuse. A shared store
// (Upstash) arrives together with the refund ledger (plan O8).
const buckets = new Map();

function sendTooManyRequests(res, msg) {
	res.setHeader('Retry-After', '60');
	sendJson(res, 429, { ok: false, error: msg });
}

function checkOrigin(req, res, methods = 'POST, OPTIONS') {
	const { siteOrigin } = require('./pricing.js');
	res.setHeader('Vary', 'Origin');
	res.setHeader('Access-Control-Allow-Methods', methods);
	res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
	const rawOrigin = req.headers && req.headers.origin;
	const origin = typeof rawOrigin === 'string' ? rawOrigin.trim() : '';
	if (origin) {
		const allowed = new Set(['https://kiepie-quad-web.vercel.app']);
		const resolved = siteOrigin(req);
		if (resolved) allowed.add(resolved);
		let ok = allowed.has(origin);
		if (!ok && process.env.VERCEL_ENV !== 'production') {
			try {
				const u = new URL(origin);
				if (u.protocol === 'http:' && (u.hostname === 'localhost' || u.hostname === '127.0.0.1')) {
					ok = true;
				}
			} catch (_e) {
				ok = false;
			}
		}
		if (!ok) {
			sendJson(res, 403, { ok: false, error: 'Origin not allowed' });
			return { allowed: false, preflight: false };
		}
		res.setHeader('Access-Control-Allow-Origin', origin);
	}
	if (req.method === 'OPTIONS') {
		res.statusCode = 204;
		res.end();
		return { allowed: true, preflight: true };
	}
	return { allowed: true, preflight: false };
}

function rateLimit(ip, key, max, windowMs) {
	if (process.env.KIEPIE_RATE_DISABLE === '1' && process.env.VERCEL_ENV !== 'production') return true;
	const now = Date.now();
	const slot = ip + ':' + key;

	// Bound the map: prune empty/fully-expired buckets, then evict the oldest
	// entries. Sweeping only empty arrays never helped — every slot gets a
	// timestamp immediately after insertion.
	if (buckets.size > 4096) {
		for (const [k, v] of buckets) {
			if (k.startsWith('__global__:')) continue;
			if (!v.length || now - v[v.length - 1] > windowMs) buckets.delete(k);
		}
		if (buckets.size > 4096) {
			for (const k of buckets.keys()) {
				if (buckets.size <= 2048) break;
				if (k.startsWith('__global__:')) continue;
				buckets.delete(k);
			}
		}
	}

	let arr = buckets.get(slot);
	if (!arr) {
		arr = [];
		buckets.set(slot, arr);
	}
	while (arr.length && now - arr[0] > windowMs) arr.shift();
	if (arr.length >= max) return false;
	arr.push(now);
	return true;
}

function hasUsableSecret(val) {
	const s = typeof val === 'string' ? val.trim() : '';
	if (s.length < 8) return false;
	if (/^\[?SENSITIVE\]?$/i.test(s)) return false;
	return true;
}

/** fetch with timeout to Paystack */
module.exports = { API_PREFIX, sendJson, badRequest, sendTooManyRequests, checkOrigin, logLine, readJsonBody, clientIp, rateLimit, hasUsableSecret };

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
				'User-Agent': 'Mozilla/5.0 (compatible; KiepieQuad/1.0)',
			},
			body: opts.body ? JSON.stringify(opts.body) : undefined,
			redirect: 'error',
			signal: ctrl.signal,
		});
	} finally {
		clearTimeout(timer);
	}
};

/** test seam: the in-memory limiter gate asserts its bounded size */
module.exports._buckets = buckets;
