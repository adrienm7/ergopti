// tools/test/run-ahk-wine-suite.cjs

/**
 * ==============================================================================
 * MODULE: Windows Suite under Wine
 * DESCRIPTION:
 * Runs the Windows driver's AutoHotkey tests on a Linux host: first the load
 * check of the three entry points, then the listed test files (or all of them)
 * over several Wine desktops. The Windows CI stays the authority; this run
 * catches, before a push, what does not depend on a real Windows.
 *
 * FEATURES & RATIONALE:
 * 1. The load check comes first and alone: a reserved word or a missing include
 *    stops the whole suite from loading, and three /validate runs show it in
 *    seconds. /validate is itself checked against a valid and a broken script
 *    before its answer is believed. Asked for alone, the load check also starts
 *    the real driver in three user states (lib/wine-boot.cjs).
 * 2. Files are cut into small batches served to one desktop per worker. A batch
 *    that aborts or stalls keeps the results it wrote; the file that ended it is
 *    replayed alone and the others without it, so one crash hides no neighbour. The tests of that
 *    file that never started then run without the test that ended it.
 * 3. A test Wine cannot pass is listed with its cause in ahk-wine-ledger.json.
 *    A red outside the ledger fails the run; a listed test that passes fails it
 *    too, so the ledger only shrinks.
 * 4. One time budget for a list. Files are run in the order given, and those the
 *    budget leaves out are named as not run, never counted as passed. --all has none
 *    unless one is asked for, and is red when that one leaves a file out: half of the
 *    suite once stood for all of it (2026-12-31).
 *
 * USAGE:
 *   node run-ahk-wine-suite.cjs --load-check | --e2e
 *   node run-ahk-wine-suite.cjs --files=<list> | --all
 *       [--with-meta] [--isolate] [--shuffle=<seed>] [--driver=<windows folder>] [--workers=N] [--budget=<seconds>] [--report=<json>]
 * --driver names another checkout's Windows driver, at the place it has there.
 * A list holds one path below windows/tests/ per line; --with-meta appends every
 * meta test, which reads the driver's sources and so watches the whole change;
 * --isolate gives each file its own process, which separates a red of the file
 * from one an earlier file caused.
 * --shuffle runs files and tests in the order of a seed, to find a test that needs
 * what another one left; the same seed replays the same order.
 * Exit: 0 green, 1 red, 2 usage or host error.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { MODULE_TESTS, runnerPath } = require('../lib/drivers/driver-tests.cjs');
const wine = require('./lib/wine-host.cjs');
const ledger = require('./lib/ahk-wine-ledger.cjs');
const { batchesOf, gatherSources, replayArguments } = require('./lib/wine-batches.cjs');
const { bootDriver } = require('./lib/wine-boot.cjs');
const { OWNER_VARIABLE, ownerOf, removeLeftRunners } = require('./lib/private-runners.cjs');
const { seeded, shuffled } = require('./lib/stress-plan.cjs');
const {
	E2E_RUNNER,
	STALL_MS,
	abortedFile,
	joinResults,
	sortBatch
} = require('./lib/wine-batch-results.cjs');

const WINDOWS = 'ergoptia.windows';
const RUNNER = 'run_all.ahk';
const ENTRY_POINTS = [
	`${require('#products').name('app', 'file_stem')}.ahk`,
	`tests/${RUNNER}`,
	`tests/${E2E_RUNNER}`
];
const LOAD_TIMEOUT_MS = 60000;
// Loading the suite costs about 6 s, so a batch must hold clearly more work.
const BATCH_FILES = 60;
// Runs the tests given to runFiles in the order given.
const LISTED = 'listed';
const POLL_MS = 250;
// The files of a menu change and every meta test take 450 s on 4 idle cores; the
// Lua suites that run beside them in a pre-push check took them past 600 s.
const LIST_BUDGET_S = 900;

// ==================================================
// ==================================================
// ======= 1/ Running one AutoHotkey process ========
// ==================================================
// ==================================================

/**
 * Runs AutoHotkey on one desktop until it exits, stalls or meets the deadline.
 * @param {object} session Open wine-host session.
 * @param {object} desktop One of its desktops.
 * @param {string[]} args AutoHotkey arguments.
 * @param {{cwd: string, env?: object, watch?: string, stallMs: number, deadline?: number}} options
 *   watch names the file whose growth proves progress.
 * @returns {Promise<{status: number|null, stopped: string|null, output: string}>}
 */
