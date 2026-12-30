#!/usr/bin/env node
// tools/bench/ai-keystroke/suite.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Runtime Suite
 * DESCRIPTION:
 * One command for the whole comparison: for each runtime and model pair of
 * runtimes.json that this OS supports, it checks RAM and free disk, installs
 * the runtime when --install allows it, starts a private server on its own
 * port, waits until it serves, runs the benchmark, stops the server and moves
 * on; then writes one comparison of every pair next to the per-pair reports.
 *
 * FEATURES & RATIONALE:
 * 1. Never touches the user's servers: every runtime runs as a child of this
 *    process on a dedicated port (Ollama on 11436, never 11434 or the app's
 *    11435) and is stopped before the next pair starts, so pairs never share
 *    the GPU.
 * 2. Reuses what is already downloaded: Hugging Face and Ollama caches are
 *    the standard ones, so a model fetched once is never fetched again, and a
 *    cached model does not count against the free-disk check.
 * 3. A pair that cannot run is skipped with its reason (OS, missing runtime,
 *    RAM, disk, start failure); the others still run.
 * 4. Sizes come from the model catalogue (common/ai/data/models.json) when
 *    it lists the model, else from the pair's labelled estimate.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { spawn, spawnSync } = require('child_process');
const Bench = require('./bench.cjs');
const { loadAppConfig, ROOT } = require('./lib/app-request.cjs');

// The external hosts have one declaration, shared with every driver.
const HOSTS = JSON.parse(
	fs.readFileSync(
		path.join(ROOT, repoPaths.expand('{ergoptia.shared}/core/text/data/identifiers.json')),
		'utf8'
	)
).hosts;

const WORKDIR = path.join(ROOT, '.bench-runtimes');
const RAM_HEADROOM_GB = 2;
const READY_TIMEOUT_MS = 45 * 60 * 1000;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * Finds an executable on PATH.
 * @param {string} name
 * @returns {string|null}
 */
function which(name) {
	const probe = spawnSync(process.platform === 'win32' ? 'where' : 'which', [name], {
		encoding: 'utf8'
	});
	return probe.status === 0 ? probe.stdout.split(/\r?\n/)[0].trim() : null;
}

/**
 * Runs a command to completion, inheriting the output.
 * @param {string} command
 * @param {string[]} args
 * @param {object} [env]
 */
function runOrThrow(command, args, env) {
	const result = spawnSync(command, args, { stdio: 'inherit', env: { ...process.env, ...env } });
	if (result.status !== 0)
		throw new Error(`${command} ${args.join(' ')} exited with ${result.status}`);
}

/**
 * Creates a private virtual environment with one package, through uv when
 * present (it fetches a recent Python; MTPLX needs 3.11+), else python3.
 * @param {string} name Folder name under .bench-runtimes/venvs.
 * @param {string} pkg The pip package.
 * @returns {string} The venv's bin folder.
 */
function ensureVenv(name, pkg) {
	const venv = path.join(WORKDIR, 'venvs', name);
	const bin = path.join(venv, process.platform === 'win32' ? 'Scripts' : 'bin');
	if (fs.existsSync(path.join(venv, 'pyvenv.cfg'))) return bin;
	const uv = which('uv');
	if (uv) {
		runOrThrow(uv, ['venv', '--python', '3.12', venv]);
		runOrThrow(uv, ['pip', 'install', '--python', path.join(bin, 'python'), pkg]);
	} else {
		runOrThrow('python3', ['-m', 'venv', venv]);
		runOrThrow(path.join(bin, 'pip'), ['install', pkg]);
	}
	return bin;
}

/**
 * How each runtime is found, installed and started.
 * locate(install) returns the executable or null; command(entry, exe) the
 * argv and environment of the server.
 */
