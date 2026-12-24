// tools/test/mutation/tools/bench-ai/lib/suite-world.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Suite World
 * DESCRIPTION:
 * The fake repository root, home folder, processes, network and benchmark the
 * runtime suite tests run on, with the pairs of their plans.
 * ==============================================================================
 */

import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import loader from '../../lib/load.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';

const { load, fakeProcess, TOOLS } = loader;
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

/** The processes the suite runs and starts. */
function fakeChildProcess(seen, { found, status, children, signalled }) {
	return {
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
	};
}

/** A Date whose time the test moves and whose local rendering is fixed. */
function fakeDate(clock, seen) {
	return class extends Date {
		static now() {
			return clock.now;
		}
		toLocaleString(locale, options) {
			seen.locale = [locale, options];
			return '2026-12-24 10:11:12';
		}
	};
}

/** The repository root and home folder of one run, with the data the suite reads. */
function fakeRepository(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-suite-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const home = path.join(root, 'home');
	const work = path.join(root, '.bench-runtimes');
	const data = path.join(root, repoPaths.rel('ergoptia.shared'), 'core', 'text', 'data');
	for (const folder of [home, data]) fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(data, 'identifiers.json'),
		'{"hosts":{"ollama":"o.example","ollama_registry":"reg.example"}}'
	);
	fs.writeFileSync(path.join(root, 'models.json'), JSON.stringify(MODELS));
	return { root, home, work };
}

/** The process of the suite, whose signals end its children unless ignored. */
function signalling(seen, { platform, env, argv, ignores }) {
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
	return { proc, children, signalled };
}

/** The benchmark: records what it is asked and answers the given report. */
function fakeBench(seen, report) {
	return {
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
	};
}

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
	const { root, home, work } = fakeRepository(t);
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
	const { proc, children, signalled } = signalling(seen, { platform, env, argv, ignores });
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
		child_process: fakeChildProcess(seen, { found, status, children, signalled }),
		'./bench.cjs': fakeBench(seen, report),
		'./lib/app-request.cjs': { ROOT: root, loadAppConfig: () => 'APP' }
	};
	const Clock = fakeDate(clock, seen);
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

export { harness, ran, pair, installed };
