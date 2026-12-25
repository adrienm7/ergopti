// tools/test/mutation/tools/bench-ai/ai-suite.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Runtime Suite Tests
 * DESCRIPTION:
 * bench/ai-keystroke/suite.cjs with a fake repository root, home folder,
 * processes, network and benchmark: locating and installing runtimes, sizes,
 * admission, the comparison it renders.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { harness, ran } from './lib/suite-world.js';

test('sizes come from the catalogue, else from the pair', (t) => {
	const run = harness(t);
	const { sizesFor } = run.loaded().exports;
	assert.deepEqual(sizesFor({ id: 'a', catalogue: { name: 'Big', backend: 'mlx' }, size: {} }), {
		download_gb: 4,
		ram_gb: 8,
		source: 'models.json'
	});
	assert.deepEqual(run.seen.paths, [['ai', 'data/models.json']]);
	const size = { download_gb: 1 };
	assert.equal(sizesFor({ id: 'a', size }), size);
	for (const [name, backend] of [
		['Big', 'ollama'],
		['Other', 'mlx'],
		['None', 'mlx']
	])
		assert.throws(() => sizesFor({ id: 'a', catalogue: { name, backend } }), {
			message: `a: models.json has no ${backend} sizes for ${name}`
		});
	assert.throws(() => sizesFor({ id: 'b' }), { message: 'b: neither catalogue nor size' });
});

const entry = { id: 'p', runtime: 'mlx-lm', platforms: ['linux', 'darwin'], model: 'org/name:q4' };
const sizes = { download_gb: 10, ram_gb: 6 };

test('a pair needs its system, then its memory with headroom', (t) => {
	const elsewhere = harness(t, { platform: 'win32' }).loaded().exports;
	assert.equal(
		elsewhere.admission(entry, sizes),
		'not available on win32 (mlx-lm runs on linux, darwin)'
	);
	assert.equal(harness(t, { ramGb: 8 }).loaded().exports.admission(entry, sizes), null);
	assert.equal(
		harness(t, { ramGb: 7.5 }).loaded().exports.admission(entry, sizes),
		'needs 6 GB RAM + 2 GB headroom, this machine has 7.5 GB'
	);
});

test('a model not yet downloaded needs its size and a fifth more', (t) => {
	const enough = harness(t, { freeGb: 12 });
	assert.equal(enough.loaded().exports.admission(entry, sizes), null);
	assert.deepEqual(enough.seen.statfs, [enough.home]);
	assert.ok(fs.statSync(enough.work).isDirectory());
	assert.equal(
		enough.loaded().exports.admission(entry, sizes),
		null,
		'the folder may already exist'
	);
	assert.equal(
		harness(t, { freeGb: 11.5 }).loaded().exports.admission(entry, sizes),
		'needs 10 GB to download, 11.5 GB free'
	);
});

test('a cached model needs no disk, wherever its cache is', (t) => {
	const cached = (pair, folders, env = {}) => {
		const run = harness(t, { freeGb: 0, env });
		for (const folder of folders(run)) fs.mkdirSync(folder, { recursive: true });
		return run.loaded().exports.admission(pair, sizes);
	};
	const hub = 'models--org--name';
	assert.equal(
		cached(entry, (run) => [path.join(run.home, '.cache/huggingface/hub', hub)]),
		null
	);
	const outside = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-suite-hub-'));
	t.after(() => fs.rmSync(outside, { recursive: true, force: true }));
	assert.equal(
		cached(entry, () => [path.join(outside, 'h', 'hub', hub)], {
			HF_HOME: path.join(outside, 'h')
		}),
		null
	);
	assert.equal(
		cached(entry, () => [path.join(outside, 'c', hub)], {
			HF_HUB_CACHE: path.join(outside, 'c'),
			HF_HOME: '/nowhere'
		}),
		null
	);
	const ollama = { ...entry, runtime: 'ollama', model: 'qwen:4b' };
	const manifests = 'manifests/reg.example/library/qwen';
	assert.equal(
		cached(ollama, (run) => [path.join(run.home, '.ollama/models', manifests, '4b')]),
		null
	);
	assert.equal(
		cached({ ...ollama, model: 'qwen' }, (run) => [
			path.join(run.home, '.ollama/models', manifests, 'latest')
		]),
		null
	);
	assert.equal(
		cached(ollama, () => [path.join(outside, 'o', manifests, '4b')], {
			OLLAMA_MODELS: path.join(outside, 'o')
		}),
		null
	);
	assert.match(
		cached(ollama, () => []),
		/to download/
	);
	assert.match(
		cached(entry, () => []),
		/to download/
	);
	// Another tag, or another model, is not this one.
	assert.match(
		cached({ ...ollama, model: 'qwen' }, (run) => [
			path.join(run.home, '.ollama/models', manifests, '4b')
		]),
		/to download/
	);
	assert.match(
		cached(entry, (run) => [path.join(run.home, '.cache/huggingface/hub', 'models--org--other')]),
		/to download/
	);
});

