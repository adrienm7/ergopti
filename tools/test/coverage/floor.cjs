// tools/test/coverage/floor.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Floor
 * DESCRIPTION:
 * Holds, for each source, how many lines, functions and branches no check
 * executes, with the ratchet engine of the repository: the counts only fall.
 *
 * FEATURES & RATIONALE:
 * 1. A file that is not listed is executed whole, so a new file enters at 100 %.
 * 2. A count may fall without being written back at once: some places run only
 *    when two processes meet, and the next run would not see them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { compare } = require('../../lib/quality/literal-ratchet.cjs');
const { KINDS } = require('./ledger.cjs');

const FLOOR = path.join(__dirname, 'floor.json');

/** What is left in each file, without the files that have nothing left. */
function countsOf({ files }) {
	const counts = files.map(({ file, left }) => [
		file,
		Object.fromEntries(
			KINDS.filter((kind) => left[kind].length > 0).map((kind) => [kind, left[kind].length])
		)
	]);
	return Object.fromEntries(counts.filter(([, left]) => Object.keys(left).length > 0));
}

/** Refuses a figure some checks are missing from. */
function requireWhole({ missing, red, cut }) {
	const absent = [...missing, ...red, ...cut];
	if (absent.length > 0)
		throw new Error(`the figure is not whole, measure again: ${absent.join(', ')}`);
}

/** Fails when a file has more left than the floor says. */
function judge(measured, floor = JSON.parse(fs.readFileSync(FLOOR, 'utf8'))) {
	requireWhole(measured);
	const { rises } = compare(countsOf(measured), floor.files);
	if (rises.length > 0)
		throw new Error(`Less tested than before: test what this change adds\n${rises.join('\n')}`);
}

/** Lowers the floor to what is left; it never rises. */
function shrink(measured) {
	const exists = fs.existsSync(FLOOR);
	if (exists) judge(measured);
	else requireWhole(measured);
	const text = JSON.stringify({ files: countsOf(measured) }, null, '\t');
	fs.writeFileSync(FLOOR, `${text}\n`);
}

module.exports = { countsOf, judge, shrink };
