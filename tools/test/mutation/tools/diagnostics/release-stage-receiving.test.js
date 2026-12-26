// tools/test/mutation/tools/diagnostics/release-stage-receiving.test.js

/**
 * ==============================================================================
 * MODULE: Release Stage Native Receiving Tests
 * DESCRIPTION: Runs macos_release_stage_native_receiving.cjs against an in-memory
 * filesystem, clock and guardian; no process is spawned and nothing is written.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { rel } = require('#paths');
const { load } = require('./lib/fake-guardian.cjs');

const OWNER = rel('tools', 'diagnostics', 'macos/processes/macos_owned_process.py');
const CORPUS = rel('tools', 'diagnostics', 'macos/launch/tests/macos_release_stage_route_test.py');
const STAGE = rel('ergoptia.macos', 'updater', 'adapters', 'release_stage.sh');
const SOURCES = [
	OWNER,
	CORPUS,
	STAGE,
	rel('tools.lib', 'host/python.cjs'),
	rel('tools', 'diagnostics', 'macos/launch/macos_release_stage_native_receiving.cjs')
];
const PASS =
	'PASS - Darwin-owned frozen50 corpus and actual TERM/INT guardian retirement; no routing/package acceptance credit';
const FAIL =
	'FAIL - Darwin selected-release receiving or native retirement refused; inputs retained';
const OUT = '/evidence/out';

/** Asserts the refused outcome: one fixed line, status 1, no success receipt. */
async function refused(faults, why) {
	const world = await load(faults);
	assert.deepEqual(world.errors, [FAIL], why);
	assert.deepEqual(world.logs, [], why);
	assert.equal(world.process.exitCode, 1, why);
	assert.equal(world.files.has(OUT + '/receipt.json'), false, why);
	assert.deepEqual(world.listeners(), [], why);
	return world;
}

test('a complete run writes the sources and stimuli', async () => {
	const world = await load();
	assert.deepEqual(world.errors, []);
	assert.deepEqual(world.logs, [PASS]);
	assert.equal(world.process.exitCode, undefined);
	assert.deepEqual(world.listeners(), []);
	const { files, root } = world;
	assert.deepEqual(files.get(OUT), { dir: true, mode: 0o700 });
	for (const directory of ['source', 'corpus', 'corpus/cases', 'TERM', 'INT'])
		assert.deepEqual(files.get(`${OUT}/${directory}`), { dir: true, mode: 0o700 }, directory);
	assert.equal(files.has(`${OUT}/TERM/cases`), false);
	for (const relative of [OWNER, CORPUS]) {
		const copy = files.get(`${OUT}/source/${relative.split('/').at(-1)}`);
		assert.equal(String(copy.data), 'bytes of ' + relative);
		assert.deepEqual([copy.flag, copy.mode], ['wx', 0o600]);
	}
	const worker = files.get(`${OUT}/source/cancellation_worker.py`);
	assert.deepEqual([worker.flag, worker.mode], ['wx', 0o600]);
	const python = String(worker.data);
	for (const needle of [
		'import macos_owned_process as owner',
		"if mode == 'worker':",
		"'TERM': signal.SIGTERM, 'INT': signal.SIGINT",
		"owner.exclusive_receipt(directory / 'ready.json'",
		"'native_kill_returned': True"
	])
		assert(python.includes(needle), needle);
	for (const name of ['corpus', 'TERM', 'INT']) {
		for (const file of ['inputs-retained', 'stdout', 'stderr']) {
			const entry = files.get(`${OUT}/${name}/${file}`);
			assert.deepEqual([entry.flag, entry.mode], ['wx', 0o600], `${name}/${file}`);
		}
		assert.equal(
			String(files.get(`${OUT}/${name}/inputs-retained`).data),
			'original-owned-input\n'
		);
	}
});

