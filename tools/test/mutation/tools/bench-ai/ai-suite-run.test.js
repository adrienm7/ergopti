// tools/test/mutation/tools/bench-ai/ai-suite-run.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Suite Run Tests
 * DESCRIPTION:
 * bench/ai-keystroke/suite.cjs over the same fake world: server start and stop,
 * the suite, its failures and its command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import { harness, ran, pair, installed } from './lib/suite-world.js';

const { assertScriptFailure, until } = loader;

test('a pair is served, benchmarked, written and stopped', async (t) => {
	const run = harness(t, {
		plan: [pair('a', { metrics: true, api: 'completions' })],
		env: { K: '1' },
		fetches: (url, index) => {
			if (index === 0) throw new Error('refused');
			return { ok: index > 1 };
		}
	});
	const exe = installed(run);
	const { runSuite } = run.loaded().exports;
	const { outcomes, folder } = await runSuite({ benchArgs: ['--x'] }, run.hooks);
	assert.equal(folder, path.join(run.work, 'reports', '2026-12-24-10-11-12'));
	assert.deepEqual(run.seen.locale, ['sv-SE', { timeZone: 'Europe/Paris' }]);
	const pairFolder = path.join(folder, 'a');
	const [server] = run.seen.spawned;
	assert.equal(server.command, exe);
	assert.deepEqual(server.args, ['--model', 'org/m', '--host', '127.0.0.1', '--port', '9000']);
	const { stdio } = server.options;
	assert.equal(stdio[0], 'ignore');
	assert.equal(stdio[1], stdio[2]);
	assert.equal(typeof stdio[1], 'number');
	assert.deepEqual(server.options.env, { K: '1' });
	assert.equal(server.options.detached, true);
	assert.ok(fs.existsSync(path.join(pairFolder, 'server.log')));
	assert.deepEqual(run.seen.fetched, Array(3).fill('http://127.0.0.1:9000/v1/models'));
	assert.deepEqual(run.seen.sleeps, [1000, 1000, 15000]);
	assert.deepEqual(run.seen.parsed, [
		[
			[
				'--base-url=http://127.0.0.1:9000/v1',
				'--model=org/m',
				'--label=a',
				'--api=completions',
				'--metrics-url=http://127.0.0.1:9000/metrics',
				'--x'
			],
			'APP'
		]
	]);
	assert.deepEqual(run.seen.ran[0].options, { extraBody: { base: 1 } });
	assert.equal(run.seen.ran[0].hooks.cancelled, run.hooks.cancelled);
	assert.deepEqual(run.messages, ['a: starting mlx-lm (first start downloads 1 GB)', 'a: working']);
	assert.equal(outcomes[0].report.meta.sizes, outcomes[0].sizes);
	assert.deepEqual(run.seen.written, [[outcomes[0].report, pairFolder]]);
	assert.deepEqual(run.seen.kills, [[100, 'SIGTERM']]);
	assert.deepEqual(run.seen.ways, ['group'], 'the whole process group is signalled');
	assert.equal(outcomes[0].skipped, null);
	assert.equal(outcomes[0].error, undefined);
	assert.match(fs.readFileSync(path.join(folder, 'comparison.md'), 'utf8'), /^\| a \| ok \|/m);
	assert.equal(
		fs.readFileSync(path.join(folder, 'comparison.json'), 'utf8'),
		`${JSON.stringify([{ id: 'a', sizes: { download_gb: 1, ram_gb: 1 }, skipped: null, error: null, summary: { sweep: [] } }], null, '\t')}\n`
	);
});

test('ollama is pulled once ready, with its own body and readiness', async (t) => {
	const run = harness(t, {
		plan: [pair('o', { runtime: 'ollama', model: 'q:1', port: 7 })],
		env: { OLLAMA_BIN: '/o' }
	});
	const { runSuite } = run.loaded().exports;
	const out = path.join(run.root, 'out');
	const { folder } = await runSuite({ out, benchArgs: [], only: ['o'] }, run.hooks);
	assert.equal(folder, out);
	assert.equal(run.seen.spawned[0].options.env.OLLAMA_HOST, '127.0.0.1:7');
	assert.deepEqual(run.seen.fetched, ['http://127.0.0.1:7/api/version']);
	assert.deepEqual(ran(run), [['/o', 'pull', 'q:1']]);
	assert.equal(run.seen.sync[0][2].env.OLLAMA_HOST, '127.0.0.1:7');
	assert.deepEqual(run.seen.parsed[0][0], [
		'--base-url=http://127.0.0.1:7/v1',
		'--model=q:1',
		'--label=o',
		'--api=chat'
	]);
	assert.deepEqual(run.seen.ran[0].options.extraBody, { base: 1, reasoning_effort: 'none' });
});

