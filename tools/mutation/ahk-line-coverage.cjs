// tools/mutation/ahk-line-coverage.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Line Coverage
 * DESCRIPTION:
 * Runs the Windows driver's tests under Wine against a copy of its sources that
 * reports what runs (ahk-statements.cjs), and says which lines no test reaches.
 *
 * FEATURES & RATIONALE:
 * 1. The runs are the ordinary ones (run-ahk-wine-suite.cjs): the unit and meta
 *    tests, the end-to-end corpus and the three starts of the real driver. A
 *    second runner would measure something else than what the gates run.
 * 2. The copy is a sandbox of the mutation tool, so the checkout never holds a
 *    reporting source, and a package source and its mounts count as one file.
 * 3. A test that reads the text of a source is red on the copy: this run says
 *    what executes and never whether a test passes.
 * 4. A line is covered when everything that starts on it ran.
 *
 * USAGE:
 *   node ahk-line-coverage.cjs --report=<json> [--files=<list>] [--budget=<seconds>]
 *       [--workers=<count>] [--source=<glob>] [--keep]
 * A list holds one path below windows/tests/ per line; without it every test runs.
 * --source limits the sources measured; --keep leaves the copy in place.
 * Exit: 0 when measured, 2 usage or host error.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { listPlaces, recordPlaces, recorderScript } = require('./ahk-statements.cjs');
const { openSandboxes, treeFiles } = require('./sandbox.cjs');

const RUNNER = path.join('tools', 'test', 'run-ahk-wine-suite.cjs');
const RECORDER_FILE = 'coverage_recorder.ahk';
const LOGS = 'coverage-logs';
const DEFAULT_BUDGET_S = 7200;

/** Parses the command line. */
function parseArguments(argv) {
	const options = { budget: DEFAULT_BUDGET_S, workers: os.availableParallelism() };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (argument === '--keep') options.keep = true;
		else if (['--report', '--files', '--source'].includes(name) && value)
			options[name.slice(2)] = value;
		else if (['--budget', '--workers'].includes(name) && /^[1-9]\d*$/.test(value || ''))
			options[name.slice(2)] = Number(value);
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.report) throw new Error('name the --report=<json> to write');
	return options;
}

/**
 * The sources the driver ships, one entry for a source and its mounts.
 * @param {string[]} files Every file of the tree.
 * @returns {{file: string, paths: string[], source: string}[]}
 */
function shippedSources(files) {
	const folders = [rel('ergoptia.windows'), rel('ergoptia.shared')].map((folder) => `${folder}/`);
	const kept = files.filter(
		(file) =>
			file.endsWith('.ahk') &&
			!/\/(?:tests|vendor)\//.test(file) &&
			(folders.some((folder) => file.startsWith(folder)) || file.startsWith('packages/'))
	);
	const same = new Map();
	for (const file of kept) {
		const source = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
		const key = `${path.posix.basename(file)}\n${source}`;
		if (!same.has(key)) same.set(key, { source, paths: [] });
		same.get(key).paths.push(file);
	}
	return [...same.values()]
		.map(({ source, paths }) => {
			const mount = paths.find((file) => folders.some((folder) => file.startsWith(folder)));
			return { file: mount, paths, source };
		})
		.filter(({ file }) => file);
}

/** Writes the reporting copies in the sandbox. */
function writeCopies(root, sources) {
	const include = `#Include ${wine.windowsPath(path.join(root, RECORDER_FILE))}`;
	const logs = path.join(root, LOGS);
	fs.mkdirSync(logs);
	fs.writeFileSync(path.join(root, RECORDER_FILE), recorderScript(wine.windowsPath(logs)));
	let next = 1;
	for (const entry of sources) {
		entry.places = listPlaces(entry.source);
		entry.first = next;
		next += entry.places.length;
		const text = recordPlaces(entry.source, entry.places, entry.first, include);
		for (const file of entry.paths) fs.writeFileSync(path.join(root, file), text);
	}
}

/** The numbers every process of the runs reported. */
function readLogs(root) {
	const met = new Set();
	const logs = path.join(root, LOGS);
	for (const name of fs.readdirSync(logs))
		for (const line of fs.readFileSync(path.join(logs, name), 'utf8').split('\n'))
			if (line) met.add(Number(line));
	return met;
}

/**
 * What one source has, and what of it no test ran.
 * @param {{file: string, places: object[], first: number}} entry
 * @param {Set<number>} met The numbers reported.
 * @returns {object} Counts, and the places and lines left, in the order of the file.
 */
function coverageOf({ file, places, first }, met) {
	const missed = places.filter((_, index) => !met.has(first + index));
	const lines = new Set(places.map(({ line }) => line));
	const missedLines = [...new Set(missed.map(({ line }) => line))];
	const entries = places.filter(({ kind }) => kind === 'entry');
	return {
		file,
		places: places.length,
		missed: missed.length,
		lines: lines.size,
		missedLines,
		functions: entries.length,
		missedFunctions: missed
			.filter(({ kind }) => kind === 'entry')
			.map(({ name, line }) => ({ name, line }))
	};
}

/** Runs the suite of the copy once in one of its forms. */
function runSuite(root, options, form) {
	const report = path.join(root, `suite${form.split('=')[0]}.json`);
	const { status } = spawnSync(
		process.execPath,
		[
			path.join(root, RUNNER),
			form,
			`--budget=${options.budget}`,
			`--workers=${options.workers}`,
			`--report=${report}`
		],
		{ cwd: root, stdio: 'inherit' }
	);
	if (status !== 0 && status !== 1) throw new Error(`the suite of the copy ended with ${status}`);
	const { loadFailures, tests, notRun } = JSON.parse(fs.readFileSync(report, 'utf8'));
	return {
		form: form.split('=')[0],
		loadFailures,
		notRun,
		tests: tests.length,
		red: tests
			.filter(({ status: ended }) => ended === 'fail' || ended === 'abort')
			.map(({ file, test, detail }) => ({ file, test, detail: (detail || '').slice(0, 300) }))
	};
}

function main() {
	const options = parseArguments(process.argv.slice(2));
	const files = treeFiles();
	const sources = shippedSources(files);
	const measured = sources.filter(
		({ file }) => !options.source || path.posix.matchesGlob(file, options.source)
	);
	if (measured.length === 0) throw new Error('no source to measure');
	const { roots, dispose } = openSandboxes(1, files);
	const [root] = roots;
	if (options.keep) console.log(`copy: ${root}`);
	try {
		writeCopies(root, measured);
		const forms = options.files
			? [`--files=${path.resolve(options.files)}`]
			: ['--load-check', '--e2e', '--all'];
		const runs = forms.map((form) => runSuite(root, options, form));
		const met = readLogs(root);
		const result = { runs, sources: measured.map((entry) => coverageOf(entry, met)) };
		fs.writeFileSync(options.report, `${JSON.stringify(result, null, '\t')}\n`);
		const sum = (count) => result.sources.reduce((total, entry) => total + count(entry), 0);
		const [lines, missed] = [sum((e) => e.lines), sum((e) => e.missedLines.length)];
		const percent = ((100 * (lines - missed)) / lines).toFixed(2);
		console.log(`AutoHotkey: ${lines - missed} of ${lines} lines run by a test (${percent} %).`);
	} finally {
		if (!options.keep) dispose();
	}
}

module.exports = { coverageOf, shippedSources };

if (require.main === module)
	try {
		main();
	} catch (error) {
		console.error(`ahk-line-coverage: ${error.message}`);
		process.exitCode = 2;
	}