test('each runtime has its command, hint and extras', (t) => {
	const run = harness(t, { found: {} });
	const { RUNTIMES } = run.loaded().exports;
	assert.deepEqual(Object.keys(RUNTIMES), ['mtplx', 'mlx-lm', 'ollama', 'llama.cpp']);
	const pair = { model: 'm', port: 81 };
	assert.deepEqual(RUNTIMES.mtplx.command(pair, 'x'), {
		argv: ['x', 'serve', '--model', 'm', '--port', '81']
	});
	assert.deepEqual(RUNTIMES.mtplx.command({ ...pair, args: ['--a'] }, 'x').argv.slice(-2), [
		'81',
		'--a'
	]);
	assert.deepEqual(RUNTIMES['mlx-lm'].command(pair, 'x'), {
		argv: ['x', '--model', 'm', '--host', '127.0.0.1', '--port', '81']
	});
	assert.deepEqual(RUNTIMES['llama.cpp'].command(pair, 'x'), {
		argv: [
			'x',
			'-hf',
			'm',
			'--host',
			'127.0.0.1',
			'--port',
			'81',
			'--parallel',
			'3',
			'--metrics',
			'--jinja'
		]
	});
	const ollama = RUNTIMES.ollama.command(pair, 'x');
	assert.deepEqual(ollama.argv, ['x', 'serve']);
	assert.deepEqual(ollama.env, {
		OLLAMA_HOST: '127.0.0.1:81',
		OLLAMA_NUM_PARALLEL: '3',
		OLLAMA_KEEP_ALIVE: '30m'
	});
	ollama.afterStart({ E: '1' });
	assert.deepEqual(run.seen.sync, [['x', ['pull', 'm'], { stdio: 'inherit', env: { E: '1' } }]]);
	assert.deepEqual(RUNTIMES.ollama.extraBody, { reasoning_effort: 'none' });
	assert.equal(RUNTIMES.ollama.readyPath, '/api/version');
	assert.equal(RUNTIMES.mtplx.installHint, 'pip install mtplx (Python 3.11+), or --install');
	assert.equal(RUNTIMES['mlx-lm'].installHint, 'pip install mlx-lm, or --install');
	assert.equal(RUNTIMES.ollama.installHint, 'https://o.example/download, or brew install ollama');
	assert.equal(
		RUNTIMES['llama.cpp'].installHint,
		'brew install llama.cpp (macOS/Linux), winget install llama.cpp (Windows)'
	);
});

for (const [name, binary] of [
	['mtplx', 'mtplx'],
	['mlx-lm', 'mlx_lm.server']
]) {
	test(`${name} is found in its environment, or installed there when allowed`, (t) => {
		const present = harness(t);
		const exe = path.join(present.work, 'venvs', name, 'bin', binary);
		fs.mkdirSync(path.dirname(exe), { recursive: true });
		fs.writeFileSync(exe, '');
		assert.equal(present.loaded().exports.RUNTIMES[name].locate(false), exe);
		const absent = harness(t);
		assert.equal(absent.loaded().exports.RUNTIMES[name].locate(false), null);
		assert.equal(absent.seen.sync.length, 0);
		const venv = path.join(absent.work, 'venvs', name);
		assert.equal(
			absent.loaded().exports.RUNTIMES[name].locate(true),
			path.join(venv, 'bin', binary)
		);
		assert.deepEqual(ran(absent), [
			['which', 'uv'],
			['python3', '-m', 'venv', venv],
			[path.join(venv, 'bin', 'pip'), 'install', name]
		]);
		assert.equal(absent.seen.sync[0][2].encoding, 'utf8');
	});
}