test('on Windows the server is killed directly and is not detached', async (t) => {
	const run = harness(t, { plan: [pair('a')], platform: 'win32', found: {} });
	const exe = installed(run);
	await run.loaded().exports.runSuite({ benchArgs: [] }, run.hooks);
	assert.equal(run.seen.spawned[0].command, exe);
	assert.equal(run.seen.spawned[0].options.detached, false);
	assert.deepEqual(run.seen.ways, ['child']);
	assert.deepEqual(run.seen.kills, [[100, 'SIGTERM']]);
});

test('a server that ignores the request to stop is killed', async (t) => {
	for (const platform of ['linux', 'win32']) {
		const run = harness(t, { plan: [pair('a')], platform, ignores: ['SIGTERM'] });
		installed(run);
		await run.loaded().exports.runSuite({ benchArgs: [] }, run.hooks);
		assert.deepEqual(run.seen.kills, [
			[100, 'SIGTERM'],
			[100, 'SIGKILL']
		]);
	}
});

test('a server already gone is not signalled, and a signal to a missing group is ignored', async (t) => {
	const gone = harness(t, {
		plan: [pair('a')],
		report: () => {
			gone.children[0].exitCode = 0;
			return { meta: {}, summary: {} };
		}
	});
	installed(gone);
	await gone.loaded().exports.runSuite({ benchArgs: [] }, gone.hooks);
	assert.deepEqual(gone.seen.kills, []);
	const orphan = harness(t, {
		plan: [pair('a')],
		report: () => {
			const [child] = orphan.children;
			child.pid = undefined;
			setImmediate(() => child.emit('exit', 0));
			return { meta: {}, summary: {} };
		}
	});
	installed(orphan);
	const { outcomes } = await orphan.loaded().exports.runSuite({ benchArgs: [] }, orphan.hooks);
	assert.equal(outcomes[0].error, undefined);
});

test('a server that exits, a cancel or a server never ready fail the pair', async (t) => {
	for (const [code, shown] of [
		[2, '2'],
		[null, 'signal'],
		[0, '0']
	]) {
		const run = harness(t, {
			plan: [pair('a'), pair('b')],
			fetches: (url, index, { children }) => {
				children.at(-1).emit('exit', code);
				return { ok: false };
			}
		});
		installed(run);
		const { outcomes, folder } = await run.loaded().exports.runSuite({ benchArgs: [] }, run.hooks);
		assert.equal(
			outcomes[0].error,
			`server exited (${shown}) before serving; see ${path.join(folder, 'a', 'server.log')}`
		);
		assert.equal(outcomes.length, 2, 'the others still run');
		assert.equal(run.seen.ran.length, 0);
		assert.match(
			fs.readFileSync(path.join(folder, 'comparison.json'), 'utf8'),
			/"error": "server exited/
		);
	}
	const late = harness(t, {
		plan: [pair('a')],
		fetches: (url, index, { clock }) => {
			clock.now += index === 0 ? 45 * 60 * 1000 : 1;
			assert.ok(index < 5);
			return { ok: false };
		}
	});
	installed(late);
	const { outcomes } = await late.loaded().exports.runSuite({ benchArgs: [] }, late.hooks);
	assert.equal(outcomes[0].error, 'not ready after 45 min');
	assert.equal(late.seen.fetched.length, 2, 'the deadline itself is still in time');
});

test('a cancel stops the wait and the pairs still to come', async (t) => {
	let asked = 0;
	const run = harness(t, { plan: [pair('a'), pair('b')], fetches: () => ({ ok: false }) });
	installed(run);
	const { outcomes } = await run
		.loaded()
		.exports.runSuite({ benchArgs: [] }, { progress: () => {}, cancelled: () => ++asked > 1 });
	assert.deepEqual(
		outcomes.map((outcome) => outcome.error),
		['cancelled']
	);
	assert.equal(run.seen.fetched.length, 0);
});

test('a failed server leaves no process to stop, a failed benchmark stops it', async (t) => {
	const run = harness(t, {
		plan: [pair('a')],
		report: () => {
			throw new Error('bench broke');
		}
	});
	installed(run);
	const { outcomes } = await run.loaded().exports.runSuite({ benchArgs: [] }, run.hooks);
	assert.equal(outcomes[0].error, 'bench broke');
	assert.deepEqual(run.seen.kills, [[100, 'SIGTERM']]);
});

