// tools/test/mutation/tools/test_runners/lib/real_daemon.js

/**
 * ==============================================================================
 * MODULE: A Played Real Daemon
 * DESCRIPTION:
 * Runs the cases of windows-real-ollama.cjs without Windows: the release on disk is
 * a small file, and the daemon, its launcher, the proxies and the registries do what
 * a sound product does, unless the test makes one of them lie.
 * ==============================================================================
 */

import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after } from 'node:test';
import repoPaths from '../../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../../lib/load-source.js';

const SCRIPT = tool('test', 'lib', 'windows-real-ollama.cjs');
const SHARED = repoPaths.abs('ergoptia.shared');
const LLM = repoPaths.abs('ergoptia.windows', 'ai', 'engine');
export const RELEASE = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'ai/data/ollama_release.json'), 'utf8')
);
const AUTHORITY = 'registry.ollama.ai:443';
const HOST = 'registry.ollama.ai';
const X509 = 'pulling\ntls: failed to verify certificate: x509: unknown authority\n';
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');
const EXTRA =
	'\nmodule.exports = { ...module.exports, pullErrorClass, lastLine, ownedProcesses, generate, insecurePull };';

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-real-daemon-'));
after(() => fs.rmSync(root, { recursive: true, force: true }));
const temporary = () => fs.mkdtempSync(path.join(root, 'w-'));

/** A temporary profile of Windows, holding the fetched release unless told not to. */
export function installed({ stamp = {}, stamped = true } = {}) {
	const local = temporary();
	const home = path.join(local, 'Programs', `ergopti-ollama-e2e-${RELEASE.version}`);
	const release = path.join(home, 'release');
	fs.mkdirSync(release, { recursive: true });
	fs.writeFileSync(path.join(release, 'ollama.exe'), 'the daemon');
	const whole = {
		archive_sha256: RELEASE.assets['windows-amd64'].sha256,
		ollama_sha256: sha256('the daemon')
	};
	if (stamped)
		fs.writeFileSync(
			path.join(home, 'ergopti-e2e-release.json'),
			JSON.stringify({ ...whole, ...stamp })
		);
	return { local, home, release };
}

/** The parts of the world the cases touch; each may be replaced through `lies`. */
class World {
	constructor(lies) {
		this.lies = lies;
		this.journal = [];
		this.open = new Set();
		this.running = [];
		this.registries = [];
		this.proxies = [];
		this.runs = [];
		this.delays = [];
		this.tls = { port: 4430, serverNames: ['before.invalid'] };
		this.profile = null;
	}

	/** What a part does: its lie when the test gave one, else the sound behavior. */
	does(part, sound, ...given) {
		const lie = this.lies[part];
		return lie ? lie(sound, ...given, this) : sound();
	}

	opened(kind, value) {
		this.open.add(value);
		return Object.assign(value, {
			kind,
			close: async () => void this.open.delete(value)
		});
	}

	registry(spec) {
		const registry = this.opened('registry', {
			spec,
			mode: spec.mode,
			port: 5000 + this.registries.length,
			requests: []
		});
		registry.setMode = (mode) => (registry.mode = mode);
		this.registries.push(registry);
		return registry;
	}

	proxy(spec) {
		const port = 3000 + this.proxies.length;
		const proxy = this.opened('proxy', { spec, port, events: [], url: `proxy://fake:${port}` });
		this.proxies.push(proxy);
		return proxy;
	}

	createProfile(given) {
		const work = temporary();
		const managedRoot = path.join(work, "it's managed");
		this.profile = this.opened('profile', { given, work, managedRoot });
		this.profile.versionPath = path.join(managedRoot, 'versions', '1');
		this.profile.dispose = () => this.open.delete(this.profile);
		return this.profile;
	}

	async launch(profile, options) {
		const at = this.runs.length;
		const receiptPath = path.join(profile.work, 'receipt.json');
		fs.writeFileSync(receiptPath, '{}');
		const run = this.opened('run', { options, port: 1200 + at, receiptPath, profile });
		run.pids = [100 + at * 10, 101 + at * 10];
		run.stderr = () => 'daemon said';
		run.hostError = () => 'host said';
		run.stop = async () => {
			this.does('stop', () => (this.running = []));
			this.open.delete(run);
			run.stopped?.();
		};
		this.running = [...run.pids];
		this.runs.push(run);
		return run;
	}

