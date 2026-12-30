// tools/coverage/lua/ledger.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage Ledger
 * DESCRIPTION:
 * Keeps how many lines and functions of each file no test runs, and refuses a
 * change that adds one.
 *
 * FEATURES & RATIONALE:
 * 1. One count per file, never a share of the whole: a well tested file must not
 *    pay for one that is not, and a file the ledger does not name admits nothing.
 * 2. The ledger only shrinks: writing it takes the lower of the two counts, and
 *    nothing here can raise one.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { readByFile } = require('./file-names.cjs');

const LEDGER = path.join(__dirname, 'ledger.json');
const COUNTS = [
	['lines', 'unrunLines'],
	['functions', 'unrunFunctions']
];

/** What the ledger admits for each file. */
function readLedger(file = LEDGER) {
	return readByFile(file);
}

/**
 * Compares a measure with the ledger.
 * @param {Record<string, object>} judged combine().
 * @param {Record<string, {lines: number, functions: number}>} admitted readLedger().
 * @returns {{worse: object[], better: object[]}} The files on each side, with the count that moved,
 *   what was measured and what is admitted.
 */
function compare(judged, admitted) {
	const worse = [];
	const better = [];
	for (const file of new Set([...Object.keys(judged), ...Object.keys(admitted)]))
		for (const [count, field] of COUNTS) {
			const at = judged[file]?.[field] || [];
			const limit = admitted[file]?.[count] || 0;
			if (at.length === limit) continue;
			(at.length > limit ? worse : better).push({
				file,
				count,
				measured: at.length,
				admitted: limit,
				at
			});
		}
	return { worse, better };
}

/** The ledger after a measure: never more than it already admits, no file with nothing left. */
function shrink(judged, admitted) {
	const files = {};
	for (const file of Object.keys(admitted).sort()) {
		const kept = Object.fromEntries(
			COUNTS.map(([count, field]) => [
				count,
				Math.min(admitted[file][count], judged[file]?.[field].length || 0)
			])
		);
		if (kept.lines + kept.functions > 0) files[file] = kept;
	}
	return files;
}

module.exports = { LEDGER, compare, readLedger, shrink };
