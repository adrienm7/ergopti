// tools/test/stress-tests.cjs

/**
 * ==============================================================================
 * MODULE: Stress Run
 * DESCRIPTION:
 * Runs a test suite several times, each time in another order and under other
 * host conditions, and names the tests that gave two answers. A red test must
 * mean a defect: one that is red in some rounds only is a defect of the test,
 * or a race of the product that the test found.
 *
 * USAGE:
 *   node stress-tests.cjs --suite=linux|macos|windows|js
 *       [--rounds=N] [--seed=N] [--conditions=cpu,no-ipv6] [--per-round=N]
 *       [--files=<list>] [--report=<json>] [--part=<k>/<n>]
 *
 * --files holds one test file per line, relative to the driver (below
 * windows/tests/ for Windows), or one check id per line for js. The same seed
 * replays the same rounds. --conditions=none keeps only the order. --part gives the
 * Windows suite to n machines: its files outgrew the time of one (2026-12-30).
 * Exit: 0 every test gave one answer and it was green, 1 otherwise, 2 usage.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { trackedUnder } = require('../lib/drivers/driver-files.cjs');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { APP_ROOT, isRunnableTest } = require('./lib/change-features.cjs');
const { checksFromJournals } = require('./lib/change-verdict.cjs');
const { hostJobs } = require('./lib/job-slots.cjs');
const { loadInventory, selectChecks, selectFeature } = require('./lib/js-feature-inventory.cjs');
const { runLuaShards } = require('./lib/lua-shards.cjs');
const { allFiles } = require('./run-ahk-wine-suite.cjs');
const { availableConditions, openConditions } = require('./lib/stress-conditions.cjs');
const { groupFiles, judgeRounds, partOf, planRounds } = require('./lib/stress-plan.cjs');

const SUITES = ['linux', 'macos', 'windows', 'js'];
const SIGNALS = ['SIGINT', 'SIGTERM', 'SIGHUP'];
const DEFAULTS = { rounds: 5, 'per-round': 2 };
// Files of one Lua process: enough neighbours for a test to disturb another.
const GROUP_FILES = 40;
// A group takes two minutes on a busy processor; past this it hangs, and is red.
const GROUP_LIMIT_SECONDS = 900;
// A whole Windows suite under Wine and under load; the round names what it left out.
const WINDOWS_BUDGET_S = 7200;

/** Reads --part=<k>/<n>. */
function parsePart(value) {
	const [index, count] = (/^[1-9]\d*\/[1-9]\d*$/.exec(value)?.[0] ?? '').split('/').map(Number);
	if (!count || index > count) throw new Error(`there is no part ${value}`);
	return { index, count };
}

/** Refuses a part where every file would run all the same. */
function requireWindowsPart({ part, suite }) {
	if (part && suite !== 'windows') throw new Error('--part is for the Windows suite');
}

/** Parses the command line. */
function parseArguments(argv) {
	const options = { ...DEFAULTS, seed: null, suite: null, files: null, report: null, part: null };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		const key = name.replace(/^--/, '');
		if (key === 'suite' && SUITES.includes(value)) options.suite = value;
		else if (['rounds', 'seed', 'per-round'].includes(key) && /^[1-9]\d*$/.test(value || ''))
			options[key] = Number(value);
		else if (['files', 'report'].includes(key) && value) options[key] = path.resolve(value);
		else if (key === 'part') options.part = parsePart(value);
		else if (key === 'conditions' && value)
			options.conditions = value === 'none' ? [] : value.split(',');
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.suite) throw new Error(`--suite is one of ${SUITES.join(', ')}`);
	requireWindowsPart(options);
	// The seed is printed, so a run nobody seeded can still be replayed.
	if (options.seed === null) options.seed = 1 + (Date.now() % 2147483646);
	return options;
}

/** Reads a --files list; an empty one would run nothing, and find nothing red. */
function readList(file) {
	const names = fs
		.readFileSync(file, 'utf8')
		.split(/\r?\n/)
		.map((line) => line.trim())
		.filter(Boolean);
	if (names.length === 0) throw new Error(`${path.basename(file)} names no test`);
	return names;
}

/** Refuses a suite that ended otherwise than its results say: it was cut, or broke. */
function requireEnd(plan, status, red) {
	const expected = red ? 1 : 0;
	if (status !== expected)
		throw new Error(`round ${plan.round} ended with ${status}, not ${expected}`);
}