function runAhk(session, desktop, args, options) {
	return new Promise((resolve, reject) => {
		const child = spawn('wine', [session.ahk, '/ErrorStdOut', ...args], {
			cwd: options.cwd,
			env: { ...desktop.env, ...options.env },
			stdio: ['ignore', 'pipe', 'pipe']
		});
		let output = '';
		let stopped = null;
		let size = -1;
		let progress = Date.now();
		for (const stream of [child.stdout, child.stderr])
			stream.setEncoding('utf8').on('data', (text) => (output += text));
		const timer = setInterval(() => {
			const now = Date.now();
			if (options.watch && fs.existsSync(options.watch)) {
				const current = fs.statSync(options.watch).size;
				if (current !== size) {
					size = current;
					progress = now;
				}
			}
			if (options.deadline && now > options.deadline) stopped = 'budget';
			else if (now - progress > options.stallMs) stopped = 'stall';
			if (stopped) {
				clearInterval(timer);
				session.kill(desktop);
			}
		}, POLL_MS);
		child.on('error', (error) => {
			clearInterval(timer);
			reject(error);
		});
		child.on('exit', (status) => {
			clearInterval(timer);
			// A child the script left behind would hold the output pipes open.
			session.stop(desktop).then(() => resolve({ status, stopped, output }), reject);
		});
	});
}

// ==================================================
// ==================================================
// ======= 2/ Load check ============================
// ==================================================
// ==================================================

/**
 * Loads the driver's entry points without running them.
 * @param {object} session Open session.
 * @param {string} driver The checkout's windows/ folder.
 * @returns {Promise<{file: string, output: string}[]>} The files that do not load.
 */
