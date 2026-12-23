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
 *    before its answer is believed.
 * 2. Files are cut into small batches served to one desktop per worker. A batch
 *    that aborts or stalls keeps the results it wrote; the file that ended it is
 *    replayed alone and the others without it, so one crash hides no neighbour.
 * 3. A test Wine cannot pass is listed with its cause in ahk-wine-ledger.json.
 *    A red outside the ledger fails the run; a listed test that passes fails it
 *    too, so the ledger only shrinks.
 * 4. One time budget. Files are run in the order given, and those the budget
 *    leaves out are named as not run, never counted as passed.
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
const wine = require('./lib/wine-host.cjs');
const ledger = require('./lib/ahk-wine-ledger.cjs');
const { seeded, shuffled } = require('./lib/stress-plan.cjs');
const { NOT_EXECUTED_MARKER } = require('./validate-ahk-suite-manifest.cjs');

const RUNNER = 'run_all.ahk';
const E2E_RUNNER = 'e2e/run_e2e.ahk';
const ENTRY_POINTS = [
	`${require('#products').name('app', 'file_stem')}.ahk`,
	`tests/${RUNNER}`,
	`tests/${E2E_RUNNER}`
];
const LOAD_TIMEOUT_MS = 60000;
// Loading the suite costs about 6 s, so a batch must hold clearly more work.
const BATCH_FILES = 60;
// The slowest passing test, a real encrypted file exchange, took 160 s on a loaded
// host; a test silent for longer than this waits for something that never comes.
const STALL_MS = 200000;
const POLL_MS = 250;
// The files of a menu change and every meta test take 450 s on 4 idle cores; the
// Lua suites that run beside them in a pre-push check took them past 600 s.
const DEFAULT_BUDGET_S = 900;
// How much of a crashed process's last output a report quotes.
const OUTPUT_TAIL = 400;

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
				session.stop(desktop);
			}
		}, POLL_MS);
		child.on('error', (error) => {
			clearInterval(timer);
			reject(error);
		});
		child.on('exit', (status) => {
			clearInterval(timer);
			// A child the script left behind would hold the output pipes open.
			session.stop(desktop);
			resolve({ status, stopped, output });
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
			`/validate cannot be trusted here: valid script ${valid.status}, broken script ${broken.status}, executed ${fs.existsSync(proof)}`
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
 * Joins a run's plan (file and name of each ordinal) and its TAP results.
 * @param {string} plan --dump-plan text.
 * @param {string} tap TAP text.
 * @returns {{file: string, test: string, status: string, detail: string, ms: number|null}[]}
 *   status is pass, fail, skip, or unfinished for a test without a result.
 */
function joinResults(plan, tap) {
	const tests = plan
		.replace(/^\uFEFF/, '')
		.split(/\r?\n/)
		.filter(Boolean)
		.map((line) => {
			const [, file, ...name] = line.split('\t');
			const relative = file.replace(/\\/g, '/').replace(/^.*\/windows\/tests\//i, '');
			return {
				file: relative,
				test: name.join('\t'),
				status: 'unfinished',
				detail: '',
				ms: null
			};
		});
	for (const line of tap.split(/\r?\n/)) {
		const result = /^(ok|not ok) (\d+) - (.*)$/.exec(line);
		const entry = result && tests[Number(result[2]) - 1];
		if (entry) {
			entry.detail = result[3].slice(entry.test.length).trim();
			if (result[1] === 'not ok') entry.status = 'fail';
			else entry.status = result[3].includes(NOT_EXECUTED_MARKER) ? 'skip' : 'pass';
			continue;
		}
		const duration = /^# duration_ms (\d+) ([\d.]+)$/.exec(line);
		if (duration && tests[Number(duration[1]) - 1])
			tests[Number(duration[1]) - 1].ms = Number(duration[2]);
	}
	return tests;
}

/**
 * Runs some test files in one AutoHotkey process. The end-to-end runner is its
 * own single file and takes no --files list.
 * @returns {Promise<{tests: object[], empty: boolean, stopped: string|null, status: number|null, output: string}>}
 */
async function runFiles(session, desktop, tests, files, deadline, shuffle) {
	const dir = fs.mkdtempSync(path.join(session.root, 'batch-'));
	const at = (name) => path.join(dir, name);
	const alone = files[0] === E2E_RUNNER;
	fs.writeFileSync(at('files.txt'), `${files.join('\n')}\n`);
	const result = await runAhk(
		session,
		desktop,
		[
			...(alone
				? [E2E_RUNNER.replace(/\//g, '\\')]
				: [RUNNER, `--files=${wine.windowsPath(at('files.txt'))}`]),
			`--dump-plan=${wine.windowsPath(at('plan.tsv'))}`,
			...(shuffle ? [`--shuffle=${shuffle}`] : [])
		],
		{
			cwd: tests,
			env: { ERGOPTI_AHK_RESULTS_FILE: wine.windowsPath(at('results.tap')) },
			watch: at('results.tap'),
			stallMs: STALL_MS,
			deadline
		}
	);
	const read = (name) => (fs.existsSync(at(name)) ? fs.readFileSync(at(name), 'utf8') : '');
	const tap = read('results.tap');
	const joined = joinResults(read('plan.tsv'), tap);
	fs.rmSync(dir, { recursive: true, force: true });
	return { ...result, tests: joined, empty: /^1\.\.0$/m.test(tap) && result.status === 1 };
}

/**
 * Separates what a batch settled from what it left open.
 * @param {string[]} batch Its files.
 * @param {{tests: object[], status: number|null, stopped: string|null, output: string}} result
 * @returns {{complete: object[], lost: string[], culprit: string|null, reason: string}}
 *   The results of the files that finished, the files that did not, and the one
 *   whose test ended the process.
 */
function sortBatch(batch, result) {
	const reason = result.stopped
		? `no progress for ${STALL_MS / 1000} s`
		: `AutoHotkey exited ${result.status} before the end: ${result.output.trim().slice(-OUTPUT_TAIL)}`;
	const key = (file) => file.toLowerCase();
	const open = result.tests
		.filter((test) => test.status === 'unfinished')
		.map((test) => key(test.file));
	// A process that wrote no plan ran nothing. The runner also exits 1 without a
	// plan entry when no listed file registers a test, and says so in its TAP.
	const lost =
		result.tests.length === 0
			? result.empty
				? []
				: batch
			: batch.filter((file) => open.includes(key(file)));
	const lostKeys = new Set(lost.map(key));
	return {
		complete: result.tests.filter((test) => !lostKeys.has(key(test.file))),
		lost,
		culprit: lost.find((file) => key(file) === open[0]) || lost[0] || null,
		reason
	};
}

/**
 * The results of a file that did not finish even alone.
 * @param {string} file Test file.
 * @param {object[]} tests What its run recorded.
 * @param {string} reason Why the run ended.
 * @returns {object[]} Its results; the first test without one is the culprit.
 */
function abortedFile(file, tests, reason) {
	if (tests.length === 0)
		return [{ file, test: ledger.WHOLE_FILE, status: 'abort', detail: reason, ms: null }];
	const culprit = tests.find((test) => test.status === 'unfinished');
	return tests.map((test) =>
		test.status === 'unfinished'
			? {
					...test,
					status: 'abort',
					detail: test === culprit ? reason : `never started: « ${culprit.test} » ended the process`
				}
			: test
	);
}

/**
 * Runs test files over every desktop of a session.
 * @param {object} session Open session.
 * @param {string} driver The checkout's windows/ folder.
 * @param {string[]} files Paths below tests/, in the order to run them.
 * @param {number} deadline Epoch milliseconds after which no test runs.
 * @param {{isolate?: boolean, shuffle?: number}} [order] Whether each file gets its
 *   own process, and the seed of the order of the tests.
 * @returns {Promise<{tests: object[], notRun: string[]}>} One entry per test, and
 *   the files the budget left out.
 */
async function runSuite(session, driver, files, deadline, { isolate, shuffle } = {}) {
	const testsDir = path.join(driver, 'tests');
	const share = Math.min(BATCH_FILES, Math.ceil(files.length / session.desktops.length));
	const size = isolate ? 1 : Math.max(1, share);
	const queue = [];
	for (let index = 0; index < files.length; index += size)
		queue.push(files.slice(index, index + size));
	const tests = [];
	const notRun = [];
	let done = 0;
	const accept = (batch, result) => {
		const { complete, lost, culprit, reason } = sortBatch(batch, result);
		tests.push(...complete);
		if (lost.length === 0) return;
		if (result.stopped === 'budget') {
			notRun.push(...lost);
			return;
		}
		if (batch.length === 1) {
			tests.push(...abortedFile(lost[0], result.tests, reason));
			return;
		}
		console.log(`  replaying ${culprit} alone: ${reason}`);
		// The culprit alone, then its neighbours together without it.
		queue.unshift([culprit]);
		const others = lost.filter((file) => file !== culprit);
		if (others.length > 0) queue.unshift(others);
	};
	await Promise.all(
		session.desktops.map(async (desktop) => {
			for (let batch = queue.shift(); batch; batch = queue.shift()) {
				if (Date.now() > deadline) {
					notRun.push(...batch);
					continue;
				}
				accept(batch, await runFiles(session, desktop, testsDir, batch, deadline, shuffle));
				done += 1;
				if (process.stdout.isTTY || done % 5 === 0)
					console.log(`  ${tests.length} tests done, ${queue.length} batch(es) waiting`);
			}
		})
	);
	return { tests, notRun };
}

/**
 * Lists every test file the runner includes, itself or through another test file.
 * @param {string} driver The checkout's windows/ folder.
 * @returns {string[]} Paths below tests/, in the order AutoHotkey reads them.
 */
function allFiles(driver) {
	const tests = path.join(driver, 'tests');
	const found = new Set();
	const follow = (file) => {
		const source = fs.readFileSync(path.join(tests, file), 'utf8');
		for (const [, target] of source.matchAll(/^#Include (?:\*i )?([^\s;"]+\.ahk)/gim)) {
			// AutoHotkey resolves a relative path from the folder of the including file.
			// %A_LineFile%/.. names that same folder.
			const relative = target.replace(/\\/g, '/').replace(/^%A_LineFile%\/\.\.\//i, '');
			const included = path.posix.join(path.posix.dirname(file), relative);
			if (!/^(?:meta|unit)\//.test(included) || found.has(included)) continue;
			if (!fs.existsSync(path.join(tests, included))) continue;
			found.add(included);
			follow(included);
		}
	};
	follow(RUNNER);
	return [...found];
}

// ==================================================
// ==================================================
// ======= 4/ Entry point ===========================
// ==================================================
// ==================================================

/** Reads the command line. */
function parseArguments(argv) {
	const options = {
		driver: repoPaths.abs('ergoptia.windows'),
		workers: Math.max(1, os.availableParallelism()),
		budget: DEFAULT_BUDGET_S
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
		for (const { file, output } of failures) console.error(`\n${file} does not load:\n${output}`);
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
		const { tests, notRun } = await runSuite(
			session,
			driver,
			files,
			started + options.budget * 1000,
			options
		);
		const verdict = ledger.judge(tests, ledger.read(), wine.wineVersion());
		report({ tests, notRun, ...verdict });
		return ledger.print(tests, notRun, verdict, (Date.now() - started) / 1000);
	} finally {
		session.dispose();
	}
}

module.exports = {
	E2E_RUNNER,
	joinResults,
	sortBatch,
	abortedFile,
	allFiles
};

if (require.main === module)
	main().then(
		(code) => process.exit(code),
		(error) => {
			console.error(`run-ahk-wine-suite: ${error.message}`);
			process.exit(2);
		}
	);