// The suite now running as a child, so that a stopped run ends it too.
let running = null;

/** Runs a node tool of this folder to its end; its output reaches the log. */
function runTool(script, args, host) {
	const [command, ...argv] = [...host.wrap, process.execPath, path.join(__dirname, script)];
	return new Promise((resolve, reject) => {
		const child = spawn(command, [...argv, ...args], {
			cwd: REPO_ROOT,
			env: host.env,
			stdio: ['ignore', 'inherit', 'inherit']
		});
		running = child;
		child.on('error', reject);
		child.on('close', (status) => {
			running = null;
			resolve(status);
		});
	});
}

/** One round of a Lua suite: the red cases, and the files that ran. */
async function luaRound(options, plan, host) {
	const prefix = `${APP_ROOT}/${options.suite}/`;
	const files = options.files
		? readList(options.files)
		: trackedUnder([prefix])
				.filter((file) => isRunnableTest(file, options.suite))
				.map((file) => runnerPath(file).slice(prefix.length));
	const red = new Map();
	const outcome = await runLuaShards({
		driver: options.suite,
		driverRoot: path.join(REPO_ROOT, prefix),
		lists: groupFiles(files, GROUP_FILES, plan.seed),
		jobs: hostJobs(),
		shuffle: plan.seed,
		host: { ...host, limitSeconds: GROUP_LIMIT_SECONDS },
		onShard(shard) {
			for (const file of shard.red)
				for (const name of shard.names[file])
					red.set(`${file} — ${name}`, detailOf(shard.output, name));
		}
	});
	if (outcome.skipped) throw new Error(outcome.skipped);
	return { files, red };
}

/** The line of a runner's log that says why a case failed. */
function detailOf(output, name) {
	const lines = output.split('\n');
	const at = lines.findIndex((line) => line.includes('FAIL') && line.includes(name));
	return at < 0
		? output.trim().slice(-400)
		: lines
				.slice(at, at + 4)
				.join('\n')
				.slice(0, 600);
}

/** One round of the Windows suite under Wine. */
async function windowsRound(options, plan, host, folder) {
	const report = path.join(folder, `windows-${plan.round}.json`);
	let list = options.files;
	if (options.part) {
		const files = list ? readList(list) : allFiles(path.join(REPO_ROOT, APP_ROOT, 'windows'));
		list = path.join(folder, 'part.txt');
		fs.writeFileSync(list, partOf(files, options.part, options.seed).join('\n'));
	}
	if (list) readList(list);
	const status = await runTool(
		'run-ahk-wine-suite.cjs',
		[
			list ? `--files=${list}` : '--all',
			`--shuffle=${plan.seed}`,
			`--budget=${WINDOWS_BUDGET_S}`,
			`--report=${report}`
		],
		host
	);
	const { tests, unlisted, stale, loadFailures, notRun } = JSON.parse(
		fs.readFileSync(report, 'utf8')
	);
	if (loadFailures.length > 0 || notRun.length > 0)
		throw new Error(
			`round ${plan.round} did not run whole: ${JSON.stringify({ loadFailures, notRun })}`
		);
	if (tests.length === 0) throw new Error(`round ${plan.round} ran no test`);
	requireEnd(plan, status, unlisted.length + stale.length > 0);
	return {
		files: [...new Set(tests.map((test) => test.file))],
		red: new Map(unlisted.map((test) => [`${test.file} — ${test.test}`, test.detail]))
	};
}

/** The ids of the checks a JS round runs here. */
function plannedChecks(options) {
	const inventory = loadInventory(REPO_ROOT);
	const checks = options.files
		? selectChecks(inventory, readList(options.files))
		: selectFeature(inventory, null);
	return checks.map(({ id }) => id);
}

/** One round of the JS checks. */
async function jsRound(options, plan, host, folder) {
	const journal = path.join(folder, `js-${plan.round}`);
	fs.mkdirSync(journal);
	const checks = options.files ? [`--checks=${readList(options.files).join(',')}`] : [];
	const status = await runTool(
		'run-js-suite.cjs',
		['--jobs=auto', ...checks],
		host.with({ RUNNER_TEMP: journal })
	);
	const { red, passed } = checksFromJournals(journal);
	// A round whose journal went elsewhere once counted as 0 files, 0 red.
	if (red.length + passed.length === 0)
		throw new Error(`round ${plan.round} left no journal: nothing says which checks ran`);
	// A runner that dies between two checks leaves the others out of its journal.
	const ran = new Set([...red, ...passed]);
	const missing = plannedChecks(options).filter((id) => !ran.has(id));
	if (missing.length > 0)
		throw new Error(`round ${plan.round} did not run whole: ${missing.join(', ')} never ran`);
	requireEnd(plan, status, red.length > 0);
	return { files: [...ran], red: new Map(red.map((id) => [id, ''])) };
}