test('a complete run guards each stimulus and publishes one closed receipt', async () => {
	const world = await load();
	const { files, root } = world;
	const source = `${OUT}/source`;
	assert.deepEqual(
		world.spawns.map((s) => [s.command, s.args]),
		['corpus', 'TERM', 'INT'].map((name, i) => [
			'/usr/bin/python-fake',
			[
				'-B',
				`${source}/macos_owned_process.py`,
				'run',
				`${OUT}/${name}/closed.json`,
				String(120 - i),
				'--',
				'/usr/bin/python-fake',
				'-B',
				...(i === 0
					? [
							`${source}/macos_release_stage_route_test.py`,
							`${root}/${STAGE}`,
							`${OUT}/corpus/corpus.json`
						]
					: [`${source}/cancellation_worker.py`, 'worker', `${OUT}/${name}`, name])
			]
		])
	);
	for (const [i, spawned] of world.spawns.entries()) {
		assert.equal(spawned.options.cwd, root);
		assert.equal(spawned.options.env, world.process.env);
		assert.deepEqual(spawned.options.stdio, ['ignore', 10 + 2 * i, 11 + 2 * i]);
		assert.deepEqual(spawned.kills, []);
	}
	assert.equal(world.open.size, 0);
	const receipt = files.get(OUT + '/receipt.json');
	assert.deepEqual([receipt.flag, receipt.mode], ['wx', 0o600]);
	assert(String(receipt.data).endsWith('}\n'));
	const observed = (name, status, i) => ({
		name,
		native: { pid: 500 + i, status, signal: null, refused: false },
		closed: {
			closed: true,
			exit_status: status,
			group_id: 700 + i,
			guardian_pid: 500 + i,
			schema: 1,
			worker_pid: 700 + i
		},
		capture_descriptors_closed: true,
		inputs_retained: true
	});
	assert.deepEqual(JSON.parse(receipt.data), {
		version: 1,
		platform: 'darwin',
		corpus_cases: 50,
		skipped_cases: 0,
		cancellation_signals: ['TERM', 'INT'],
		observations: [observed('corpus', 0, 0), observed('TERM', 124, 1), observed('INT', 124, 2)],
		source_sha256: Object.fromEntries(SOURCES.map((s) => [s, world.sha('bytes of ' + s)])),
		native_owner_retirement_only: true,
		genuine_routing_or_package_acceptance: false,
		escaped_sessions_managed: false,
		inputs_retained: true
	});
	assert.equal(world.maxima.corpus, 50);
});

test('the host and arguments are closed before anything is written', async () => {
	for (const faults of [
		{ platform: 'linux' },
		{ argv: ['node', 'x', '--output'] },
		{ argv: ['node', 'x', '--output', OUT, 'extra'] },
		{ argv: ['node', 'x', '--other', OUT] }
	]) {
		const world = await refused(faults, JSON.stringify(faults));
		assert.equal(world.files.size, world.initial);
		assert.equal(world.spawns.length, 0);
	}
	const colliding = await refused({ existing: OUT }, 'existing evidence');
	assert.equal(colliding.spawns.length, 0);
});

test('every source must be a bounded regular file', async () => {
	for (const source of SOURCES) {
		for (const change of [{ file: false }, { symlink: true }, { size: 1048577n }]) {
			const world = await refused(
				{ stat: (path, stat) => (path.endsWith(source) ? { ...stat, ...change } : stat) },
				source
			);
			assert.equal(world.spawns.length, 0);
		}
	}
	const exact = await load({
		stat: (path, stat) => (path.endsWith(OWNER) ? { ...stat, size: 1048576n } : stat)
	});
	assert.deepEqual(exact.logs, [PASS]);
});

test('a source replaced or edited during receiving is refused', async () => {
	for (const source of SOURCES) {
		for (const change of [{ file: false }, { symlink: true }, { dev: 9n }, { ino: 9n }]) {
			let seen = 0;
			const world = await refused(
				{
					stat: (path, stat) =>
						path.endsWith(source) && ++seen === 2 ? { ...stat, ...change } : stat
				},
				source
			);
			assert.equal(world.spawns.length, 3);
		}
		await refused(
			{
				during: (world, stage) => {
					if (stage !== 'INT') return;
					const file = [...world.files.keys()].find((key) => key.endsWith('/' + source));
					world.files.get(file).data = Buffer.from('changed');
				}
			},
			source
		);
	}
	for (const copy of [
		'cancellation_worker.py',
		'macos_owned_process.py',
		'macos_release_stage_route_test.py'
	])
		await refused(
			{
				during: (world, stage) => {
					if (stage === 'INT')
						world.files.get(`${OUT}/source/${copy}`).data = Buffer.from('changed');
				}
			},
			copy
		);
});

test('the guardian must exit by itself with the expected status', async () => {
	for (const name of ['corpus', 'TERM', 'INT']) {
		for (const change of [
			{ error: true },
			{ signal: 'SIGTERM' },
			{ status: name === 'corpus' ? 124 : 0 }
		])
			await refused({ native: { [name]: change } }, `${name} ${JSON.stringify(change)}`);
	}
});

