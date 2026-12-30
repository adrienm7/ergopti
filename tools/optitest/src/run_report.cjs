// src/run_report.cjs

/**
 * ==============================================================================
 * MODULE: What A Run Prints
 * DESCRIPTION:
 * The lines a person reads: one check that ended, a red with both ends of its output,
 * and the summary of the run.
 *
 * FEATURES & RATIONALE:
 * 1. The end of a call stack often leaves the error out, so a long output shows both
 *    its ends and says how much is missing between them.
 * 2. Each stream has its own ends: a long stdout must not hide how stderr began.
 * 3. Every red comes with the command that runs it alone.
 * ==============================================================================
 */

'use strict';

const EDGE_LINES = 12;
const SLOWEST = 10;

/** The lines of an output, or both its ends when it is long. */
function excerpt(text) {
	const lines = text.trim().split(/\r?\n/);
	const omitted = lines.length - EDGE_LINES * 2;
	if (omitted <= 0) return lines;
	return [
		...lines.slice(0, EDGE_LINES),
		`... ${omitted} lines omitted ...`,
		...lines.slice(-EDGE_LINES)
	];
}

/** A check and the command that runs it alone. */
const named = ({ check }) => [`  ✗ ${check.name}`, `    reproduce: ${check.repro}`];

/**
 * The lines of a red check.
 * @param {object} result The check, how its process ended and what it wrote.
 * @returns {string[]}
 */
function redLines(result) {
	const { status, signal, errorCode } = result;
	const ended = [`status=${status}`, `signal=${signal}`, `error=${errorCode}`];
	return [
		...named(result),
		`    process: ${ended.join(' ').replaceAll('null', 'none')}`,
		...['stdout', 'stderr']
			.filter((stream) => result[stream].trim() !== '')
			.flatMap((stream) => [
				`    ${stream}:`,
				...excerpt(result[stream]).map((line) => `    ${line}`),
				''
			])
	];
}

/**
 * The lines of a check that must reach the log even when it passes.
 * @param {string} stdout What the check wrote.
 * @param {{skipped: string, measured: string}} marks How such a line starts: a case
 *   that did not run here, and a value measured against a bound.
 * @returns {{skipped: string[], measured: string[]}}
 */
function markedLines(stdout, marks) {
	const lines = stdout.split(/\r?\n/);
	const starting = (mark) => lines.filter((line) => line.startsWith(mark));
	return { skipped: starting(marks.skipped), measured: starting(marks.measured) };
}

/** The lines naming the cases that did not run on this host. */
function skippedLines(results) {
	const partial = results.filter((result) => result.skipped.length > 0);
	if (partial.length === 0) return [];
	const cases = partial.flatMap((result) => result.skipped).length;
	return [
		`${cases} case(s) in ${partial.length} check(s) were NOT EXECUTED on this host:`,
		...partial.map(({ check }) => `  - ${check.name} (${check.repro})`),
		''
	];
}

/**
 * The lines that end a run.
 * @param {object[]} results Every check of the run.
 * @param {{noun: string, advice?: string}} words What the run calls a check, and what
 *   it adds when all of them passed.
 * @returns {string[]}
 */
function summaryLines(results, { noun, advice }) {
	const red = results.filter((result) => !result.isGreen);
	const slowest = [...results].sort((a, b) => b.durationMs - a.durationMs).slice(0, SLOWEST);
	const verdict =
		red.length === 0
			? [`✅  All ${results.length} ${noun}(s) passed.`, ...(advice ? [advice] : []), '']
			: [`❌  ${red.length}/${results.length} ${noun}(s) FAILED:`, '', ...red.flatMap(named)];
	return [
		'',
		`Slowest ${noun}s (child wall time):`,
		...slowest.flatMap(({ check, durationMs }) => [
			`  ${durationMs.toFixed(3)} ms — ${check.name}`,
			`    reproduce: ${check.repro}`
		]),
		'',
		'-'.repeat(50),
		...skippedLines(results),
		...verdict
	];
}

module.exports = { markedLines, redLines, summaryLines };
