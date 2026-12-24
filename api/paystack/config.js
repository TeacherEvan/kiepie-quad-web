'use strict';

const { PRODUCTS, CURRENCIES, SUPPORT_NOTE } = require('../_lib/pricing.js');
const { sendJson, logLine, hasUsableSecret } = require('../_lib/http.js');

// Defense-in-depth: never publish a non-HTTPS donation destination.
const httpsUrl = (value) => {
	const url = String(value || '');
	return /^https:\/\//i.test(url) ? url : '';
};

module.exports = async (req, res) => {
	if (req.method !== 'GET') {
		res.statusCode = 405;
		res.setHeader('Allow', 'GET');
		res.end();
		return;
	}
	const enabled =
		hasUsableSecret(process.env.PAYSTACK_SECRET_KEY) && process.env.PAYWALL_ENABLED !== '0';

	const products = {};
	for (const [id, p] of Object.entries(PRODUCTS)) {
		products[id] = {
			label: p.label,
			vehicle: p.vehicle,
			prices: p.prices,
		};
	}

	logLine('config', { enabled });
	sendJson(res, 200, {
		ok: true,
		enabled,
		currencies: CURRENCIES,
		products,
		note: SUPPORT_NOTE,
		donations: {
			// PayPal was retired (account closed) — never surface a dead rail.
			wise: httpsUrl(process.env.KIEPIE_DONATE_WISE_URL),
			kofi: httpsUrl(process.env.KIEPIE_DONATE_KOFI_URL),
		},
	});
};