test('pairs filtered out, not admitted, not installed or failing to install', async (t) => {
	const run = harness(t, {
		plan: [
			pair('hidden'),
			pair('foreign', { platforms: ['aix'] }),
			pair('absent'),
			pair('broken', { runtime: 'mtplx' })
		],
		status: () => 1
	});
	const only = ['foreign', 'absent'];
	const first = await run
		.loaded()
		.exports.runSuite({ only, benchArgs: [], install: false }, run.hooks);
	assert.deepEqual(
		first.outcomes.map((o) => [o.entry.id, o.skipped]),
		[
			['foreign', 'not available on linux (mlx-lm runs on aix)'],
			['absent', 'mlx-lm is not installed (pip install mlx-lm, or --install)']
		]
	);
	assert.deepEqual(run.messages, [
		'foreign: skipped (not available on linux (mlx-lm runs on aix))',
		'absent: skipped (mlx-lm is not installed (pip install mlx-lm, or --install))'
	]);
	assert.equal(run.seen.spawned.length, 0);
	assert.deepEqual(
		JSON.parse(fs.readFileSync(path.join(first.folder, 'comparison.json'), 'utf8')).map((o) => [
			o.skipped,
			o.error,
			o.summary
		]),
		first.outcomes.map((o) => [o.skipped, null, null])
	);
	const second = await run
		.loaded()
		.exports.runSuite({ only: ['broken', 'hidden'], benchArgs: [], install: true }, run.hooks);
	assert.deepEqual(
		second.outcomes.map((o) => o.error.startsWith('install failed: python3 -m venv ')),
		[true, true]
	);
});

test('the command line lists the pairs', async (t) => {
	const run = harness(t, { argv: ['--list'], plan: [pair('a'), pair('b', { runtime: 'ollama' })] });
	await run.loaded().main();
	assert.deepEqual(run.proc.out, [
		`${'a'.padEnd(28)} ${'mlx-lm'.padEnd(10)} org/m\n`,
		`${'b'.padEnd(28)} ${'ollama'.padEnd(10)} org/m\n`
	]);
	assert.equal(run.seen.spawned.length, 0);
	assert.equal(fs.existsSync(run.work), false);
});

test('the command line passes its options to the suite and prints the comparison', async (t) => {
	const run = harness(t, { plan: [pair('aa'), pair('bb'), pair('cc')] });
	installed(run);
	const out = path.join(run.root, 'o');
	run.proc.argv = ['node', 'suite', '--only=aa,cc', `--out=${out}`, '--', '--install', '--q'];
	await run.loaded().main();
	assert.deepEqual(
		run.seen.parsed.map(([args]) => args.slice(4)),
		[
			['--install', '--q'],
			['--install', '--q']
		]
	);
	assert.deepEqual(
		run.seen.parsed.map(([args]) => args[2]),
		['--label=aa', '--label=cc']
	);
	assert.deepEqual(run.proc.out, [
		`${fs.readFileSync(path.join(out, 'comparison.md'), 'utf8')}\nReports in ${out}\n`
	]);
	assert.equal(run.proc.err[0], 'aa: starting mlx-lm (first start downloads 1 GB)\n');
	assert.deepEqual(Object.keys(run.proc.handlers), ['SIGINT']);
	assert.equal(run.seen.ran[0].hooks.cancelled(), false);
	run.proc.handlers.SIGINT();
	assert.equal(run.seen.ran[0].hooks.cancelled(), true);
	assert.equal(run.proc.err.at(-1), '\nStopping after the request in flight…\n');
	// The same folder may be written again.
	await run.loaded().main();
});

test('nothing is installed unless asked, and a leading -- leaves no own option', async (t) => {
	const run = harness(t, { plan: [pair('a')], argv: ['--', '--list'] });
	await run.loaded().main();
	assert.equal(
		run.seen.sync.some(([command]) => command === 'python3'),
		false
	);
	assert.equal(run.proc.out.length, 1, '« --list » after -- is the benchmark’s');
});

test('--install is passed on and an unknown option refused', async (t) => {
	const run = harness(t, { plan: [pair('a')], argv: ['--install'] });
	await run.loaded().main();
	assert.equal(
		run.seen.sync.some(([command]) => command === 'python3'),
		true
	);
	assert.equal(run.seen.parsed.length, 1);
	assert.equal(run.seen.parsed[0][0].length, 4, 'an own option is not the benchmark’s');
	const leading = harness(t, { plan: [pair('a')], argv: ['--', '--q'] });
	installed(leading);
	await leading.loaded().main();
	assert.deepEqual(leading.seen.parsed[0][0].slice(4), ['--q']);
	const bad = harness(t, { argv: ['--nope', '--list'] });
	await assert.rejects(bad.loaded().main(), { message: 'Unknown option --nope' });
});

test('without -- nothing is passed to the benchmark', async (t) => {
	const run = harness(t, { plan: [pair('a')] });
	installed(run);
	await run.loaded().main();
	assert.equal(run.seen.parsed[0][0].length, 4);
});

test('run as a script, an error is written and fails the process', async (t) => {
	await assertScriptFailure((world) => harness(t, world), /^Error: Unknown option zz\n[^]*\n$/);
});