const ROUND = { linux: luaRound, macos: luaRound, windows: windowsRound, js: jsRound };

/** Prints one class of tests. */
function describe(title, entries) {
	if (entries.length === 0) return;
	console.log(`\n${title}: ${entries.length}`);
	for (const { unit, rounds, reds } of entries) {
		console.log(`  ${reds.length}/${rounds} red  ${unit}`);
		for (const red of reds.slice(0, 2))
			console.log(
				`      round ${red.round}, seed ${red.seed}, ${red.conditions.join(' + ') || 'order only'}: ${red.detail.replace(/\s+/g, ' ').slice(0, 300)}`
			);
	}
}

/** Ends the conditions of a round, and says which had ended before it. */
function closeHost(host, plan) {
	const ended = host.close();
	if (ended.length > 0)
		console.log(`Not exercised to the end of round ${plan.round}: ${ended.join(', ')}`);
}

async function main(argv) {
	const options = parseArguments(argv);
	const { can, cannot } = availableConditions();
	const conditions = options.conditions || can;
	const missing = conditions.filter((name) => !can.includes(name));
	if (missing.length > 0) throw new Error(`This host cannot give: ${missing.join(', ')}.`);
	if (!options.conditions && cannot.length > 0)
		console.log(`Not exercised, this host cannot give: ${cannot.join(', ')}`);
	const part = options.part ? `, --part=${options.part.index}/${options.part.count}` : '';
	console.log(
		`Stress of ${options.suite}: ${options.rounds} rounds, --seed=${options.seed}${part}`
	);
	const plans = planRounds({
		seed: options.seed,
		rounds: options.rounds,
		conditions,
		perRound: options['per-round']
	});
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-stress-run-'));
	const rounds = [];
	try {
		for (const plan of plans) {
			const started = Date.now();
			const host = openConditions(plan.conditions);
			// A stopped run must leave neither its load nor its suite on the host.
			const interrupt = () => {
				running?.kill('SIGINT');
				host.close();
				fs.rmSync(folder, { recursive: true, force: true });
				process.exit(130);
			};
			for (const signal of SIGNALS) process.once(signal, interrupt);
			try {
				rounds.push({ ...plan, ...(await ROUND[options.suite](options, plan, host, folder)) });
			} finally {
				closeHost(host, plan);
				for (const signal of SIGNALS) process.removeListener(signal, interrupt);
			}
			console.log(
				`round ${plan.round}/${options.rounds} (${plan.conditions.join(' + ') || 'order only'}): ${rounds.at(-1).files.length} files, ${rounds.at(-1).red.size} red, ${((Date.now() - started) / 1000).toFixed(0)} s`
			);
			// Named at once: a long run is read before its last round.
			for (const [unit, detail] of rounds.at(-1).red)
				console.log(`  red ${unit}\n      ${detail.replace(/\s+/g, ' ').slice(0, 300)}`);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
	// A green case leaves no name: it ran wherever its file did.
	const units = [...new Set(rounds.flatMap((round) => [...round.red.keys()]))];
	for (const round of rounds) {
		const ran = new Set(round.files);
		round.ran = units.filter((unit) => ran.has(unit.split(' — ')[0]));
	}
	const verdict = judgeRounds(rounds);
	describe('UNSTABLE, red in some rounds only', verdict.unstable);
	describe('FAILING, red in every round', verdict.failing);
	if (options.report)
		fs.writeFileSync(
			options.report,
			JSON.stringify(
				{ suite: options.suite, seed: options.seed, rounds: plans, ...verdict },
				null,
				'\t'
			)
		);
	const clean = units.length === 0;
	console.log(clean ? '\nEvery test gave the same green answer in every round.' : '');
	return clean ? 0 : 1;
}

if (require.main === module)
	main(process.argv.slice(2)).then(
		(status) => {
			process.exitCode = status;
		},
		(error) => {
			console.error(error);
			process.exitCode = 2;
		}
	);
