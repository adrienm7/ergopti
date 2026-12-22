// tools/test/lib/unit-durations.cjs

/**
 * ==============================================================================
 * MODULE: Unit Durations
 * DESCRIPTION:
 * Says how long a unit of test work is expected to take, so the runners start
 * the longest first and cut the Lua suites into even shards.
 *
 * FEATURES & RATIONALE:
 * 1. unit-durations.json lists only the slow units, measured by
 *    update-unit-durations.cjs. The values order work and nothing
 *    else: a stale or missing entry changes a run's length, never its verdict,
 *    so a unit named there that no longer exists is not an error.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DURATIONS_FILE = path.join(__dirname, '..', 'unit-durations.json');
let table = null;

/**
 * The expected duration of a unit.
 * @param {'js'|'macos'|'linux'} suite The suite that owns the unit.
 * @param {string} unit A JS check id or a Lua test module.
 * @returns {number} Seconds; the suite's typical duration for an unlisted unit.
 */
function expectedSeconds(suite, unit) {
	if (table === null) table = JSON.parse(fs.readFileSync(DURATIONS_FILE, 'utf8'));
	const known = table[suite];
	if (!known) throw new Error(`No durations of the ${suite} suite.`);
	return Object.hasOwn(known.slow, unit) ? known.slow[unit] : known.typical;
}

module.exports = { DURATIONS_FILE, expectedSeconds };
