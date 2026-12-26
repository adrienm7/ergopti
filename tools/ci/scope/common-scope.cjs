// tools/ci/scope/common-scope.cjs

/**
 * ==============================================================================
 * MODULE: Common Lot Scope
 * DESCRIPTION:
 * The shape of what each lot of Common's Unit and Integration stages runs: the
 * whole lot, some of its checks, or nothing. The planner writes it
 * (common-lots.cjs decides each lot), the lots and the verdict read it back.
 *
 * FEATURES & RATIONALE:
 * 1. A lot left out still starts and says so: the verdict and the site
 *    deployment know every lot by name, and count its checks against the plan.
 * 2. The persisted plan keeps the digest of the exact scope, so a job cannot run
 *    less than the plan decided without the verdict seeing it.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');

const FULL = 'full';
const SCOPED = 'scoped';
// Its suite step writes the qualification receipt the Common verdict reads.
const RECEIPT_FEATURE = 'test-infrastructure';

/** The scope of a run that does not narrow. */
function fullScope() {
	return { mode: FULL, lots: {} };
}

/**
 * Closes the lots' decisions into the scope the lots receive: features mapped
 * to "full" or their check ids.
 * @param {Record<string, string|string[]>} lots By feature.
 * @returns {{mode: string, lots: Record<string, string|string[]>}}
 */
function scopeOf(lots) {
	const receipt = lots[RECEIPT_FEATURE];
	const closed = {
		...lots,
		[RECEIPT_FEATURE]: Array.isArray(receipt) && receipt.length === 0 ? FULL : receipt
	};
	if (Object.values(closed).every((scope) => scope === FULL)) return fullScope();
	return { mode: SCOPED, lots: closed };
}

/** The persisted summary: "full", or "scoped:" and the digest of the exact scope. */
function summary(scope) {
	if (scope.mode === FULL) return FULL;
	return SCOPED + ':' + crypto.createHash('sha256').update(JSON.stringify(scope)).digest('hex');
}

/**
 * Reads the scope a Common job received, refusing any other shape, an unknown
 * lot or a check of another lot.
 * @param {string} text
 * @param {object} inventory The JS inventory.
 * @param {string[]} features The feature of every lot of the run.
 * @returns {{mode: string, lots: Record<string, string|string[]>}}
 */
function readScope(text, inventory, features) {
	const scope = JSON.parse(text);
	if (JSON.stringify(Object.keys(scope)) !== '["mode","lots"]')
		throw new Error('The Common scope has unknown or missing keys.');
	const names = Object.keys(scope.lots);
	if (scope.mode === FULL && names.length === 0) return scope;
	if (scope.mode !== SCOPED || names.slice().sort().join() !== [...features].sort().join())
		throw new Error('The Common scope does not decide every lot exactly once.');
	for (const [feature, checks] of Object.entries(scope.lots)) {
		if (checks === FULL) continue;
		const own = new Set(
			inventory.checks.filter((check) => check.feature === feature).map((check) => check.id)
		);
		if (!Array.isArray(checks) || checks.some((id) => !own.has(id)))
			throw new Error('The Common scope of ' + feature + ' names a check it does not hold.');
	}
	return scope;
}

/**
 * One lot's decision.
 * @param {object} scope readScope result.
 * @param {string} feature
 * @returns {{run: boolean, checks: string[]|null}} checks null for the whole lot.
 */
function decisionOf(scope, feature) {
	const checks = scope.mode === FULL ? FULL : scope.lots[feature];
	if (checks === FULL) return { run: true, checks: null };
	return { run: checks.length > 0, checks };
}

module.exports = {
	FULL,
	RECEIPT_FEATURE,
	fullScope,
	scopeOf,
	summary,
	readScope,
	decisionOf
};
