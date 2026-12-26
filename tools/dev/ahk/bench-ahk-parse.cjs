// tools/dev/ahk/bench-ahk-parse.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Parse-Cost Benchmark
 * DESCRIPTION:
 * Times AutoHotkey's /validate (load and parse the whole include graph, run
 * nothing) on the real entry and on copies of it without one group of
 * top-level includes, so the parse share of each subsystem is measured rather
 * than inferred from its size.
 *
 * FEATURES & RATIONALE:
 * 1. Private copy: the entries without a group are written into a copy of the
 *    driver code (createStartupCodeFixture), never into the checkout.
 * 2. Interleaved rounds: one sample of every variant per round, so a load
 *    change on the PC shifts all variants alike. The paired difference to the
 *    full entry in the same round is the figure to read; the minimum is the
 *    quiet-machine estimate.
 * 3. Load-time only: /validate stops before the auto-execute section, so the
 *    figures exclude AutoHotkey's process start differences only by the
 *    trivial-script baseline printed first.
 * 4. A group removes the matching top-level #Include lines of the entry; the
 *    files those lines pull in transitively go with them. References into a
 *    removed group are only warnings (#Warn VarUnset is off), so the copy still
 *    loads to its end.
 * 5. Reading and parsing apart: « one file » holds every included file merged into
 *    one, as the compiled executable embeds it, and « one file, code only » the
 *    same without its comment lines. What they save is the opening of the files
 *    and the reading of the comments.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const {
	createStartupCodeFixture,
	STARTUP_SCRATCH_REMOVAL
} = require('../../test/lib/ahk-startup-fixture.cjs');
const { mergeIncludes } = require('../../lib/drivers/ahk-include-merge.cjs');

const ROOT = path.resolve(__dirname, '../../..');
const WINDOWS = path.join(ROOT, 'apps/ergoptia/src/windows');
// The entry script's name has one declaration, shared with every driver.
const ENTRY = JSON.parse(
	fs.readFileSync(
		path.join(ROOT, 'apps/ergoptia/src/_shared/core/text/data/identifiers.json'),
		'utf8'
	)
).app.ahk;

// The top-level folders whose share is worth knowing on its own.
const FOLDERS = [
	'hotstrings',
	'metrics',
	'layouts',
	'settings',
	'updater',
	'diagnostics',
	'vendor'
];

// The AI block is every top-level include of the AI runtime, its shared data and
// its generated tables; the other groups are top-level folders.
const DEFAULT_GROUPS = {
	ai: /^#Include\s+(\*i\s+)?(ai[\\/]|\.\.[\\/]_shared[\\/]ai[\\/]|_generated\/(prompt_builder|llm_profiles_data)\.ahk|core\/ui\/ui\/tooltip\/tooltip_llm\.ahk)/,
	uia: /^#Include\s+(\*i\s+)?vendor[\\/]UIA\.ahk/,
	ai_graph: /^#Include\s+ai[\\/]graph\.ahk/,
	...Object.fromEntries(
		FOLDERS.map((folder) => [folder, new RegExp(`^#Include\\s+(\\*i\\s+)?${folder}[\\\\/]`)])
	)
};

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{rounds: number, groups: string[]}}
 */
function parseArgs(args) {
	const options = { rounds: 8, groups: Object.keys(DEFAULT_GROUPS) };
	for (const arg of args) {
		const match = /^--(rounds|groups)=(.+)$/.exec(arg);
		if (!match) throw new Error(`Unknown argument: ${arg} (use --rounds=N --groups=ai,updater).`);
		if (match[1] === 'rounds') {
			options.rounds = Number(match[2]);
			if (!Number.isInteger(options.rounds) || options.rounds < 1)
				throw new Error('--rounds must be a positive integer.');
		} else {
			options.groups = match[2].split(',');
			for (const group of options.groups)
				if (!DEFAULT_GROUPS[group])
					throw new Error(
						`Unknown group ${group}; known: ${Object.keys(DEFAULT_GROUPS).join(', ')}.`
					);
		}
	}
	return options;
}

/**
 * Times one /validate run.
 * @param {string} ahk The interpreter.
 * @param {string} script The script to load.
 * @returns {number} Milliseconds of wall time.
 */
