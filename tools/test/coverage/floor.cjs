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
 * 3. A measure takes about 45 minutes, so no push makes one: a check of the suite
 *    holds the file to its own totals and to the sources that exist.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { isDeepStrictEqual } = require('node:util');
const ratchet = require('../../lib/quality/literal-ratchet.cjs');
const paths = require('../../lib/repo-paths.cjs');
const { KINDS } = require('./ledger.cjs');

const FLOOR = paths.abs('tools.lint', 'baselines/coverage-baseline.json');
const COMMENT =
	'For each source, how many lines, functions and branches no check executes. A file that is not ' +
	'here is executed whole. Written by « npm run coverage -- --report --shrink » after a measure; ' +
	'the counts only fall.';

/** The floor as it is committed. */
const readFloor = () => JSON.parse(fs.readFileSync(FLOOR, 'utf8'));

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
function judge(measured, floor = readFloor()) {
	requireWhole(measured);
	const { rises } = ratchet.compare(countsOf(measured), floor.files);
	if (rises.length > 0)
		throw new Error(`Less tested than before: test what this change adds\n${rises.join('\n')}`);
}

/** Lowers the floor to what is left; it never rises. */
function shrink(measured) {
	if (fs.existsSync(FLOOR)) judge(measured);
	else requireWhole(measured);
	ratchet.writeBaseline(FLOOR, COMMENT, countsOf(measured));
}

/**
 * What is wrong with a floor, without measuring: a source it names that is measured
 * no more, a kind it does not know, or totals that are not those of its files.
 * @param {{files: object, totals: object}} floor The floor.
 * @param {string[]} sources The measured sources.
 * @returns {string[]} One line per problem.
 */
function floorProblems({ files, totals }, sources) {
	const known = new Set(sources);
	const problems = Object.entries(files).flatMap(([file, left]) => [
		...(known.has(file) ? [] : [`${file} is measured no more: take it out`]),
		...Object.entries(left)
			.filter(
				([kind, count]) => !KINDS.includes(kind) || !(Number.isSafeInteger(count) && count > 0)
			)
			.map(([kind, count]) => `${file}: ${kind} ${count} is no count of what is left`)
	]);
	if (!isDeepStrictEqual({ ...ratchet.totals(files) }, totals))
		problems.push('the totals are not those of the files: write the floor with --shrink');
	return problems;
}

module.exports = { countsOf, floorProblems, judge, readFloor, shrink };
