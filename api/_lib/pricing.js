// Paystack supporter-unlock pricing — SINGLE source of truth for prices,
// product ids, vehicle mapping and reference format. The client (game, start
// page) never sends an amount; every route resolves the price here.
// Mutation-tested by godot/tools/verify_payment_pricing.gd (see the gate).

'use strict';

const PRODUCTS = {
	lea: {
		label: 'Lea Unicorn',
		vehicle: 'LeaUnicorn',
		prices: { ZAR: 2000, USD: 100 }, // R20 / $1 in minor units (ZAR subunit = cent)
	},
	bigben: {
		label: 'Big Ben',
		vehicle: 'AstonMartin', // BIG-BEN F1 in game
		prices: { ZAR: 100000, USD: 5000 }, // R1000 / $50
	},
	evan: {
		label: 'Evan the Skeleton',
		vehicle: 'EvanSkeleton',
		prices: { ZAR: 20000, USD: 1000 }, // R200 / $10
	},
};

const CURRENCIES = ['ZAR', 'USD'];

const SUPPORT_NOTE =
	'All proceeds go to developing Kiepie — new vehicles, arenas, and modes.';

// kp-<product>-<currency>-<32 hex uuid>
// The product + currency ride INSIDE the reference we mint before Paystack sees
// it, so verify needs no database to know the expected amount/currency.
const REF_RE = /^kp-(lea|bigben|evan)-(ZAR|USD)-([0-9a-f]{32})$/;

function isProduct(p) {
	return Object.prototype.hasOwnProperty.call(PRODUCTS, p);
}

function isCurrency(c) {
	return CURRENCIES.includes(c);
}

/** Mint a user_reference for Paystack initialize. Never throws on entropy */
function mintReference(product, currency) {
	if (!isProduct(product) || !isCurrency(currency)) {
		const err = new Error('bad product/currency');
		err.code = 'BAD_ORDER';
		throw err;
	}
	const rnd = require('node:crypto') ? require('node:crypto').randomUUID().replaceAll('-', '') : '';
	return 'kp-' + product + '-' + currency + '-' + rnd;
}

/** Parse a minted reference. Returns null for anything we did not mint. */
function parseReference(ref) {
	if (typeof ref !== 'string' || ref.length > 64) return null;
	const m = REF_RE.exec(ref);
	if (!m) return null;
	return { product: m[1], currency: m[2], nonce: m[3] };
}

/**
 * ONE shared assertion for every payment path (verify endpoint now, webhook
 * plus licence issuance later): exact status, price and currency against the
 * constants above. Deny-by-default: unknown product => false.
 *
 * Paystack flips the transaction status to `reversed` (or `reversal pending`)
 * when a refund or a chargeback is filed, and only `success` means "deliver
 * value", so the strict status check also rejects refunded/disputed receipts.
 */
function assertPayMatches(product, currency, tx, expectedRef) {
	if (!tx || typeof tx !== 'object') return false;
	const defs = PRODUCTS[product];
	if (!defs || !isCurrency(currency)) return false;
	if (!(
		typeof tx.status === 'string' &&
		tx.status === 'success' &&
		tx.amount === defs.prices[currency] &&
		tx.currency === currency
	)) {
		return false;
	}
	if (typeof expectedRef === 'string' && expectedRef.length > 0 && tx.reference !== undefined && tx.reference !== null) {
		if (String(tx.reference).trim() !== expectedRef) return false;
	}
	if (tx.metadata && typeof tx.metadata === 'object') {
		if (typeof tx.metadata.product === 'string' && tx.metadata.product !== '' && tx.metadata.product !== product) {
			return false;
		}
		if (typeof tx.metadata.app === 'string' && tx.metadata.app !== '' && tx.metadata.app !== 'kiepie-quad') {
			return false;
		}
	}
	return true;
}

// Exact production hostnames. Never derive callback_url from forwarded headers:
// x-forwarded-host / x-forwarded-proto are client-controlled and would let a
// caller redirect a Paystack checkout to an arbitrary origin.
const SITE_HOST_ALLOWLIST = new Set(['kiepie-quad-web.vercel.app']);

function siteOrigin(req) {
	const envOrigin = String(process.env.KIEPIE_SITE_ORIGIN || '').trim();
	if (envOrigin && /^https:\/\/[a-z0-9.-]+(:\d+)?$/i.test(envOrigin)) return envOrigin;
	const host = String((req.headers && req.headers.host) || '').trim().toLowerCase();
	if (SITE_HOST_ALLOWLIST.has(host)) return 'https://' + host;
	return '';
}

module.exports = {
	PRODUCTS,
	CURRENCIES,
	SUPPORT_NOTE,
	REF_RE,
	isProduct,
	isCurrency,
	mintReference,
	parseReference,
	assertPayMatches,
	siteOrigin,
};
