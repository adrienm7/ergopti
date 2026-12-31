// tools/mutation/ahk-coverage-floor.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Coverage Floor
 * DESCRIPTION:
 * Judges a measure of ahk-line-coverage.cjs against ahk-coverage-floor.json: for
 * each source of the Windows driver, how many of its lines no test runs.
 *
 * FEATURES & RATIONALE:
 * 1. The count is kept by file, so new tests in one file never pay for lines
 *    another one loses, and a file nobody listed must be run whole.
 * 2. It only shrinks: a file with fewer lines left than listed is red too, until
 *    « --shrink » writes the new count.
 * 3. A line whose turn depends on the speed of the host is counted as not run in
 *    « unsteady », with its reason: a lucky run proves nothing about the next.
 * 4. What only a real Windows can run stays among the lines no test runs. The
 *    list « real_windows » says why; it never makes a line count as run.
 * 5. A measure whose suite did not load, or did not finish, proves nothing: it is
 *    refused rather than judged.
 *
 * USAGE:
 *     node ahk-line-coverage.cjs --report=<json>
 *     node ahk-coverage-floor.cjs --report=<json> [--shrink]
 *
 * EXIT CODES: 0 the floor holds, 1 it does not, 2 a wrong command or a measure
 * that is not whole.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const products = require('../lib/product/products.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

/** The folder of both the driver and what it shares: the floor names files from it. */
const SOURCE_FOLDER = path.posix.dirname(rel('ergoptia.windows'));
/** The script a user starts carries the product's name: the floor names its role. */
const ENTRY_SCRIPT = rel('ergoptia.windows', `${products.name('app', 'file_stem')}.ahk`);
const ENTRY_NAME = 'entry script';
const FLOOR_FILE = path.join(REPO_ROOT, rel('tools.lint', 'baselines/ahk-coverage-floor.json'));
const SHOWN_LINES = 20;

const readFloor = () => JSON.parse(fs.readFileSync(FLOOR_FILE, 'utf8'));

/** The totals of a measure, as the floor keeps them. */
function totals(sources) {
	const sum = (count) => sources.reduce((total, entry) => total + count(entry), 0);
	const lines = sum((entry) => entry.lines);
	return { lines, run: lines - sum((entry) => entry.missedLines.length) };
}

/**
 * Compares a measure with the floor.
 * @param {object[]} sources From coverageOf, every source of the driver.
 * @param {{files: Record<string, number>, unsteady: Record<string, {lines: number}>}} floor
 * @returns {{worse: string[], better: string[]}} One sentence for each file.
 */
function judgeFloor(sources, { files, unsteady }) {
	const worse = [];
	const better = [];
	const measured = new Set(sources.map(({ file }) => file));
	for (const { file, missedLines } of sources) {
		const allowed = files[file] ?? 0;
		const margin = unsteady[file]?.lines ?? 0;
		const left = missedLines.length;
		if (left > allowed) {
			const named = missedLines.slice(0, SHOWN_LINES).join(', ');
			const more = left > SHOWN_LINES ? ', …' : '';
			worse.push(`${file}: ${left} lines no test runs, ${allowed} allowed (lines ${named}${more})`);
		} else if (left < allowed - margin)
			better.push(`${file}: ${left} lines no test runs, the floor still says ${allowed}`);
	}
	for (const file of Object.keys(files))
		if (!measured.has(file)) better.push(`${file}: listed and no longer shipped`);
	return { worse, better };
}

/** The floor after a measure: every count that fell, none that rose. */
function shrunk(sources, floor) {
	const files = {};
	for (const { file, missedLines } of sources) {
		const margin = floor.unsteady[file]?.lines ?? 0;
		const allowed = floor.files[file] ?? 0;
		const left = Math.min(allowed, missedLines.length + margin);
		if (left > 0) files[file] = left;
	}
	return { ...floor, measured: totals(sources), files };
}

const writeFloor = (floor) =>
	fs.writeFileSync(FLOOR_FILE, `${JSON.stringify(floor, null, '\t')}\n`);

/**
 * Reads a measure and refuses one that is not whole.
 * @param {{runs: object[], sources: object[]}} report
 * @returns {object[]} Its sources, named from the folder of the driver.
 */
function wholeSources({ runs, sources }) {
	const broken = runs.find(
		({ loadFailures, notRun }) => loadFailures.length > 0 || notRun.length > 0
	);
	if (broken)
		throw new Error(
			`the run ${broken.form} is not whole: ${broken.loadFailures.length} script(s) did not load, ${broken.notRun.length} file(s) did not run`
		);
	if (!runs.some(({ form }) => form === '--all'))
		throw new Error('the measure ran a part of the suite');
	return sources.map((entry) => ({
		...entry,
		file: entry.file === ENTRY_SCRIPT ? ENTRY_NAME : path.posix.relative(SOURCE_FOLDER, entry.file)
	}));
}

/** Judges the report named on the command line. */
function main(args) {
	const report = args
		.find((argument) => argument.startsWith('--report='))
		?.slice('--report='.length);
	const other = args.find(
		(argument) => argument !== '--shrink' && !argument.startsWith('--report=')
	);
	if (!report || other) throw new Error('usage: --report=<json> [--shrink]');
	const sources = wholeSources(JSON.parse(fs.readFileSync(report, 'utf8')));
	const floor = readFloor();
	const { worse, better } = judgeFloor(sources, floor);
	const { lines, run } = totals(sources);
	console.log(`AutoHotkey: ${run} of ${lines} lines run by a test, ${lines - run} not run.`);
	for (const sentence of worse) console.error(`MORE LINES LEFT  ${sentence}`);
	if (args.includes('--shrink')) {
		writeFloor(shrunk(sources, floor));
		console.log(`floor written: ${better.length} file(s) lowered.`);
	} else for (const sentence of better) console.error(`LOWER THE FLOOR  ${sentence}`);
	if (worse.length > 0)
		console.error('Write a test that runs these lines, or delete them if nothing can reach them.');
	return worse.length > 0 || (better.length > 0 && !args.includes('--shrink')) ? 1 : 0;
}

module.exports = { judgeFloor, shrunk, totals, wholeSources };

if (require.main === module)
	try {
		process.exitCode = main(process.argv.slice(2));
	} catch (error) {
		console.error(`ahk-coverage-floor: ${error.message}`);
		process.exitCode = 2;
	}
