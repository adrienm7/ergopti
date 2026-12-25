// apps/site/src/web/lib/js/paramCount.js

/**
 * ==============================================================================
 * MODULE: Parameter Count
 * DESCRIPTION:
 * Reads a model's parameter count (« 30.53B », « 350M », « 500K ») in billions,
 * for the site's model catalogue and the embedded model browser alike.
 * ==============================================================================
 */

/** How many of a count's unit letter make a billion. */
const PER_BILLION = Object.freeze({ B: 1, M: 1e3, K: 1e6 });

/**
 * A count without a unit is already in billions. Returns 0 for malformed inputs.
 * @param {unknown} raw
 * @returns {number}
 */
export function parseParams(raw) {
	if (typeof raw !== 'string') return 0;
	const [, value, unit] = /([\d.]+)\s*([BMK]?)/i.exec(raw) ?? [];
	return value ? Number.parseFloat(value) / PER_BILLION[(unit || 'B').toUpperCase()] : 0;
}
