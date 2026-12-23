// tools/dev/bench-ahk-compare.cjs

/**
 * ==============================================================================
 * MODULE: Two Versions Of The Windows Driver, In Turn
 * DESCRIPTION:
 * Times the keystroke callbacks and the boot of this checkout and of another one,
 * alternately, on one Windows machine, and prints the medians side by side.
 *
 * FEATURES & RATIONALE:
 * 1. One machine: two hosted runners differ by a factor of two, more than any
 *    change worth measuring, so figures of two runs never compare.
 * 2. Rounds in turn, their order swapped each time: a machine that warms up or
 *    slows down shifts both sides alike.
 * 3. A used driver: every hotstring family and the metrics are on, three personal
 *    hotstring files are read, and the boots of a side share one folder, so its
 *    caches are filled as on a user's PC.
 * 4. Report only. The gates are counts, in the suites and the startup smoke.
 *
 * Usage: node bench-ahk-compare.cjs <baseline checkout> [--rounds=6]
 *   Both checkouts need their dependencies; ERGOPTI_AHK_EXE names AutoHotkey.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { writeUsedConfiguration } = require('./lib/ahk-used-config.cjs');

const DEFAULT_ROUNDS = 6;
const BOOTS_PER_ROUND = 3;
// A menu row is one step of the tray's own stage.
const STAGE_TIME =
	/(?:Boot stage|Pre-logger phase) '((?!menu row)[^']+)'(?: step '([^']+)':| resources:) wall=([\d.]+) ms/g;

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{baseline: string, rounds: number}}
 */
function parseArgs(args) {
	const roundsArg = args.find((arg) => arg.startsWith('--rounds='));
	const folders = args.filter((arg) => arg !== roundsArg);
	const rounds = roundsArg ? Number(roundsArg.slice('--rounds='.length)) : DEFAULT_ROUNDS;
	if (
		folders.length !== 1 ||
		folders[0].startsWith('--') ||
		!Number.isInteger(rounds) ||
		rounds < 1
	)
		throw new Error(`Usage: <baseline checkout> [--rounds=${DEFAULT_ROUNDS}]`);
	return { baseline: path.resolve(folders[0]), rounds };
}

/**
 * The middle of a list of figures.
 * @param {number[]} values At least one.
 * @returns {number}
 */
function median(values) {
	const sorted = [...values].sort((a, b) => a - b);
	return (sorted[(sorted.length - 1) >> 1] + sorted[sorted.length >> 1]) / 2;
}

/**
 * The figures in one benchmark's output: the callbacks of a keystroke in
 * microseconds, and the measured boots' times to the watcher that serves the
 * first key and to the ready driver, then each of their stages, in milliseconds.
 * @param {string} output One JSON object per line, among other lines.
 * @returns {[string, number][]} Name and value; a name may come several times.
 */
function readFigures(output) {
	const figures = [];
	for (const line of output.split(/\r?\n/)) {
		if (!line.startsWith('{')) continue;
		const row = JSON.parse(line);
		if (row.callback)
			figures.push(
				[`${row.callback} median us`, row.median_us],
				[`${row.callback} p99 us`, row.p99_us]
			);
		if (!row.timing || row.warmup) continue;
		const log = row.timing.join('\n');
		const loaded = /Pre-logger initialization[^\n]*?~(\d+) ms/.exec(log);
		const watcher = /Prefix watcher started: \+\d+ ms \(total (\d+) ms\)/.exec(log);
		const ready = /Boot complete in (\d+) ms/.exec(log);
		if (loaded && watcher) figures.push(['boot to first key ms', +loaded[1] + +watcher[1]]);
		if (ready) figures.push(['boot to ready ms', +ready[1]]);
		for (const [, stage, step, wall] of log.matchAll(STAGE_TIME))
			figures.push([`${step ? `${stage}, ${step}` : stage} ms`, +wall]);
	}
	return figures;
}

/**
 * Runs one benchmark of a checkout.
 * @param {string} checkout Its root.
 * @param {string[]} args The script, from the root, and its arguments.
 * @returns {string} What it printed.
 */
function runBenchmark(checkout, args) {
	const child = spawnSync(process.execPath, args, {
		cwd: checkout,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	if (child.status !== 0)
		throw new Error(`${args[0]} failed in ${checkout}: ${child.error?.message || child.stderr}`);
	return child.stdout;
}

/**
 * One line per figure: both medians and the change.
 * @param {Map<string, number[]>} before Figures of the baseline.
 * @param {Map<string, number[]>} after Figures of this checkout.
 * @returns {string[]}
 */
function comparisonLines(before, after) {
	return [...after].map(([name, values]) => {
		const now = median(values);
		if (!before.has(name)) return `${name}: ${now.toFixed(1)} (not in the baseline)`;
		const was = median(before.get(name));
		const change = ((now - was) / was) * 100;
		return `${name}: ${was.toFixed(1)} -> ${now.toFixed(1)} (${change >= 0 ? '+' : ''}${change.toFixed(0)} %, n=${values.length})`;
	});
}

function main() {
	const { baseline, rounds } = parseArgs(process.argv.slice(2));
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-compare-benchmark-'));
	const sides = [
		{ root: baseline, name: 'before' },
		{ root: repoPaths.REPO_ROOT, name: 'after' }
	].map((side) => ({ ...side, figures: new Map(), config: path.join(scratch, side.name) }));
	try {
		for (const side of sides)
			writeUsedConfiguration(side.config, path.join(side.root, repoPaths.rel('ergoptia.windows')));
		const tools = repoPaths.rel('tools', 'dev');
		for (let round = 0; round < rounds; round++)
			for (const side of round % 2 ? [...sides].reverse() : sides) {
				const output = [
					[`${tools}/bench-ahk-keystroke.cjs`, '--rounds=2'],
					[
						`${tools}/bench-ahk-startup.cjs`,
						`--config-dir=${side.config}`,
						`--samples=${BOOTS_PER_ROUND}`,
						'--menu-latency'
					]
				].map((args) => runBenchmark(side.root, args));
				for (const [name, value] of readFigures(output.join('\n')))
					side.figures.set(name, [...(side.figures.get(name) || []), value]);
			}
		console.log(comparisonLines(sides[0].figures, sides[1].figures).join('\n'));
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(error);
		process.exitCode = 1;
	}
}

module.exports = { comparisonLines, parseArgs, readFigures };