	async waitForReceipt(run, timeout) {
		this.journal.push(['receipt', timeout]);
		const { environment, netOnly } = run.options;
		const isRelay = !environment.HTTP_PROXY && !environment.ERGOPTI_PROXY_OVERRIDE;
		const refused = isRelay && netOnly?.password === 'wrong';
		const receipt = { launcher_pid: run.pids[0], child_pid: run.pids[1] };
		receipt.proxy_tunnel = 'open';
		if (isRelay) receipt.proxy_tunnel = refused ? 'relay_refused' : 'relay';
		if (isRelay) receipt.proxy_relay = refused ? 'sign_in_rejected' : 'required_ntlm';
		return this.does('receipt', () => ({ receipt }), { receipt });
	}

	/** The registry behind the proxy a run was given, and that proxy. */
	routeOf(environment) {
		const proxy = this.proxies.find(({ port }) => environment.HTTP_PROXY?.endsWith(`:${port}`));
		const registry = this.registries.find(({ port }) => port === proxy.spec.plainUpstream?.port);
		return { proxy, registry };
	}

	/** One whole pull of the insecure registry: the manifest, a redirect, the bytes. */
	fetched(environment) {
		const { proxy, registry } = this.routeOf(environment);
		const name = `/storage/sha256:${registry.port}`;
		proxy.events.push({ outcome: 'forwarded', url: `http://${HOST}/v2/tiny/manifests/latest` });
		const rows = [
			{ method: 'GET', path: '/v2/tiny/manifests/latest', proxied: true },
			{ method: 'HEAD', path: '/v2/tiny/blobs/sha256:1', proxied: false },
			{ method: 'GET', path: '/v2/tiny/blobs/sha256:1', proxied: true },
			{ method: 'GET', path: name, proxied: true }
		];
		registry.requests.push(...this.does('requests', () => rows, rows));
		this.does('manifest', () => {}, proxy);
		const blob = path.join(
			this.profile.managedRoot,
			'models',
			'blobs',
			path.basename(name).replace(':', '-')
		);
		return { registry, blob };
	}

	startHosted(profile, command, options) {
		const { registry, blob } = this.fetched(options.environment);
		this.journal.push(['hosted', command, options]);
		const ends = { mode: registry.mode, blob };
		const mismatch = 'verifying\nError: digest mismatch, file must be downloaded again\n';
		const end = { code: registry.mode === 'ok' ? 0 : 1, stderr: mismatch };
		let finished = Promise.resolve();
		if (registry.mode === 'ok') {
			fs.mkdirSync(path.dirname(blob), { recursive: true });
			fs.writeFileSync(blob, 'x');
		}
		if (registry.mode === 'stall') {
			this.running.push(500);
			finished = new Promise((resolve) => (this.runs.at(-1).stopped = resolve));
		}
		this.does('hosted', () => {}, end, ends);
		return {
			finished: end.finished ?? finished,
			exitCode: () => end.code,
			stderr: () => end.stderr
		};
	}

	async pull(profile, run, ready, model, options) {
		this.journal.push(['pull', run.port, model, options.environment === run.options.environment]);
		const { environment, netOnly } = run.options;
		const override = environment.ERGOPTI_PROXY_OVERRIDE;
		const asked = override || `:${environment.ERGOPTI_E2E_WININET_PROXY.split(':')[1]}`;
		const proxy = this.proxies.find(({ url }) => url.endsWith(asked));
		const end = { code: 1, stderr: X509 };
		if (netOnly?.password === 'wrong') {
			Object.assign(end, { code: 3, stderr: 'proxy_relay sign_in_rejected' });
		} else if (!proxy.spec.identity) {
			if (netOnly) proxy.events.push({ outcome: 'credential_verified' });
			proxy.events.push({ outcome: 'tunnel', authority: AUTHORITY });
			this.tls.serverNames.push(HOST);
		}
		this.does('pull', () => {}, end, proxy, run.options);
		return end;
	}

