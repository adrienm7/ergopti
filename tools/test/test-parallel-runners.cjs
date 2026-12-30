// tools/test/test-parallel-runners.cjs

/**
 * ==============================================================================
 * MODULE: Parallel Runner Self-Test
 * DESCRIPTION:
 * Proves that running JS checks over several workers changes their order and
 * nothing else: planted reds of every kind stay red, the verdict and the red
 * list equal the sequential run's, and the shared job slots bound the work.
 *
 * ROOT CAUSE ENCODED:
 * The checks ran in fixed round-robin shares, so one runner ended alone with
 * the slow ones, beside two whole Lua suites that oversubscribed the cores.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { rel } = require('#paths');
const { redChecksFromJournals } = require('./lib/change-verdict.cjs');
const { LIMIT, concurrentChecks } = require('./lib/concurrent-checks.cjs');
const {
	ADDRESS_VARIABLE,
	acquireSlot,
	runPool,
	serveSlots,
	startSlotServer
} = require('./lib/job-slots.cjs');

const ROOT = path.dirname(require('../lib/repo-paths.cjs').abs('tools'));
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-parallel-'));

/** A listen address of this test's own. */
function ownAddress(name) {
	return process.platform === 'win32'
		? `\\\\.\\pipe\\${path.basename(work)}-${name}`
		: path.join(work, `${name}.sock`);
}

/** Slots bound the running units, serve the longest first and come back from the dead. */
async function slots() {
	const address = ownAddress('slots');
	const environment = { [ADDRESS_VARIABLE]: address };
	const server = serveSlots(address, 2);
	await new Promise((resolve) => server.once('listening', resolve));
	try {
		const held = [await acquireSlot(1, environment), await acquireSlot(1, environment)];
		const order = [];
		const waiting = [3, 9, 5].map((seconds) =>
			acquireSlot(seconds, environment).then((release) => {
				order.push(seconds);
				release();
			})
		);
		// Every waiter must have reached the server before a slot comes back.
		await new Promise((resolve) => setTimeout(resolve, 200));
		assert.deepEqual(order, [], 'no unit starts while every slot is held');
		held[0]();
		await Promise.all(waiting);
		assert.deepEqual(order, [9, 5, 3], 'the longest waiting unit starts first');
		held[1]();

		// A runner killed while it holds a slot gives it back.
		const lost = net.connect(address);
		await new Promise((resolve) => {
			lost.on('data', resolve);
			lost.on('connect', () => lost.write('1\n'));
		});
		const survivor = await acquireSlot(1, environment);
		const freed = acquireSlot(1, environment);
		lost.destroy();
		(await freed)();
		survivor();

		let running = 0;
		let peak = 0;
		const results = await runPool(
			Array.from({ length: 12 }, (_, index) => ({
				seconds: index,
				run: async () => {
					peak = Math.max(peak, ++running);
					await new Promise((resolve) => setTimeout(resolve, 5));
					running--;
					return index;
				}
			})),
			8,
			environment
		);
		assert.equal(peak, 2, 'a pool larger than the slots still runs two units at once');
		assert.deepEqual(
			results,
			Array.from({ length: 12 }, (_, index) => index),
			'results keep the order of the units'
		);
	} finally {
		server.close();
	}
	await assert.rejects(acquireSlot(1, environment), /unreachable/, 'a lost server is an error');
	await assert.rejects(
		runPool([{ seconds: 1, run: async () => Promise.reject(new Error('unit failed')) }], 1, {}),
		/unit failed/
	);
	const child = startSlotServer(1);
	try {
		(await acquireSlot(1, { [ADDRESS_VARIABLE]: child.address }))();
	} finally {
		child.stop();
	}
}

// A planted check that is red when another one runs beside it.
const EXCLUSIVE = 'exclusive-check';

// A tracked file no selection would run its reader for.
const UNSEEN = 'unseen.txt';

/** The planted checks: what each does, and whether the suite must call it red. */
const PLANTED = [
	['passes', 'console.log("fine")', false],
	['exits-one', 'process.exit(1)', true],
	['throws', 'throw new Error("planted")', true],
	['killed', 'process.kill(process.pid, "SIGKILL")', true],
	['floods', 'process.stdout.write("x\\n".repeat(2 * 1024 * 1024))', true],
	['late-red', 'setTimeout(() => process.exit(3), 300)', true],
	['reads-stdin', 'process.stdin.resume().on("end", () => process.exit(0))', false],
	['also-passes', '', false],
	// The record is made on Linux, where alone the runner holds the checks to it.
	['reads-unseen', `require("fs").readFileSync("${UNSEEN}")`, process.platform === 'linux'],
	...['a', 'b', 'c'].map((id) => [
		`busy-${id}`,
		`const fs = require("fs"); fs.writeFileSync("busy-${id}.txt", ""); setTimeout(() => fs.rmSync("busy-${id}.txt"), 400)`,
		false
	]),
	[
		EXCLUSIVE,
		'process.exit(require("fs").readdirSync(".").some((name) => /^busy-.*txt$/.test(name)) ? 1 : 0)',
		false
	]
];