test('capture descriptors must all close', async () => {
	for (const fd of [10, 11, 14]) {
		const world = await refused({ closeFails: fd }, 'fd ' + fd);
		assert.equal(world.open.has(fd), true);
		assert.equal(world.open.size, 1);
	}
	const world = await refused({ openFails: 2 }, 'second capture cannot open');
	assert.equal(world.open.size, 0);
});

test('the closed receipt is a small private single-link file of this user', async () => {
	for (const name of ['corpus', 'TERM', 'INT']) {
		for (const change of [
			{ file: false },
			{ symlink: true },
			{ nlink: 2 },
			{ size: 1025 },
			{ mode: 0o100644 },
			{ uid: 2 }
		])
			await refused(
				{
					stat: (path, stat) =>
						path.endsWith(`${name}/closed.json`) ? { ...stat, ...change } : stat
				},
				`${name} ${JSON.stringify(change)}`
			);
	}
	const exact = await load({
		stat: (path, stat) => (path.endsWith('closed.json') ? { ...stat, size: 1024 } : stat)
	});
	assert.deepEqual(exact.logs, [PASS]);
});

test('the closed receipt content binds this guardian and its group', async () => {
	for (const [label, change] of Object.entries({
		extra: (c) => (c.extra = 1),
		missing: (c) => delete c.schema,
		schema: (c) => (c.schema = 2),
		guardian: (c) => c.guardian_pid++,
		'fractional worker': (c) => (c.worker_pid = c.group_id = 1.5),
		'zero worker': (c) => (c.worker_pid = c.group_id = 0),
		group: (c) => c.group_id++,
		open: (c) => (c.closed = 1),
		status: (c) => c.exit_status++
	}))
		for (const name of ['corpus', 'INT'])
			await refused({ closed: { [name]: change } }, `${name} ${label}`);
});

test('the retained input must be untouched', async () => {
	for (const name of ['corpus', 'TERM'])
		await refused(
			{
				during: (world, stage) => {
					if (stage === name) world.files.get(`${OUT}/${name}/inputs-retained`).data = 'other';
				}
			},
			name
		);
});

test('the corpus result file is private enough and bounded', async () => {
	const stat = (change) => ({
		stat: (path, s) => (path.endsWith('corpus.json') ? { ...s, ...change } : s)
	});
	for (const change of [{ file: false }, { symlink: true }, { nlink: 2 }, { size: 1048577 }])
		await refused(stat(change), JSON.stringify(change));
	assert.deepEqual((await load(stat({ size: 1048576 }))).logs, [PASS]);
});

test('the corpus result must be the frozen fifty, all as expected', async () => {
	const row = (change) => (r) => change(r.observations[7]);
	for (const [label, change] of Object.entries({
		extra: (r) => (r.extra = 1),
		missing: (r) => delete r.kind,
		version: (r) => (r.version = 2),
		kind: (r) => (r.kind = 'native'),
		qualification: (r) => (r.no_genuine_native_qualification = false),
		script: (r) => (r.script = '/other'),
		digest: (r) => (r.script_sha256 = 'x'),
		failures: (r) => r.failures.push('x'),
		'too few': (r) => r.observations.pop(),
		'too many': (r) => r.observations.push({ ...r.observations[0], name: 'new' }),
		'repeated name': (r) => (r.observations[1].name = r.observations[0].name),
		'row extra': row((o) => (o.extra = 1)),
		'row missing': row((o) => delete o.stderr_hex),
		'name type': row((o) => (o.name = 7)),
		'empty name': row((o) => (o.name = '')),
		'unknown status': row((o) => (o.expected_status = o.actual_status = 1)),
		'status differs': row((o) => (o.actual_status = 10)),
		calls: row((o) => o.actual_calls.push('x')),
		errors: row((o) => o.errors.push('x'))
	}))
		await refused({ corpus: change }, label);
	for (const status of [10, 21, 22, 25, 26, 27]) {
		const world = await load({
			corpus: (r) => (r.observations[3].expected_status = r.observations[3].actual_status = status)
		});
		assert.deepEqual(world.logs, [PASS], String(status));
	}
});

