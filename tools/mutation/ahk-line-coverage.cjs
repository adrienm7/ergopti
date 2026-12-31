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
 * 3. A test that reads the text of a source is red on the copy and stops early.
 *    The files of the red tests run again with each source as it is and its
 *    reporting copy beside it, which the « #Include » lines then name. The first
 *    form is still needed: a child script a test writes includes the source itself.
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
const { REPO_ROOT, rel, expand: repoPath } = require('../lib/repo-paths.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { listPlaces, recordPlaces, recorderScript } = require('./ahk-statements.cjs');
const { openSandboxes, treeFiles } = require('./sandbox.cjs');

const RUNNER = rel('tools.test', 'run-ahk-wine-suite.cjs');
const RECORDER_FILE = 'coverage_recorder.ahk';
const LOGS = 'coverage-logs';
// Not « .ahk »: the tests that scan the driver's sources must meet each function once.
const BESIDE = '.coverage';
const INCLUDE = /^([ \t]*#Include[ \t]+)([^\r\n;]+?\.ahk)(?=[ \t]*(?:;.*)?\r?$)/gim;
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
			(folders.some((folder) => file.startsWith(folder)) ||
				file.startsWith(repoPath('{packages}/')))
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

/**
 * Lists and numbers the places of every source.
 * The function Hotkey's « HotIf » finds a written criterion by its text, so one a
 * source quotes keeps it: the functions it calls are places of their own.
 * @param {{source: string}[]} sources Each one gets its places and its first number.
 */
function numberPlaces(sources) {
	const text = sources.map(({ source }) => source).join('\n');
	const quoted = (criterion) =>
		text.includes(`'${criterion}'`) || text.includes(`"${criterion.replace(/"/g, '`"')}"`);
	let next = 1;
	for (const entry of sources) {
		entry.places = listPlaces(entry.source).filter(
			({ kind, start, end }) => kind !== 'criterion' || !quoted(entry.source.slice(start, end))
		);
		entry.first = next;
		next += entry.places.length;
	}
}

/** Writes the reporting copies in the sandbox. */
function writeCopies(root, sources) {
	const include = `#Include ${wine.windowsPath(path.join(root, RECORDER_FILE))}`;
	const logs = path.join(root, LOGS);
	fs.mkdirSync(logs);
	fs.writeFileSync(path.join(root, RECORDER_FILE), recorderScript(wine.windowsPath(logs)));
	numberPlaces(sources);
	for (const entry of sources) {
		entry.text = recordPlaces(entry.source, entry.places, entry.first, include);
		for (const file of entry.paths) fs.writeFileSync(path.join(root, file), entry.text);
	}
}

/**
 * Makes the include lines of a script name the reporting copy that stands beside a source.
 * @param {string} text The script.
 * @param {string} file Its repository-relative path.
 * @param {Set<string>} copied The sources that have a copy.
 * @returns {string}
 */
function includeCopies(text, file, copied) {
	const folder = path.posix.dirname(file);
	const tests = `${rel('ergoptia.windows')}/tests`;
	return text.replace(INCLUDE, (line, directive, target) => {
		const written = target.replace(/\\/g, '/').replace(/^["']|["']$/g, '');
		const named = /^%A_ScriptDir%\//i.test(written)
			? path.posix.join(tests, written.replace(/^%A_ScriptDir%\//i, ''))
			: path.posix.join(folder, written.replace(/^%A_LineFile%\/\.\.\//i, ''));
		return copied.has(named) ? `${directive}${target.replace(/\.ahk$/i, BESIDE)}` : line;
	});
}

/** Puts the sources back and their reporting copies beside them, for the tests that read them. */
function standBeside(root, sources, files) {
	const copied = new Set(sources.flatMap(({ paths }) => paths));
	const write = (file, text) => fs.writeFileSync(path.join(root, file), text);
	for (const { paths, source, text } of sources)
		for (const file of paths) {
			write(file, source);
			write(file.replace(/\.ahk$/, BESIDE), includeCopies(text, file, copied));
		}
	const suite = `${rel('ergoptia.windows')}/tests/`;
	for (const file of files) {
		if (copied.has(file) || !file.endsWith('.ahk')) continue;
		if (!file.startsWith(suite) && !file.includes('/tests/windows/')) continue;
		const text = fs.readFileSync(path.join(root, file), 'utf8');
		const named = includeCopies(text, file, copied);
		if (named !== text) write(file, named);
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
		const red = [...new Set(runs.at(-1).red.map(({ file }) => file))];
		if (red.length > 0) {
			const list = path.join(root, 'red-files.txt');
			fs.writeFileSync(list, `${red.join('\n')}\n`);
			standBeside(root, measured, files);
			runs.push(runSuite(root, options, `--files=${list}`));
		}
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

module.exports = { coverageOf, includeCopies, numberPlaces, shippedSources };

if (require.main === module)
	try {
		main();
	} catch (error) {
		console.error(`ahk-line-coverage: ${error.message}`);
		process.exitCode = 2;
	}