function validateOnce(ahk, script) {
	const started = process.hrtime.bigint();
	const result = spawnSync(ahk, ['/ErrorStdOut=UTF-8', '/validate', script], {
		cwd: path.dirname(script),
		encoding: 'utf8',
		timeout: 120000,
		windowsHide: true
	});
	const elapsed = Number(process.hrtime.bigint() - started) / 1e6;
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(
			`${path.basename(script)} did not load (exit ${result.status}): ${(result.stdout + result.stderr).trim().slice(0, 400)}`
		);
	return elapsed;
}

/**
 * Summarises samples.
 * @param {number[]} values Milliseconds.
 * @returns {string} min / median / max.
 */
function summary(values) {
	const sorted = [...values].sort((a, b) => a - b);
	const pick = (q) =>
		Math.round(sorted[Math.min(sorted.length - 1, Math.floor(q * sorted.length))]);
	return `min ${pick(0)} med ${pick(0.5)} max ${pick(1)}`;
}

/**
 * Writes the whole graph as one file, with and without its comment lines.
 * @param {string} windows The private copy of the driver.
 * @returns {[string, string, number][]} Variants: name, script, includes removed.
 */
function mergedVariants(windows) {
	return [
		['one file', false],
		['one file, code only', true]
	].map(([name, strip]) => {
		const { text, files } = mergeIncludes(path.join(windows, ENTRY), { strip });
		const file = path.join(windows, `_bench_parse_merged_${strip ? 'code' : 'all'}.ahk`);
		fs.writeFileSync(file, text);
		console.log(`${name}: ${files} files, ${Math.round(Buffer.byteLength(text) / 1024)} KB.`);
		return [name, file, 0];
	});
}

/** Runs the benchmark. */
function main() {
	const options = parseArgs(process.argv.slice(2));
	const ahk = process.env.ERGOPTI_AHK_EXE || 'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe';
	if (!fs.existsSync(ahk)) throw new Error('AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.');
	const container = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-parse-bench-'));
	let fixture = null;
	try {
		fixture = createStartupCodeFixture(container, WINDOWS);
		const entryText = fs.readFileSync(path.join(fixture.windows, ENTRY), 'utf8');
		const entryLines = entryText.split('\n');
		const baseline = path.join(fixture.windows, '_bench_parse_baseline.ahk');
		fs.writeFileSync(baseline, '\uFEFFx := 1\n');
		const variants = [['full', path.join(fixture.windows, ENTRY), 0]];
		for (const group of options.groups) {
			const kept = entryLines.filter((line) => !DEFAULT_GROUPS[group].test(line.trim()));
			const removed = entryLines.length - kept.length;
			if (!removed) throw new Error(`Group ${group} matches no top-level #Include of ${ENTRY}.`);
			const file = path.join(fixture.windows, `_bench_parse_without_${group}.ahk`);
			fs.writeFileSync(file, kept.join('\n'));
			variants.push([`without ${group}`, file, removed]);
		}
		variants.push(...mergedVariants(fixture.windows));
		const samples = new Map(variants.map(([name]) => [name, []]));
		const baselineSamples = [];
		for (let round = 0; round < options.rounds; round++) {
			baselineSamples.push(validateOnce(ahk, baseline));
			for (const [name, file] of variants) samples.get(name).push(validateOnce(ahk, file));
		}
		console.log(`AutoHotkey /validate, ${options.rounds} interleaved round(s), wall ms.`);
		console.log(`trivial script: ${summary(baselineSamples)}`);
		const full = samples.get('full');
		for (const [name, , removed] of variants) {
			const values = samples.get(name);
			const line = `${name}${removed ? ` (${removed} top-level include(s) removed)` : ''}: ${summary(values)}`;
			if (name === 'full') {
				console.log(line);
				continue;
			}
			const saved = values.map((value, index) => full[index] - value);
			console.log(`${line}; saved per round ${summary(saved)}`);
		}
	} finally {
		if (fixture) fixture.close();
		fs.rmSync(container, STARTUP_SCRATCH_REMOVAL);
	}
}

main();