	async fetch(url, options) {
		const { port, pathname } = new URL(url);
		const run = this.runs.find((row) => row.port === Number(port));
		const body = options?.body && JSON.parse(options.body);
		this.journal.push(['fetch', pathname, options?.method, body, options?.signal]);
		const answers = {
			'/api/version': () => ({ version: RELEASE.version }),
			'/api/generate': () => ({
				done: true,
				response: 'a',
				prompt_eval_count: 1,
				eval_count: 4
			})
		};
		let reply = { status: 200 };
		if (pathname === '/api/pull') {
			this.fetched(run.options.environment);
			reply.text = '{"status":"pulling"}\n\n{"status":"success"}\n';
		} else reply.text = JSON.stringify(answers[pathname]());
		reply = this.does('fetch', () => reply, reply, pathname);
		return { ...reply, text: async () => reply.text, json: async () => JSON.parse(reply.text) };
	}

	spawnSync(...call) {
		this.journal.push(['processes', ...call]);
		const done = { status: 0, stderr: 'why', stdout: `${this.running.join(',')}\r\n` };
		return this.does('processes', () => done, done);
	}
}

/** Loads the cases over a world, and what they only use inside. */
export function daemon({ lies = {}, env = {}, now, bootstrap } = {}) {
	const world = new World(lies);
	const console_ = fakeConsole();
	const { exports } = load(SCRIPT, {
		extra: EXTRA,
		process: fakeProcess({ platform: 'win32', env }),
		console: console_,
		globals: {
			fetch: (...given) => world.fetch(...given),
			AbortSignal: { timeout: (ms) => ms },
			...(now && { Date: { now } })
		},
		fakes: {
			fs: {
				...fs,
				readFileSync: (file, ...rest) =>
					bootstrap && file.endsWith('managed_bootstrap.ahk')
						? bootstrap
						: fs.readFileSync(file, ...rest)
			},
			child_process: { spawnSync: (...given) => world.spawnSync(...given) },
			'./fake-network.cjs': {
				startFakeOllamaRegistry: async (spec) => world.registry(spec),
				startFakeProxy: async (spec) => world.proxy(spec),
				startFakeSocks5Proxy: async (spec) => world.proxy(spec),
				selfSignedCertificate: (...given) => ({ given })
			},
			'./tiny-gguf.cjs': { buildTinyGguf: (name) => Buffer.from(name) },
			'./windows-owned-runtime.cjs': {
				...{ SHARED, LLM, POWERSHELL: 'powershell.exe' },
				sha256File: (file) => sha256(fs.readFileSync(file)),
				delay: async (ms) => {
					world.delays.push(ms);
					world.does('delay', () => {}, ms);
				},
				createProfile: (given) => world.createProfile(given),
				launch: (...given) => world.launch(...given),
				waitForReceipt: (...given) => world.waitForReceipt(...given),
				startHosted: (...given) => world.startHosted(...given),
				pull: (...given) => world.pull(...given)
			}
		}
	});
	return { ...exports, world, out: console_.out, console: console_ };
}

/**
 * Runs every case, and keeps going after a red one, as the command does.
 * @returns {Promise<object>} The names that ran, the red ones with their message, the world.
 */
export async function cases({ lies = {}, install, now, ports = () => '', only = '' } = {}) {
	const { local, release } = installed(install);
	const loaded = daemon({ lies, env: { LOCALAPPDATA: local }, now });
	const { world } = loaded;
	const ran = [];
	const red = {};
	const skipped = [];
	const asked = [];
	const row = (kind) => async (name, body) => {
		if (!name.includes(only)) return;
		ran.push([kind, name]);
		const before = new Set(world.open);
		try {
			await body();
		} catch (error) {
			red[name] = error.message;
		}
		for (const left of world.open)
			if (!before.has(left) && left.kind === 'run')
				red[name] = `${red[name] ?? ''} left ${left.kind}`;
	};
	const relay = { relayPath: 'relay.exe', relaySha256: 'aa', timings: { dialMs: 1 } };
	const netOnly = {
		good: { user: 'u', password: 'good' },
		wrong: { user: 'u', password: 'wrong' }
	};
	await loaded.runRealDaemonCases({
		check: row('check'),
		signedIn: row('signedIn'),
		skip: (...given) => skipped.push(given),
		relay,
		netOnly,
		tlsRegistry: world.tls,
		forbiddenPortRows: (pids) => (asked.push(pids), ports(pids))
	});
	return { ran, red, skipped, asked, world, relay, netOnly, release, out: loaded.console.out };
}
