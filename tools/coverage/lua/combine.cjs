// tools/coverage/lua/combine.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage Result
 * DESCRIPTION:
 * Joins what the suites ran with what each source holds: the lines and the
 * functions of every file that no test runs.
 *
 * FEATURES & RATIONALE:
 * 1. A shared file runs under both interpreters, which do not always give a
 *    statement of several lines the same ones: only the lines both compile
 *    count, and a line one suite ran is run.
 * 2. A file no suite loads is wholly unrun.
 * 3. A line that only closes a block holds no code of its own: the jump the
 *    compiler puts there after an error() call can never run.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { DRIVERS, codeOf, measuredSources } = require('./sources.cjs');

const CLOSES_ONLY = /^\s*(?:(?:end|else)\b|[)\]},;\s])*$/;

const union = (sets) => new Set(sets.flatMap((set) => [...set]));

/** What one copy of a file holds and ran, for each driver that runs it. */
function viewsOf(copies, code, ran) {
	return copies.flatMap(({ path: copy, drivers }) =>
		drivers.map((driver) => ({
			functions: code[driver].get(copy),
			ran: ran[driver].get(copy) || { lines: new Set(), functions: new Set() },
			loaded: ran[driver].has(copy)
		}))
	);
}

/** The lines of a file that count: those every interpreter that ran it compiles, but for closers. */
function countedLines(views, text) {
	const written = text.split('\n');
	const [first, ...others] = views.map(({ functions }) => union(functions.map((f) => f.lines)));
	return [...first].filter(
		(line) => others.every((lines) => lines.has(line)) && !CLOSES_ONLY.test(written[line - 1])
	);
}

/**
 * Judges one file.
 * @param {object[]} views viewsOf().
 * @param {string} text The file.
 * @returns {{lines: number, functions: number, unrunLines: number[], unrunFunctions: number[]}}
 *   Totals, the unrun lines, and the first line of each unrun function.
 */
function judge(views, text) {
	const loaded = views.filter((view) => view.loaded);
	const used = loaded.length > 0 ? loaded : views;
	const ranLines = union(used.map(({ ran }) => ran.lines));
	const ranFunctions = union(used.map(({ ran }) => ran.functions));
	const lines = countedLines(used, text);
	const functions = [...new Set(used[0].functions.map((f) => f.first))];
	return {
		lines: lines.length,
		functions: functions.length,
		unrunLines: lines.filter((line) => !ranLines.has(line)).sort((a, b) => a - b),
		unrunFunctions: functions.filter((first) => !ranFunctions.has(first)).sort((a, b) => a - b)
	};
}

/**
 * Judges every measured file.
 * @param {Record<string, Map<string, object>>} ran What each driver's suite ran, by repository path.
 * @param {{file: string, copies: object[]}[]} [sources] The files to judge.
 * @returns {Record<string, ReturnType<typeof judge>>} By the file people edit.
 */
function combine(ran, sources = measuredSources()) {
	const code = {};
	for (const driver of DRIVERS)
		code[driver] = codeOf(
			driver,
			sources.flatMap(({ copies }) =>
				copies.filter(({ drivers }) => drivers.includes(driver)).map((copy) => copy.path)
			)
		);
	return Object.fromEntries(
		sources.map(({ file, copies }) => [
			file,
			judge(viewsOf(copies, code, ran), fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'))
		])
	);
}

/** The figure of some judged files. */
function total(judged) {
	const sum = { files: 0, lines: 0, unrunLines: 0, functions: 0, unrunFunctions: 0 };
	for (const { lines, functions, unrunLines, unrunFunctions } of judged) {
		sum.files += 1;
		sum.lines += lines;
		sum.functions += functions;
		sum.unrunLines += unrunLines.length;
		sum.unrunFunctions += unrunFunctions.length;
	}
	return sum;
}

module.exports = { CLOSES_ONLY, combine, judge, total };
