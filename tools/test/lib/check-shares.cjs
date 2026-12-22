// tools/test/lib/check-shares.cjs

/**
 * ==============================================================================
 * MODULE: Check Shares
 * DESCRIPTION:
 * Deals the cases of one long check over several inventory checks, so that the
 * suite's workers run them side by side.
 *
 * FEATURES & RATIONALE:
 * 1. `--part=k/n` runs every n-th case from the k-th; without it every case
 *    runs, as when the script is started by hand.
 * 2. A share proves nothing alone: it refuses to run unless the inventory runs
 *    each of the n shares exactly once, and it fails when no case fell to it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const { loadInventory } = require('./js-feature-inventory.cjs');

/**
 * Opens the share a check was asked to run.
 * @param {string} script The check's own __filename.
 * @param {string} [argument] Its first command line argument.
 * @returns {{run: (body: () => void) => void, conclude: () => string}} run()
 *   takes every case in order; conclude() counts those of this share.
 */
function openShare(script, argument = '--part=1/1') {
	const part = /^--part=([1-9])\/([1-9])$/.exec(argument);
	assert(part && Number(part[1]) <= Number(part[2]), `unknown argument ${argument}`);
	const [share, shares] = [Number(part[1]), Number(part[2])];
	if (shares > 1) {
		const registered = loadInventory(REPO_ROOT)
			.checks.filter((check) => check.args[0] === rel('tools.test', path.basename(script)))
			.map((check) => check.args.slice(1).join(' '))
			.sort();
		const expected = Array.from({ length: shares }, (_, index) => `--part=${index + 1}/${shares}`);
		assert.deepEqual(registered, expected, 'the inventory runs every share exactly once');
	}
	let cases = 0;
	let executed = 0;
	return {
		run(body) {
			if (cases++ % shares !== share - 1) return;
			executed++;
			body();
		},
		conclude() {
			assert(executed > 0, 'a share without a case proves nothing');
			return `${executed} of ${cases} case(s)`;
		}
	};
}

module.exports = { openShare };