const RUNTIMES = {
	mtplx: {
		locate(install) {
			const exe = path.join(WORKDIR, 'venvs', 'mtplx', 'bin', 'mtplx');
			if (fs.existsSync(exe)) return exe;
			return install ? path.join(ensureVenv('mtplx', 'mtplx'), 'mtplx') : null;
		},
		command: (entry, exe) => ({
			argv: [
				exe,
				'serve',
				'--model',
				entry.model,
				'--port',
				String(entry.port),
				...(entry.args || [])
			]
		}),
		installHint: 'pip install mtplx (Python 3.11+), or --install'
	},
	'mlx-lm': {
		locate(install) {
			const exe = path.join(WORKDIR, 'venvs', 'mlx-lm', 'bin', 'mlx_lm.server');
			if (fs.existsSync(exe)) return exe;
			return install ? path.join(ensureVenv('mlx-lm', 'mlx-lm'), 'mlx_lm.server') : null;
		},
		command: (entry, exe) => ({
			argv: [exe, '--model', entry.model, '--host', '127.0.0.1', '--port', String(entry.port)]
		}),
		installHint: 'pip install mlx-lm, or --install'
	},
	ollama: {
		locate(install) {
			const exe = process.env.OLLAMA_BIN || which('ollama');
			if (exe || !install) return exe;
			if (process.platform === 'darwin' && which('brew')) runOrThrow('brew', ['install', 'ollama']);
			return which('ollama');
		},
		command: (entry, exe) => ({
			argv: [exe, 'serve'],
			env: {
				OLLAMA_HOST: `127.0.0.1:${entry.port}`,
				OLLAMA_NUM_PARALLEL: '3',
				OLLAMA_KEEP_ALIVE: '30m'
			},
			// Ollama loads models by pulling them through its own server
			afterStart: (env) => runOrThrow(exe, ['pull', entry.model], env)
		}),
		// The app sends think:false on /api/chat; /v1 takes reasoning_effort (unverified on every version)
		extraBody: { reasoning_effort: 'none' },
		readyPath: '/api/version',
		installHint: `https://${HOSTS.ollama}/download, or brew install ollama`
	},
	'llama.cpp': {
		locate(install) {
			const exe = which('llama-server');
			if (exe || !install) return exe;
			if (process.platform === 'darwin' && which('brew'))
				runOrThrow('brew', ['install', 'llama.cpp']);
			return which('llama-server');
		},
		command: (entry, exe) => ({
			argv: [
				exe,
				'-hf',
				entry.model,
				'--host',
				'127.0.0.1',
				'--port',
				String(entry.port),
				'--parallel',
				'3',
				'--metrics',
				'--jinja'
			]
		}),
		installHint: 'brew install llama.cpp (macOS/Linux), winget install llama.cpp (Windows)'
	}
};

/**
 * Download and RAM sizes of a pair, from the catalogue or the pair's estimate.
 * @param {object} entry runtimes.json entry.
 * @returns {{download_gb: number, ram_gb: number, source: string}}
 */
function sizesFor(entry) {
	if (entry.catalogue) {
		const catalogue = JSON.parse(fs.readFileSync(repoPaths.abs('ai', 'data/models.json'), 'utf8'));
		// models.json: providers -> families -> models
		const models = catalogue.flatMap((provider) =>
			provider.families.flatMap((family) => family.models)
		);
		const found = models.find((model) => model && model.name === entry.catalogue.name);
		const sizes = found?.hardware_requirements?.[entry.catalogue.backend];
		if (!sizes)
			throw new Error(
				`${entry.id}: models.json has no ${entry.catalogue.backend} sizes for ${entry.catalogue.name}`
			);
		return { ...sizes, source: 'models.json' };
	}
	if (!entry.size) throw new Error(`${entry.id}: neither catalogue nor size`);
	return entry.size;
}

/**
 * Whether the pair's weights are already in the standard cache.
 * @param {object} entry
 * @returns {boolean}
 */
function isCached(entry) {
	const home = os.homedir();
	if (entry.runtime === 'ollama') {
		const [name, tag = 'latest'] = entry.model.split(':');
		return fs.existsSync(
			path.join(
				process.env.OLLAMA_MODELS || path.join(home, '.ollama/models'),
				`manifests/${HOSTS.ollama_registry}/library`,
				name,
				tag
			)
		);
	}
	const repo = entry.model.split(':')[0];
	const hub =
		process.env.HF_HUB_CACHE ||
		path.join(process.env.HF_HOME || path.join(home, '.cache/huggingface'), 'hub');
	return fs.existsSync(path.join(hub, `models--${repo.replace('/', '--')}`));
}

/**
 * The reason a pair cannot run here, or null.
 * @param {object} entry
 * @param {object} sizes sizesFor() result.
 * @returns {string|null}
 */
function admission(entry, sizes) {
	if (!entry.platforms.includes(process.platform))
		return `not available on ${process.platform} (${entry.runtime} runs on ${entry.platforms.join(', ')})`;
	const ramGb = os.totalmem() / 2 ** 30;
	if (ramGb < sizes.ram_gb + RAM_HEADROOM_GB)
		return `needs ${sizes.ram_gb} GB RAM + ${RAM_HEADROOM_GB} GB headroom, this machine has ${ramGb.toFixed(1)} GB`;
	if (!isCached(entry)) {
		fs.mkdirSync(WORKDIR, { recursive: true });
		const stats = fs.statfsSync(os.homedir());
		const freeGb = (stats.bavail * stats.bsize) / 2 ** 30;
		if (freeGb < sizes.download_gb * 1.2)
			return `needs ${sizes.download_gb} GB to download, ${freeGb.toFixed(1)} GB free`;
	}
	return null;
}