test('cancellation packets are small private files of this user', async () => {
	for (const packet of ['ready.json', 'sent.json'])
		for (const change of [
			{ file: false },
			{ symlink: true },
			{ nlink: 2 },
			{ size: 1025 },
			{ mode: 0o100400 },
			{ uid: 2 }
		])
			await refused(
				{ stat: (path, s) => (path.endsWith('TERM/' + packet) ? { ...s, ...change } : s) },
				`${packet} ${JSON.stringify(change)}`
			);
	const exact = await load({
		stat: (path, s) => (/(ready|sent)\.json$/.test(path) ? { ...s, size: 1024 } : s)
	});
	assert.deepEqual(exact.logs, [PASS]);
});

test('cancellation packets bind the signal, the guardian and a distinct helper', async () => {
	for (const [label, change] of Object.entries({
		extra: (p) => (p.sent.extra = 1),
		version: (p) => (p.sent.version = 2),
		signal: (p) => (p.sent.signal = 'HUP'),
		guardian: (p) => p.sent.guardian_pid++,
		helper: (p) => p.sent.helper_pid++,
		returned: (p) => (p.sent.native_kill_returned = false),
		'ready extra': (p) => (p.ready.extra = 1),
		'ready missing': (p) => delete p.ready.worker_pid,
		'ready version': (p) => (p.ready.version = 2),
		'ready signal': (p) => (p.ready.signal = 'HUP'),
		'ready guardian': (p) => p.ready.guardian_pid++,
		'ready worker': (p) => p.ready.worker_pid++,
		'ready group': (p) => p.ready.group_id++,
		'fraction helper': (p) => (p.ready.helper_pid = p.sent.helper_pid = 1.5),
		'zero helper': (p) => (p.ready.helper_pid = p.sent.helper_pid = 0),
		'helper is worker': (p) => (p.ready.helper_pid = p.sent.helper_pid = p.ready.worker_pid)
	}))
		for (const name of ['TERM', 'INT'])
			await refused({ packets: { [name]: change } }, `${name} ${label}`);
});

test('the single deadline is checked at every stage', async () => {
	const good = await load();
	const calls = good.clockCalls;
	// Start, then per stimulus: remaining, after capture, after receipt; then
	// before publication and before the final line.
	assert.equal(calls, 12);
	for (let call = 1; call < calls - 1; call++) {
		const world = await refused({ clock: { [call]: 120000000000n } }, 'call ' + call);
		assert.equal(world.clockCalls, call + 1, 'stops at call ' + call);
	}
	const late = await load({ clock: { [calls - 1]: 120000000000n } });
	assert.deepEqual(late.logs, []);
	assert.deepEqual(late.errors, [FAIL]);
	assert.equal(late.files.has(OUT + '/receipt.json'), true, 'published before the final check');
	const inTime = {};
	for (let call = 1; call < calls; call++) inTime[call] = 119999999999n;
	for (const call of [1, 4, 7]) delete inTime[call];
	assert.deepEqual((await load({ clock: inTime })).logs, [PASS]);
	const spent = await refused({ clock: { 1: -1n } }, 'more than the whole budget');
	assert.equal(spent.spawns.length, 0);
});

test('a signal cancels the running guardian and refuses the run', async () => {
	for (const signal of ['SIGTERM', 'SIGINT']) {
		const running = await refused({
			during: (world, stage) => stage === 'corpus' && world.signal(signal)
		});
		assert.deepEqual(running.spawns[0].kills, ['SIGTERM'], signal);
		assert.equal(running.spawns.length, 1);
	}
	const early = await refused({ beforeSpawn: (world) => world.signal('SIGTERM') });
	assert.deepEqual(early.spawns[0].kills, ['SIGTERM'], 'kills once it has spawned');
	for (const done of [{ exitCode: 0 }, { signalCode: 'SIGKILL' }]) {
		const world = await refused({
			during: (w, stage) => {
				if (stage !== 'TERM') return;
				Object.assign(w.spawns[1].child, done);
				w.signal('SIGINT');
			}
		});
		assert.deepEqual(world.spawns[1].kills, [], JSON.stringify(done));
		assert.equal(world.spawns.length, 2);
	}
	const between = await refused({
		closed: { corpus: (c, world) => world.signal('SIGTERM') }
	});
	assert.equal(between.spawns.length, 1);
	const unkillable = await refused({
		killThrows: true,
		during: (world, stage) => stage === 'corpus' && world.signal('SIGTERM')
	});
	assert.equal(unkillable.spawns.length, 1);
});