/** Builds a checkout holding the real runner and the planted checks alone. */
function plantedCheckout() {
	const root = path.join(work, 'checkout');
	const tests = path.join(root, ...rel('tools.test').split('/'));
	const copy = (id, ...parts) => {
		const target = path.join(root, ...rel(id, ...parts).split('/'));
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.cpSync(path.join(ROOT, ...rel(id, ...parts).split('/')), target, { recursive: true });
	};
	copy('tools.test', 'run-js-suite.cjs');
	copy('tools.test', 'unit-durations.json');
	copy('tools.test', 'lib');
	copy('tools', 'optitest');
	// The guard of the files a check reads: its paths, a repository, and a planner
	// that would run nothing for any of them.
	copy('tools.lib', 'repo-paths.cjs');
	for (const file of ['package.json', 'manifest/paths.json']) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, file), path.join(root, file));
	}
	fs.writeFileSync(path.join(root, UNSEEN), '');
	for (const args of [
		['init', '-q'],
		['add', UNSEEN]
	])
		assert.equal(spawnSync('git', args, { cwd: root }).status, 0);
	fs.writeFileSync(
		path.join(tests, 'verify-change.cjs'),
		'exports.changeCheckIds = () => new Set();'
	);
	fs.copyFileSync(path.join(ROOT, '.node-version'), path.join(root, '.node-version'));
	const folder = path.join(tests, 'features', 'planted');
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(folder, 'suite.json'),
		JSON.stringify({
			schema_version: 1,
			feature: 'planted',
			checks: PLANTED.map(([id, source], index) => {
				fs.writeFileSync(path.join(root, `${id}.cjs`), source);
				return {
					id,
					ordinal: index + 1,
					name: `planted ${id}`,
					cmd: '$NODE_EXECUTABLE',
					args: [`${id}.cjs`],
					repro: `node ${id}.cjs`,
					...(id === EXCLUSIVE ? { exclusive: true } : {})
				};
			})
		})
	);
	return { root, runner: path.join(tests, 'run-js-suite.cjs') };
}

/** Runs planted checks and returns the exit status, the red ids and the output. */
function runPlanted({ root, runner }, ids, jobs) {
	const journal = fs.mkdtempSync(path.join(work, 'journal-'));
	const result = spawnSync(
		process.execPath,
		[runner, `--checks=${ids.join(',')}`, `--jobs=${jobs}`],
		{
			cwd: root,
			encoding: 'utf8',
			env: { ...process.env, RUNNER_TEMP: journal }
		}
	);
	return {
		status: result.status,
		red: redChecksFromJournals(journal).sort(),
		output: result.stdout + result.stderr
	};
}

function plantedFaults() {
	const checkout = plantedCheckout();
	const ids = PLANTED.map(([id]) => id);
	const expected = PLANTED.filter(([, , red]) => red)
		.map(([id]) => id)
		.sort();
	for (const jobs of [1, 3, 'auto']) {
		const run = runPlanted(checkout, ids, jobs);
		assert.deepEqual(run.red, expected, `--jobs=${jobs} finds exactly the planted reds`);
		assert.equal(run.status, 1, `--jobs=${jobs} fails on them:\n${run.output}`);
		for (const id of ids)
			assert.ok(run.output.includes(`— planted ${id}`), `--jobs=${jobs} reports ${id}`);
	}
	// Each planted red alone among greens must fail the run: no red hides behind another.
	for (const id of expected) {
		const run = runPlanted(checkout, ['passes', id, 'also-passes'], 3);
		assert.equal(run.status, 1, `${id} alone fails a concurrent run`);
		assert.deepEqual(run.red, [id]);
	}
	const green = runPlanted(checkout, ['passes', 'reads-stdin', 'also-passes'], 3);
	assert.equal(green.status, 0, `green checks pass together:\n${green.output}`);
	// Asked for first and with a free worker, an exclusive check still waits.
	const alone = runPlanted(checkout, [EXCLUSIVE, 'busy-a', 'busy-b', 'busy-c'], 4);
	assert.equal(alone.status, 0, `an exclusive check runs beside no other:\n${alone.output}`);
}

/** Side-by-side checks lose no failure and wait for every case. */
async function sideBySide() {
	const lines = [];
	const { check, settled } = concurrentChecks((line) => lines.push(line));
	let running = 0;
	let peak = 0;
	let ended = 0;
	const wait = async (fails) => {
		peak = Math.max(peak, ++running);
		await new Promise((resolve) => setTimeout(resolve, 5));
		running--;
		ended++;
		if (fails) throw new Error(fails);
	};
	check('synchronous', () => lines.push('ran at once'));
	assert.deepEqual(lines, ['ran at once', 'PASS synchronous']);
	assert.throws(() => check('throws', () => assert.fail('planted')), /planted/);
	for (let index = 0; index < 10; index++)
		check(`case ${index}`, async () => wait(index % 4 === 1 ? `planted ${index}` : null));
	await assert.rejects(settled(), (error) => {
		assert.equal(error.errors.length, 3, 'every failure is reported');
		for (const index of [1, 5, 9])
			assert.match(error.message, new RegExp(`case ${index}: .*planted`));
		return true;
	});
	assert.equal(ended, 10, 'a failure never abandons the other cases');
	assert.equal(peak, LIMIT, 'at most LIMIT cases run together');
	const green = concurrentChecks(() => {});
	green.check('one', async () => wait(null));
	green.check('two', () => {});
	assert.equal(await green.settled(), 2);
}

slots()
	.then(sideBySide)
	.then(plantedFaults)
	.then(
		() =>
			console.log('[OK] parallel runners: bounded slots, longest first, every planted red kept.'),
		(error) => {
			console.error(error);
			process.exitCode = 1;
		}
	)
	.finally(() => fs.rmSync(work, { recursive: true, force: true }));