async function loadCheck(session, driver) {
	const validate = (desktop, cwd, file) =>
		runAhk(session, desktop, ['/validate', file.replace(/\//g, '\\')], {
			cwd,
			stallMs: LOAD_TIMEOUT_MS
		});
	const proof = path.join(session.root, 'ran.txt');
	const probes = { 'valid.ahk': 'FileAppend("ran", "ran.txt")', 'broken.ahk': 'Value := (1 +' };
	for (const [name, body] of Object.entries(probes))
		fs.writeFileSync(path.join(session.root, name), `\uFEFF${body}\n`);
	const valid = await validate(session.desktops[0], session.root, 'valid.ahk');
	const broken = await validate(session.desktops[0], session.root, 'broken.ahk');
	if (valid.status !== 0 || broken.status === 0 || fs.existsSync(proof))
		throw new Error(
			`/validate cannot be trusted here: valid script ${valid.status}, broken script ${broken.status}, executed ${fs.existsSync(proof)}: ${valid.output}${broken.output || '(the broken script said nothing)'}`
		);
	const queue = [...ENTRY_POINTS];
	const failures = [];
	await Promise.all(
		session.desktops.map(async (desktop) => {
			for (let file = queue.shift(); file; file = queue.shift()) {
				const started = Date.now();
				const result = await validate(desktop, driver, file);
				const seconds = ((Date.now() - started) / 1000).toFixed(1);
				const loads = result.status === 0;
				console.log(`  ${loads ? 'loads' : 'DOES NOT LOAD'}: ${file} (${seconds} s)`);
				if (!loads)
					failures.push({ file, output: result.output.trim() || `no answer (${result.stopped})` });
			}
		})
	);
	return failures;
}

// ==================================================
// ==================================================
// ======= 3/ Test batches ==========================
// ==================================================
// ==================================================

/**
 * Runs some test files in one AutoHotkey process. The end-to-end runner is its
 * own single file and takes no --files list.
 * @param {object[]|null} only The tests to run; null runs every test of the files.
 * @param {number|string} [shuffle] The seed of the order, or LISTED for the order of only.
 * @returns {Promise<{tests: object[], empty: boolean, stopped: string|null, status: number|null, output: string}>}
 */
async function runFiles(session, desktop, tests, files, only, deadline, shuffle) {
	const dir = fs.mkdtempSync(path.join(session.root, 'batch-'));
	const at = (name) => path.join(dir, name);
	const alone = files[0] === E2E_RUNNER;
	removeLeftRunners(tests);
	fs.writeFileSync(at('files.txt'), `${files.join('\n')}\n`);
	if (only) fs.writeFileSync(at('names.txt'), `${only.map(({ test }) => test).join('\n')}\n`);
	const result = await runAhk(
		session,
		desktop,
		[
			...(alone
				? [E2E_RUNNER.replace(/\//g, '\\')]
				: [RUNNER, `--files=${wine.windowsPath(at('files.txt'))}`]),
			`--dump-plan=${wine.windowsPath(at('plan.tsv'))}`,
			...(only ? [`--list=${wine.windowsPath(at('names.txt'))}`] : []),
			...(shuffle === LISTED ? ['--list-order'] : shuffle ? [`--shuffle=${shuffle}`] : [])
		],
		{
			cwd: tests,
			env: {
				ERGOPTI_AHK_RESULTS_FILE: wine.windowsPath(at('results.tap')),
				[OWNER_VARIABLE]: ownerOf(desktop)
			},
			watch: at('results.tap'),
			stallMs: STALL_MS,
			deadline
		}
	);
	removeLeftRunners(tests, desktop);
	const read = (name) => (fs.existsSync(at(name)) ? fs.readFileSync(at(name), 'utf8') : '');
	const tap = read('results.tap');
	const joined = joinResults(read('plan.tsv'), tap);
	fs.rmSync(dir, { recursive: true, force: true });
	return { ...result, tests: joined, empty: /^1\.\.0$/m.test(tap) && result.status === 1 };
}

/**
 * Runs test files over every desktop of a session.
 * @param {object} session Open session.
 * @param {string} driver The checkout's windows/ folder.
 * @param {string[]} files Paths below tests/, in the order to run them.
 * @param {number} deadline Epoch milliseconds after which no test runs.
 * @param {{isolate?: boolean, shuffle?: number}} [order] Whether each file gets its
 *   own process, and the seed of the order of the tests.
 * @returns {Promise<{tests: object[], notRun: string[], processes: string[][]}>} One entry
 *   per test, the files the budget left out, and the files each process ran.
 */
async function runSuite(session, driver, files, deadline, { isolate, shuffle } = {}) {
	const testsDir = path.join(driver, 'tests');
	const share = Math.min(BATCH_FILES, Math.ceil(files.length / session.desktops.length));
	const size = isolate ? 1 : Math.max(1, share);
	// An order asked for, or a process per file, is kept as asked.
	const batches =
		isolate || shuffle
			? batchesOf(files, size)
			: gatherSources(files, size, session.desktops.length);
	const queue = batches.map((batch) => ({ files: batch, only: null }));
	const tests = [];
	const notRun = [];
	const processes = [];
	let done = 0;
	const accept = ({ files: batch }, result) => {
		const { complete, lost, culprit, reason } = sortBatch(batch, result);
		tests.push(...complete);
		if (complete.length > 0) processes.push(batch);
		if (lost.length === 0) return;
		if (result.stopped === 'budget') {
			notRun.push(...lost);
			return;
		}
		if (batch.length === 1) {
			const { results, unreached } = abortedFile(lost[0], result.tests, reason);
			tests.push(...results);
			// One test fewer each time, so this ends.
			if (unreached.length > 0) queue.unshift({ files: batch, only: unreached });
			return;
		}
		console.log(`  replaying ${culprit} alone: ${reason}`);
		// The culprit alone, then its neighbours together without it.
		queue.unshift({ files: [culprit], only: null });
		const others = lost.filter((file) => file !== culprit);
		if (others.length > 0) queue.unshift({ files: others, only: null });
	};
	await Promise.all(
		session.desktops.map(async (desktop) => {
			for (let batch = queue.shift(); batch; batch = queue.shift()) {
				if (Date.now() > deadline) {
					notRun.push(...batch.files);
					continue;
				}
				accept(
					batch,
					await runFiles(session, desktop, testsDir, batch.files, batch.only, deadline, shuffle)
				);
				done += 1;
				if (process.stdout.isTTY || done % 5 === 0)
					console.log(`  ${tests.length} tests done, ${queue.length} batch(es) waiting`);
			}
		})
	);
	return { tests, notRun, processes };
}

/**
 * Lists every test file the runner includes, itself or through another test file.
 * @param {string} driver The checkout's windows/ folder.
 * @returns {string[]} Paths below tests/, in the order AutoHotkey reads them.
 */
function allFiles(driver) {
	const root = path.resolve(driver, path.relative(repoPaths.rel(WINDOWS), ''));
	const tests = `${repoPaths.rel(WINDOWS)}/tests/`;
	const found = new Set();
	const follow = (file) => {
		const source = fs.readFileSync(path.join(root, file), 'utf8');
		for (const [, target] of source.matchAll(/^#Include (?:\*i )?([^\s;"]+\.ahk)/gim)) {
			// AutoHotkey resolves a relative path from the folder of the including file.
			// %A_LineFile%/.. names that same folder, and %A_ScriptDir% the runner's.
			const relative = target.replace(/\\/g, '/').replace(/^%A_LineFile%\/\.\.\//i, '');
			const scriptDir = /^%A_ScriptDir%\//i;
			const included = scriptDir.test(relative)
				? relative.replace(scriptDir, tests)
				: path.posix.join(path.posix.dirname(file), relative);
			// The list of the tests the modules keep is followed, and is no test itself.
			if (included === MODULE_TESTS) follow(included);
			const named = runnerPath(included);
			const test = named.startsWith(tests) ? named.slice(tests.length) : '';
			if (!/^(?:meta|unit)\//.test(test) || found.has(test)) continue;
			if (!fs.existsSync(path.join(root, included))) continue;
			found.add(test);
			follow(included);
		}
	};
	follow(tests + RUNNER);
	return [...found];
}

// ==================================================
// ==================================================
// ======= 4/ Entry point ===========================
// ==================================================
// ==================================================

/** The search of an earlier test that turned one red. */
const CULPRIT = `node ${path.relative(repoPaths.REPO_ROOT, path.join(__dirname, 'find-order-culprit.cjs'))}`;

/** A command with its arguments quoted for a POSIX shell. */
const asCommand = (command, words) =>
	[command, ...words.map((word) => `'${word.replaceAll("'", `'\\''`)}'`)].join(' ');

/** Reads the command line. */
function parseArguments(argv) {
	const options = {
		driver: repoPaths.abs(WINDOWS),
		workers: Math.max(1, os.availableParallelism())
	};
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (['--load-check', '--e2e', '--all', '--with-meta', '--isolate'].includes(name))
			options[name.slice(2)] = true;
		else if (['--driver', '--files', '--report'].includes(name) && value)
			options[name.slice(2)] = path.resolve(value);
		else if (
			['--workers', '--budget', '--shuffle'].includes(name) &&
			/^[1-9]\d*$/.test(value || '')
		)
			options[name.slice(2)] = Number(value);
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (['load-check', 'e2e', 'files', 'all'].filter((name) => options[name]).length !== 1)
		throw new Error('give exactly one of --load-check, --e2e, --files=<list> and --all');
	// A missing working folder makes Node report Wine itself as missing.
	if (!fs.existsSync(options.driver)) throw new Error(`no Windows driver at ${options.driver}`);
	if (options.e2e) options.workers = 1;
	options.budget ??= options.all ? Infinity : LIST_BUDGET_S;
	return options;
}

/**
 * The files to run, the change's own first: the budget cuts from the end.
 * @param {object} options Parsed command line.
 * @param {string} driver The checkout's windows/ folder.
 * @returns {string[]} Paths below tests/, without duplicates.
 */
function selectedFiles(options, driver) {
	if (options.e2e) return [E2E_RUNNER];
	const listed = options.files
		? fs.readFileSync(options.files, 'utf8').split(/\r?\n/).filter(Boolean)
		: [];
	const added = options.all || options['with-meta'] ? allFiles(driver) : [];
	const files = [
		...new Set([...listed, ...added.filter((file) => options.all || file.startsWith('meta/'))])
	];
	return options.shuffle ? shuffled(files, seeded(options.shuffle)) : files;
}

async function main() {
	const options = parseArguments(process.argv.slice(2));
	const { driver } = options;
	const started = Date.now();
	const session = wine.openSession(options.workers);
	const interrupt = () => {
		session.dispose();
		process.exit(130);
	};
	for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.once(signal, interrupt);
	try {
		// The end-to-end runner reports its own load failure.
		const failures = options.e2e ? [] : await loadCheck(session, driver);
		if (options['load-check'] && failures.length === 0)
			failures.push(...(await bootDriver(session, driver, (...run) => runAhk(session, ...run))));
		for (const { file, output } of failures) console.error(`\n${file} fails:\n${output}`);
		const report = (content) => {
			if (options.report)
				fs.writeFileSync(
					options.report,
					JSON.stringify({ loadFailures: failures, tests: [], notRun: [], ...content }, null, '\t')
				);
		};
		if (failures.length > 0 || options['load-check']) {
			report({ unlisted: [], listed: [], stale: [] });
			return failures.length > 0 ? 1 : 0;
		}
		const files = selectedFiles(options, driver);
		const { tests, notRun, processes } = await runSuite(
			session,
			driver,
			files,
			started + options.budget * 1000,
			options
		);
		const verdict = ledger.judge(tests, ledger.read(), wine.wineVersion());
		report({ tests, notRun, ...verdict });
		const code = ledger.print(tests, notRun, verdict, (Date.now() - started) / 1000, options.all);
		for (const words of replayArguments(verdict.unlisted, processes, options.shuffle))
			console.log(`  Green alone? What ran before it:\n    ${asCommand(CULPRIT, words)}`);
		return code;
	} finally {
		session.dispose();
	}
}

module.exports = { BATCH_FILES, LISTED, allFiles, parseArguments, runFiles };

if (require.main === module)
	main().then(
		(code) => process.exit(code),
		(error) => {
			console.error(`run-ahk-wine-suite: ${error.message}`);
			process.exit(2);
		}
	);