/**
 * Starts a pair's server and waits until it answers.
 * @returns {Promise<{child: object, baseUrl: string, extraBody: object|null, metricsUrl: string|null}>}
 */
async function startServer(entry, exe, logFile, cancelled) {
	const runtime = RUNTIMES[entry.runtime];
	const command = runtime.command(entry, exe);
	const env = { ...process.env, ...command.env };
	const log = fs.openSync(logFile, 'a');
	const child = spawn(command.argv[0], command.argv.slice(1), {
		env,
		stdio: ['ignore', log, log],
		detached: process.platform !== 'win32'
	});
	let exited = null;
	child.on('exit', (code) => (exited = code ?? 'signal'));
	const origin = `http://127.0.0.1:${entry.port}`;
	const readyUrl = origin + (runtime.readyPath || '/v1/models');
	const deadline = Date.now() + READY_TIMEOUT_MS;
	for (;;) {
		if (exited !== null)
			throw new Error(`server exited (${exited}) before serving; see ${logFile}`);
		if (cancelled()) throw new Error('cancelled');
		if (Date.now() > deadline) throw new Error(`not ready after ${READY_TIMEOUT_MS / 60000} min`);
		try {
			if ((await fetch(readyUrl)).ok) break;
		} catch {
			// Not listening yet
		}
		await sleep(1000);
	}
	if (command.afterStart) command.afterStart(env);
	return {
		child,
		baseUrl: `${origin}/v1`,
		extraBody: runtime.extraBody || null,
		metricsUrl: entry.metrics ? `${origin}/metrics` : null
	};
}

/**
 * Stops a server and its process group, waiting for the port to free.
 * @param {object} child
 */
async function stopServer(child) {
	if (child.exitCode !== null) return;
	const done = new Promise((resolve) => child.once('exit', resolve));
	const signal = (name) => {
		try {
			if (process.platform === 'win32') child.kill(name);
			else process.kill(-child.pid, name);
		} catch {
			// Already gone
		}
	};
	signal('SIGTERM');
	const timeout = sleep(15000).then(() => 'timeout');
	if ((await Promise.race([done, timeout])) === 'timeout') {
		signal('SIGKILL');
		await done;
	}
}

/**
 * The comparison of every pair, in Markdown.
 * @param {object[]} outcomes { entry, sizes, skipped?, error?, report? }.
 * @returns {string}
 */
function renderComparison(outcomes) {
	const lines = ['# AI keystroke benchmark — runtime comparison', ''];
	lines.push(
		'| pair | status | single 1w | single 3w | single 5w | single 10w | 3 seq. 5w | 3 parallel 5w | 3 n 5w | 3 branch 5w | acceptance | replay first in time |'
	);
	lines.push('| :- | :- | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: |');
	for (const outcome of outcomes) {
		if (!outcome.report) {
			lines.push(
				`| ${outcome.entry.id} | ${outcome.skipped ? `skipped: ${outcome.skipped}` : `failed: ${outcome.error}`} |${' – |'.repeat(10)}`
			);
			continue;
		}
		const sweep = outcome.report.summary.sweep || [];
		const at = (strategy, words, field) => {
			const row = sweep.find((item) => item.strategy === strategy && item.words === words);
			if (!row) return '–';
			if (row.unsupported) return 'n/a';
			return row[field] ?? '–';
		};
		const acceptance = sweep.map((row) => row.acceptance).find((value) => value !== null) ?? '–';
		lines.push(
			`| ${outcome.entry.id} | ok | ${[1, 3, 5, 10].map((words) => at('single', words, 'firstCandidateMs')).join(' | ')} | ` +
				`${['sequential', 'parallel', 'n', 'branch'].map((strategy) => at(strategy, 5, 'allCandidatesMs')).join(' | ')} | ` +
				`${acceptance} | ${outcome.report.summary.replay?.firstInTimeShare ?? '–'} |`
		);
	}
	lines.push(
		'',
		"Times in ms to the last candidate (median). Per-pair details in each folder's report.md.",
		''
	);
	return lines.join('\n');
}

/**
 * Runs the suite.
 * @param {object} options { only, install, out, benchArgs }.
 * @param {object} hooks { progress, cancelled }.
 * @returns {Promise<{outcomes: object[], folder: string}>}
 */
