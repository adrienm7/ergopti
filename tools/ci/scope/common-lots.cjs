// tools/ci/scope/common-lots.cjs

/**
 * ==============================================================================
 * MODULE: Common Lot Selection
 * DESCRIPTION:
 * Decides what each lot of Common's Unit and Integration stages runs on a
 * narrowed CI run, for the change impact planner.
 *
 * FEATURES & RATIONALE:
 * 1. The check selection is the pre-push hook's (verify-change): the checks
 *    that read a changed file, those of the touched features, and the
 *    repository-wide ones every change runs. There is no second map.
 * 2. A red lot, one no recent run proves, and every lot after a change to the
 *    shared infrastructure run whole (part-plan.cjs).
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const Matrix = require('./js-feature-matrix.cjs');
const { BASELINE } = require('./impact-classes.cjs');
const { FULL } = require('./common-scope.cjs');

const REPO_ROOT = require('../../lib/repo-paths.cjs').REPO_ROOT;
// Every Common lot runs on an Ubuntu runner.
const LOT_PLATFORM = 'linux';
const STAGE_NAMES = Object.freeze({ unit: 'Unit tests', integration: 'Integration tests' });
// What the property and mutation suites cover: code and its data, never prose,
// a page, a driver source or a test of one.
const CODE_OR_DATA = /\.(?:c?js|mjs|ts|json|toml|ya?ml|py|sh)$/;
const FORMATTED_HOTSTRINGS = /(?:\/hotstrings\/.*\.toml|\/format_toml\.py)$/;

/** The JS inventory, loaded once. */
let loaded = null;
function inventory() {
	if (loaded === null)
		loaded = require('../../test/lib/js-feature-inventory.cjs').loadInventory(
			path.resolve(REPO_ROOT)
		);
	return loaded;
}

/**
 * The Common lots of a ref: visible lot, its row and the job GitHub shows.
 * @param {string} ref Full Git ref.
 * @returns {{lot: string, suite: string, feature: string, job: string}[]}
 */
function lotsOf(ref) {
	return Object.entries(Matrix.displayPlan(inventory(), ref).metadata).map(([lot, row]) => ({
		lot,
		...row,
		job: 'Common / ' + STAGE_NAMES[Matrix.stageOf(row)] + ' (' + lot + ')'
	}));
}

/** Whether a changed file can move the property and mutation suites. */
function movesCode(record) {
	return (
		!['docs', 'site', 'settings', 'driver', 'data'].includes(record.kind) &&
		!/\/(?:tests?|locales)\//.test(record.file) &&
		!BASELINE.test(record.file) &&
		CODE_OR_DATA.test(record.file)
	);
}

/**
 * What one lot runs for a set of changes.
 * @param {{suite: string, feature: string}} lot
 * @param {{full: boolean, files: object[]}} plan planImpact of the lot's changes.
 * @param {Set<string>} selected The selected check ids.
 * @returns {string|string[]} "full", or the check ids (none: left out).
 */
function lotScope(lot, plan, selected) {
	if (plan.full || plan.files.some((record) => record.common)) return FULL;
	if (lot.suite === 'js')
		return inventory()
			.checks.filter(
				(check) =>
					check.feature === lot.feature &&
					selected.has(check.id) &&
					(!check.platforms || check.platforms.includes(LOT_PLATFORM))
			)
			.map((check) => check.id);
	if (lot.suite === 'hotstrings-format')
		return plan.files.some((record) => FORMATTED_HOTSTRINGS.test(record.file)) ? FULL : [];
	return plan.files.some(movesCode) ? FULL : [];
}

module.exports = { lotsOf, lotScope };
