// tools/test/mutation/tools/bench-ai/ai-suite.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Runtime Suite Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/suite.cjs with a fake repository root, home folder,
 * processes, network and benchmark: locating and installing runtimes, sizes,
 * admission, server start and stop, the suite, its comparison and command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load, fakeProcess, until, TOOLS } = loader;
const SCRIPT = 'bench/ai-keystroke/suite.cjs';
const PLAN_FILE = path.join(TOOLS, 'bench/ai-keystroke/runtimes.json');
const GB = 2 ** 30;
const MODELS = [
	{ families: [{ models: [null, { name: 'Other' }] }] },
	{
		families: [
			{ models: [{ name: 'Big', hardware_requirements: { mlx: { download_gb: 4, ram_gb: 8 } } }] }
		]
	}
];

/**
 * The suite in a world of its own.
 * @param {object} t The test.
 * @param {object} [world] What the fake machine has and answers.
 */
function harness(t, world = {}) {
	const {
		platform = 'linux',
		ramGb = 64,
		freeGb = 100,
		env = {},
		argv = [],
		plan = [],
		found = {},
		status = () => 0,
		fetches = () => ({ ok: true }),
		report = () => ({ meta: {}, summary: { sweep: [] } }),
		ignores = [],
		isMain = false
	} = world;
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-suite-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const home = path.join(root, 'home');
	const work = path.join(root, '.bench-runtimes');
	const data = path.join(root, 'apps/ergoptia/src/_shared/core/text/data');
	for (const folder of [home, data]) fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(data, 'identifiers.json'),
		'{"hosts":{"ollama":"o.example","ollama_registry":"reg.example"}}'
	);
	fs.writeFileSync(path.join(root, 'models.json'), JSON.stringify(MODELS));
	const seen = {
		sync: [],
		spawned: [],
		kills: [],
		sleeps: [],
		fetched: [],
		parsed: [],
		ran: [],
		written: [],
		statfs: [],
		paths: [],
		ways: []
	};
	const clock = { now: 5000 };
	const proc = fakeProcess({ platform, env, argv: ['node', 'suite', ...argv] });
	const children = [];
	const signalled = (child, name, way) => {
		seen.kills.push([child.pid, name]);
		seen.ways.push(way);
		if (!ignores.includes(name)) {
			child.exitCode = 0;
			child.emit('exit', 0);
		}
	};
	proc.kill = (pid, name) => {
		const child = children.find((one) => one.pid === -pid);
		if (!child) throw new Error('ESRCH');
		signalled(child, name, 'group');
	};
	const stubs = {
		fs: {
			...fs,
			readFileSync: (file, ...rest) =>
				file === PLAN_FILE ? JSON.stringify({ runtimes: plan }) : fs.readFileSync(file, ...rest),
			statfsSync: (folder) => {
				seen.statfs.push(folder);
				return { bavail: freeGb * 1024, bsize: GB / 1024 };
			}
		},
		os: { ...os, totalmem: () => ramGb * GB, homedir: () => home },
		'../../lib/repo-paths.cjs': {
			abs: (...all) => {
				seen.paths.push(all);
				return path.join(root, 'models.json');
			}
		},
		child_process: {
			spawnSync: (command, args, options) => {
				seen.sync.push([command, args, options]);
				if (command === 'which' || command === 'where') {
					const where = found[args[0]];
					const line = typeof where === 'function' ? where() : where;
					return line ? { status: 0, stdout: ` ${line} \nsecond\n` } : { status: 1, stdout: '' };
				}
				return { status: status(command, args) };
			},
			spawn: (command, args, options) => {
				const child = new EventEmitter();
				child.pid = 100 + children.length;
				child.exitCode = null;
				child.kill = (name) => signalled(child, name, 'child');
				children.push(child);
				seen.spawned.push({ command, args, options, child });
				return child;
			}
		},
		'./bench.cjs': {
			parseArgs: (args, app) => {
				seen.parsed.push([args, app]);
				return { extraBody: { base: 1 } };
			},
			runBenchmark: async (options, hooks) => {
				seen.ran.push({ options, hooks });
				hooks.progress('working');
				return report(seen.ran.length - 1);
			},
			writeReport: (result, folder) => seen.written.push([result, folder])
		},
		'./lib/app-request.cjs': { ROOT: root, loadAppConfig: () => 'APP' }
	};
	class Clock extends Date {
		static now() {
			return clock.now;
		}
		toLocaleString(locale, options) {
			seen.locale = [locale, options];
			return '2026-12-24 10:11:12';
		}
	}
	const logs = [];
	const errors = [];
	const loaded = () =>
		load(SCRIPT, {
			stubs,
			process: proc,
			isMain,
			globals: {
				Date: Clock,
				console: { log: (l) => logs.push(l), error: (e) => errors.push(e) },
				fetch: async (url) => {
					seen.fetched.push(url);
					return fetches(url, seen.fetched.length - 1, { clock, children });
				},
				setTimeout: (resolve, ms) => {
					seen.sleeps.push(ms);
					setImmediate(resolve);
				}
			}
		});
	const messages = [];
	const hooks = { progress: (m) => messages.push(m), cancelled: () => false };
	return { root, home, work, seen, proc, loaded, hooks, messages, children };
}

const ran = (run) => run.seen.sync.map(([command, args]) => [command, ...args]);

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

const pair = (id, extra = {}) => ({
	id,
	runtime: 'mlx-lm',
	platforms: ['linux', 'darwin', 'win32'],
	model: 'org/m',
	port: 9000,
	size: { download_gb: 1, ram_gb: 1 },
	...extra
});

/** Puts the mlx-lm server where the suite finds it. */
function installed(run) {
	const exe = path.join(run.work, 'venvs', 'mlx-lm', 'bin', 'mlx_lm.server');
	fs.mkdirSync(path.dirname(exe), { recursive: true });
	fs.writeFileSync(exe, '');
	return exe;
}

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
	const bad = harness(t, { argv: ['zz'], isMain: true });
	bad.loaded();
	await until(() => bad.proc.exitCode === 1);
	assert.match(bad.proc.err[0], /^Error: Unknown option zz\n[^]*\n$/);
	const idle = harness(t, { argv: ['zz'] });
	idle.loaded();
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(idle.proc.err, []);
});