test('an environment uses uv when present, is kept once made, and reports a failure', (t) => {
	const uv = harness(t, { found: { uv: '/u/uv' }, platform: 'win32', env: { K: '1' } });
	const venv = path.join(uv.work, 'venvs', 'mtplx');
	assert.equal(
		uv.loaded().exports.RUNTIMES.mtplx.locate(true),
		path.join(venv, 'Scripts', 'mtplx')
	);
	assert.deepEqual(ran(uv), [
		['where', 'uv'],
		['/u/uv', 'venv', '--python', '3.12', venv],
		['/u/uv', 'pip', 'install', '--python', path.join(venv, 'Scripts', 'python'), 'mtplx']
	]);
	assert.deepEqual(uv.seen.sync[1][2], { stdio: 'inherit', env: { K: '1' } });
	// A folder without its pyvenv.cfg is a half-made environment.
	const half = harness(t);
	fs.mkdirSync(path.join(half.work, 'venvs', 'mtplx'), { recursive: true });
	half.loaded().exports.RUNTIMES.mtplx.locate(true);
	assert.equal(half.seen.sync.length, 3);
	const made = harness(t);
	const folder = path.join(made.work, 'venvs', 'mtplx');
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(path.join(folder, 'pyvenv.cfg'), '');
	assert.equal(
		made.loaded().exports.RUNTIMES.mtplx.locate(true),
		path.join(folder, 'bin', 'mtplx')
	);
	assert.equal(made.seen.sync.length, 0);
	const broken = harness(t, { status: () => 3 });
	assert.throws(() => broken.loaded().exports.RUNTIMES.mtplx.locate(true), {
		message: `python3 -m venv ${path.join(broken.work, 'venvs', 'mtplx')} exited with 3`
	});
});

for (const [name, binary, formula] of [
	['ollama', 'ollama', 'ollama'],
	['llama.cpp', 'llama-server', 'llama.cpp']
]) {
	test(`${name} is taken from PATH, or installed with brew on macOS`, (t) => {
		const present = harness(t, { found: { [binary]: '/p/x' } });
		assert.equal(present.loaded().exports.RUNTIMES[name].locate(true), '/p/x');
		assert.deepEqual(ran(present), [['which', binary]]);
		const no = harness(t, { platform: 'darwin' });
		assert.equal(no.loaded().exports.RUNTIMES[name].locate(false), null);
		assert.deepEqual(ran(no), [['which', binary]]);
		let asked = 0;
		const mac = harness(t, {
			platform: 'darwin',
			found: { brew: '/b', [binary]: () => (asked++ ? '/new' : null) }
		});
		assert.equal(mac.loaded().exports.RUNTIMES[name].locate(true), '/new');
		assert.deepEqual(ran(mac), [
			['which', binary],
			['which', 'brew'],
			['brew', 'install', formula],
			['which', binary]
		]);
		for (const world of [{ platform: 'linux', found: { brew: '/b' } }, { platform: 'darwin' }]) {
			const other = harness(t, world);
			assert.equal(other.loaded().exports.RUNTIMES[name].locate(true), null);
			assert.equal(
				ran(other).some(([command]) => command === 'brew'),
				false
			);
		}
	});
}

test('OLLAMA_BIN names the ollama executable', (t) => {
	const run = harness(t, { env: { OLLAMA_BIN: '/opt/o' } });
	assert.equal(run.loaded().exports.RUNTIMES.ollama.locate(true), '/opt/o');
	assert.equal(run.seen.sync.length, 0);
});

test('the comparison shows each pair, what was skipped and what failed', (t) => {
	const { renderComparison } = harness(t).loaded().exports;
	const row = (strategy, words, extra) => ({
		strategy,
		words,
		acceptance: null,
		firstCandidateMs: words,
		allCandidatesMs: words * 100,
		...extra
	});
	const sweep = [
		row('single', 1),
		row('single', 3, { unsupported: 'no' }),
		row('single', 5, { firstCandidateMs: null }),
		row('sequential', 5, { acceptance: 0.5 }),
		row('parallel', 5, { allCandidatesMs: 7 }),
		row('n', 5, { unsupported: 'x', acceptance: 0.9 }),
		row('branch', 3),
		row('branch', 5, { allCandidatesMs: 9 })
	];
	const none = ' – |'.repeat(10);
	assert.equal(
		renderComparison([
			{ entry: { id: 'a' }, report: { summary: { sweep, replay: { firstInTimeShare: 0.75 } } } },
			{ entry: { id: 'b' }, report: { summary: {} } },
			{ entry: { id: 'c' }, skipped: 'why', error: 'no' },
			{ entry: { id: 'd' }, skipped: null, error: 'boom' }
		]),
		[
			'# AI keystroke benchmark — runtime comparison',
			'',
			'| pair | status | single 1w | single 3w | single 5w | single 10w | 3 seq. 5w | 3 parallel 5w | 3 n 5w | 3 branch 5w | acceptance | replay first in time |',
			'| :- | :- | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: |',
			'| a | ok | 1 | n/a | – | – | 500 | 7 | n/a | 9 | 0.5 | 0.75 |',
			'| b | ok | – | – | – | – | – | – | – | – | – | – |',
			`| c | skipped: why |${none}`,
			`| d | failed: boom |${none}`,
			'',
			"Times in ms to the last candidate (median). Per-pair details in each folder's report.md.",
			''
		].join('\n')
	);
});