async function runSuite(options, hooks) {
	const app = loadAppConfig();
	const plan = JSON.parse(fs.readFileSync(path.join(__dirname, 'runtimes.json'), 'utf8')).runtimes;
	const stamp = new Date()
		.toLocaleString('sv-SE', { timeZone: 'Europe/Paris' })
		.replace(/[: ]/g, '-');
	const folder = options.out || path.join(WORKDIR, 'reports', stamp);
	fs.mkdirSync(folder, { recursive: true });
	const outcomes = [];
	for (const entry of plan) {
		if (options.only && !options.only.includes(entry.id)) continue;
		if (hooks.cancelled()) break;
		const sizes = sizesFor(entry);
		const outcome = { entry, sizes };
		outcomes.push(outcome);
		outcome.skipped = admission(entry, sizes);
		if (outcome.skipped) {
			hooks.progress(`${entry.id}: skipped (${outcome.skipped})`);
			continue;
		}
		const runtime = RUNTIMES[entry.runtime];
		let exe;
		try {
			exe = runtime.locate(options.install);
		} catch (error) {
			outcome.error = `install failed: ${error.message}`;
			continue;
		}
		if (!exe) {
			outcome.skipped = `${entry.runtime} is not installed (${runtime.installHint})`;
			hooks.progress(`${entry.id}: skipped (${outcome.skipped})`);
			continue;
		}
		const pairFolder = path.join(folder, entry.id);
		fs.mkdirSync(pairFolder, { recursive: true });
		let server = null;
		try {
			hooks.progress(
				`${entry.id}: starting ${entry.runtime} (first start downloads ${sizes.download_gb} GB)`
			);
			server = await startServer(entry, exe, path.join(pairFolder, 'server.log'), hooks.cancelled);
			const benchOptions = Bench.parseArgs(
				[
					`--base-url=${server.baseUrl}`,
					`--model=${entry.model}`,
					`--label=${entry.id}`,
					`--api=${entry.api || 'chat'}`,
					...(server.metricsUrl ? [`--metrics-url=${server.metricsUrl}`] : []),
					...options.benchArgs
				],
				app
			);
			if (server.extraBody)
				benchOptions.extraBody = { ...benchOptions.extraBody, ...server.extraBody };
			outcome.report = await Bench.runBenchmark(benchOptions, {
				progress: (message) => hooks.progress(`${entry.id}: ${message}`),
				cancelled: hooks.cancelled
			});
			outcome.report.meta.sizes = sizes;
			Bench.writeReport(outcome.report, pairFolder);
		} catch (error) {
			outcome.error = error.message;
		} finally {
			if (server) await stopServer(server.child);
		}
	}
	fs.writeFileSync(path.join(folder, 'comparison.md'), renderComparison(outcomes));
	fs.writeFileSync(
		path.join(folder, 'comparison.json'),
		`${JSON.stringify(
			outcomes.map(({ entry, sizes, skipped, error, report }) => ({
				id: entry.id,
				sizes,
				skipped: skipped || null,
				error: error || null,
				summary: report?.summary || null
			})),
			null,
			'\t'
		)}\n`
	);
	return { outcomes, folder };
}

/**
 * Command-line entry: [--only=a,b] [--install] [--out=dir] [-- bench options].
 */
async function main() {
	const argv = process.argv.slice(2);
	const split = argv.indexOf('--');
	const own = split >= 0 ? argv.slice(0, split) : argv;
	const options = {
		only: null,
		install: false,
		out: null,
		benchArgs: split >= 0 ? argv.slice(split + 1) : []
	};
	for (const arg of own) {
		if (arg === '--install') options.install = true;
		else if (arg.startsWith('--only=')) options.only = arg.slice(7).split(',');
		else if (arg.startsWith('--out=')) options.out = path.resolve(arg.slice(6));
		else if (arg === '--list') {
			for (const entry of JSON.parse(fs.readFileSync(path.join(__dirname, 'runtimes.json'), 'utf8'))
				.runtimes)
				process.stdout.write(`${entry.id.padEnd(28)} ${entry.runtime.padEnd(10)} ${entry.model}\n`);
			return;
		} else throw new Error(`Unknown option ${arg}`);
	}
	let interrupted = false;
	process.on('SIGINT', () => {
		interrupted = true;
		process.stderr.write('\nStopping after the request in flight…\n');
	});
	const { folder } = await runSuite(options, {
		progress: (message) => process.stderr.write(`${message}\n`),
		cancelled: () => interrupted
	});
	process.stdout.write(
		`${fs.readFileSync(path.join(folder, 'comparison.md'), 'utf8')}\nReports in ${folder}\n`
	);
}

if (require.main === module)
	main().catch((error) => {
		process.stderr.write(`${error.stack || error}\n`);
		process.exitCode = 1;
	});

module.exports = { runSuite, sizesFor, admission, renderComparison, RUNTIMES };
