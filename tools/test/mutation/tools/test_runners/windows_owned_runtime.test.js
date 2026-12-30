// tools/test/mutation/tools/test_runners/windows_owned_runtime.test.js

/**
 * ==============================================================================
 * MODULE: The Private Runtime Of The Windows End-To-End Checks
 * DESCRIPTION:
 * What the profile publishes and removes, what each PowerShell script is given
 * (held against the parameters the script declares), and how a receipt is read.
 * The processes are played: no part of this needs Windows.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const SCRIPT = tool('test', 'lib', 'windows-owned-runtime.cjs');
const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
const digestOf = (file) => digest(fs.readFileSync(file));
const OLLAMA = path.join(repoPaths.abs('ergoptia.windows'), 'ai', 'engine', 'ollama');
const SHARED = repoPaths.abs('ergoptia.shared');
const HOST = path.join(REPO, tool('test', 'lib', 'windows-job-host.ps1'));
const HEX = /^[0-9a-f]{32}$/;
const EXTRA =
	'\nmodule.exports = { ...module.exports, runPowerShellFile, lastJsonLine, prepareVendor, powerShellCommandLine };';
const VENDOR = [
	'ergopti_route_plan.ps1',
	'ergopti_network_routes.ps1',
	'ergopti_windows_proxy_config.ps1',
	'ergopti_native_proxy_ex.ps1',
	'ergopti_network_pac.ps1'
];

/** The parameters a script declares: name to whether it is mandatory. */
function declared(file) {
	const source = fs.readFileSync(file, 'utf8');
	const block = /^param\(([\s\S]*?)^\)/m.exec(source)[1];
	return new Map(
		[...block.matchAll(/^\t(.*)\$(\w+)\b[^$]*$/gm)].map(([, before, name]) => [
			name,
			before.includes('Mandatory')
		])
	);
}

/** Name and value of each argument, refused unless the script takes exactly these. */
function named(args, file) {
	const pairs = {};
	for (let at = 0; at < args.length; at += 2) {
		assert.match(args[at], /^-\w+$/);
		assert.ok(!(args[at] in pairs), `${args[at]} twice`);
		pairs[args[at].slice(1)] = args[at + 1];
	}
	if (!file) return pairs;
	const known = declared(file);
	for (const name of Object.keys(pairs)) assert.ok(known.has(name), `${name} is declared`);
	for (const [name, mandatory] of known) assert.ok(!mandatory || name in pairs, `${name} is given`);
	return pairs;
}

/** Loads the runtime on a Windows whose processes the test plays. */
function windows(t, { answer = () => ({}), env = {}, source, spawned = () => {} } = {}) {
	const root = temporary(t);
	const local = path.join(root, 'local');
	const vendor = path.join(root, 'vendor-source');
	fs.mkdirSync(local);
	fs.mkdirSync(vendor);
	for (const name of [...VENDOR, 'ergopti_network_pac.exe', 'ergopti_network_pac.json'])
		fs.writeFileSync(path.join(vendor, name), `the ${name}`);
	const calls = [];
	const hosts = [];
	const doubles = [];
	const { exports } = load(SCRIPT, {
		extra: `${EXTRA}\nmodule.exports.fromVendor = VENDOR;`,
		process: fakeProcess({
			pid: 321,
			env: { SystemRoot: '/win', LOCALAPPDATA: local, KEPT: '1', ...env }
		}),
		fakes: {
			fs: {
				...fs,
				copyFileSync: (from, to) =>
					fs.copyFileSync(
						from.includes(`${path.sep}vendor${path.sep}ergopti`) && !from.startsWith(root)
							? path.join(vendor, path.basename(from))
							: from,
						to
					)
			},
			child_process: {
				spawnSync(command, args, options) {
					calls.push({ command, args, options });
					return { status: 0, stdout: '', stderr: '', ...answer(args, options) };
				},
				spawn(command, args, options) {
					const child = new EventEmitter();
					hosts.push({ command, args, options, child });
					spawned(hosts.at(-1));
					return child;
				}
			},
			'node:net': {
				createServer() {
					const server = new EventEmitter();
					server.listen = (port, address, ready) => {
						assert.deepEqual([port, address], [0, '127.0.0.1']);
						ready();
					};
					server.address = () => ({ port: 4567 });
					server.close = (done) => done();
					return server;
				}
			},
			'./app-dirs.cjs': {
				data: { runtime: { windows: { managed_ollama_folder_name: 'managed' } } }
			},
			'./script-assembly.cjs': {
				copyAssemblies: (...given) => doubles.push(given),
				buildDouble: (name, patch, directory) =>
					doubles.push([name, source === undefined ? null : patch(source), directory])
			}
		}
	});
	return { runtime: exports, root, local, calls, hosts, doubles };
}
const ANCHOR = 'public static Config Read(int maxBytes)\n    {';

test('a PowerShell file runs without the profile or the proxy of the host', (t) => {
	const { runtime, calls } = windows(t, {
		env: {
			...{
				http_proxy: 'a',
				HTTPS_PROXY: 'b',
				ALL_PROXY: 'c',
				no_proxy: 'd',
				OLLAMA_HOST: 'e',
				ollama_models: 'f'
			},
			...{
				PSModulePath: 'g',
				my_http_proxy: 'h',
				http_proxy_x: 'i',
				xPSModulePath: 'j',
				PSModulePath2: 'k'
			}
		}
	});
	const shell = path.join('/win', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
	assert.equal(runtime.POWERSHELL, shell);
	runtime.runPowerShellFile('/a.ps1', ['-X', '1']);
	const [{ command, args, options }] = calls;
	assert.deepEqual(
		[command, ...args],
		[
			shell,
			'-NoLogo',
			'-NoProfile',
			'-NonInteractive',
			'-ExecutionPolicy',
			'Bypass',
			'-File',
			'/a.ps1',
			'-X',
			'1'
		]
	);
	assert.deepEqual([options.encoding, options.windowsHide, options.timeout], ['utf8', true, 60000]);
	const { SystemRoot, LOCALAPPDATA, ...rest } = options.env;
	assert.ok(SystemRoot && LOCALAPPDATA);
	assert.deepEqual(rest, {
		...{ KEPT: '1', my_http_proxy: 'h', http_proxy_x: 'i', xPSModulePath: 'j', PSModulePath2: 'k' },
		PSModulePath: path.join(path.dirname(shell), 'Modules')
	});
	assert.equal(runtime.scrubbedEnvironment({ PSModulePath: 'mine' }).PSModulePath, 'mine');
	assert.equal(
		windows(t, { env: { SystemRoot: '' } }).runtime.POWERSHELL.startsWith('C:\\Windows'),
		true
	);
});

test('only a last line that says ok is an answer', (t) => {
	const { runtime } = windows(t);
	const read = (result) => runtime.lastJsonLine({ status: 0, stderr: 'why', ...result }, 'prepare');
	assert.deepEqual(read({ stdout: 'x\r\n{"ok":true,"a":1}\r\n' }), { ok: true, a: 1 });
	for (const result of [
		{ stdout: '{"ok":true}', status: 1 },
		{ stdout: '{"ok":1}' },
		{ stdout: '{"ok":false}' },
		{ stdout: 'null' },
		{ stdout: '' },
		{ stdout: null }
	])
		assert.throws(() => read(result), /^Error: Managed prepare refused: .*\nwhy$/s);
});

test('the vendor copy changes the settings reader alone, and is sealed by its scripts', (t) => {
	const source = `// a\r\n${ANCHOR.replace('\n', '\r\n')}\r\n  real();\r\n}`;
	const { runtime, root, doubles } = windows(t, { source });
	const directory = path.join(root, 'deep', 'vendor');
	const seal = runtime.prepareVendor(directory);
	assert.deepEqual(
		fs.readdirSync(directory).sort(),
		[...VENDOR, 'ergopti_network_pac.exe', 'ergopti_network_pac.json'].sort()
	);
	assert.equal(seal, digest(VENDOR.map((name) => `${name}\n${digest(`the ${name}`)}\n`).join('')));
	assert.deepEqual(doubles[0], [
		['ergopti_native_proxy_ex.dll', 'ergopti_network_pac.dll', 'ergopti_relay_hop.dll'],
		directory
	]);
	const [name, text, where] = doubles[1];
	assert.deepEqual([name, where], ['ergopti_windows_proxy_config.dll', directory]);
	assert.ok(
		text.startsWith(`// a\n${ANCHOR}\n        Config forced=new Config(); forced.Ok=true;\n`)
	);
	assert.match(
		text,
		/forced\.Proxy=Environment\.GetEnvironmentVariable\("ERGOPTI_E2E_WININET_PROXY"\)\?\?"";/
	);
	assert.match(
		text,
		/forced\.PacUrl=Environment\.GetEnvironmentVariable\("ERGOPTI_E2E_WININET_PAC"\)\?\?"";/
	);
	assert.ok(text.endsWith('if(maxBytes>0) return forced;\n  real();\n}'));
	for (const shape of ['nothing', `${ANCHOR}${ANCHOR}`])
		assert.throws(() => windows(t, { source: shape }).runtime.prepareVendor(directory), {
			message: 'The WinINet reader changed shape: update the test double.'
		});
	const reader = fs.readFileSync(
		path.join(
			repoPaths.abs('ergoptia.windows'),
			'platform/script_native/script_assemblies/ergopti_windows_proxy_config.cs'
		),
		'utf8'
	);
	assert.equal(
		reader.replaceAll('\r\n', '\n').split(ANCHOR).length,
		2,
		'the shipped reader has this shape'
	);
});

/** Answers the calls that make a profile; `fail` names the one that is refused. */
const makes = (fail) => (args) => {
	const action = args.includes('-Command') ? 'zip' : args[args.indexOf('-Action') + 1];
	if (action === fail) return { status: 1, stderr: 'refused' };
	if (action === 'zip') {
		const [, from, to] = /CreateFromDirectory\('(.*)', '(.*)'\)$/.exec(args.at(-1));
		fs.writeFileSync(to, `zip of ${fs.readdirSync(from).sort()}`);
		return {};
	}
	const answer = {
		prepare: { stage_identity: 'stage', manifest_sha256: 'manifest', root_identity: 'root' },
		publish: { version_identity: 'version', version_path: 'C:\\v' }
	}[action];
	return { stdout: `noise\n${JSON.stringify({ ok: true, ...answer })}\n` };
};

test('a profile publishes the stub through the shipped helper, then goes away', (t) => {
	const { runtime, root, local, calls } = windows(t, { answer: makes(), source: ANCHOR });
	const stub = path.join(root, 'stub.exe');
	fs.writeFileSync(stub, 'stub');
	const profile = runtime.createProfile({ stubExecutable: stub });
	const { work, managedRoot, ticket, dispose, vendorDirectory, vendorSha256, ...rest } = profile;
	assert.deepEqual(rest, {
		rootIdentity: 'root',
		stageIdentity: 'version',
		manifestSha256: 'manifest',
		versionPath: 'C:\\v'
	});
	assert.equal(path.dirname(work), os.tmpdir());
	assert.ok(path.basename(work).startsWith('ergopti-relay-e2e-'));
	assert.match(path.relative(local, managedRoot), /^ergopti-relay-e2e-[0-9a-f]{32}[\\/]managed$/);
	assert.match(ticket, HEX);
	assert.deepEqual([vendorDirectory, vendorSha256.length], [path.join(work, 'vendor'), 64]);
	assert.equal(fs.readFileSync(path.join(work, 'release', 'ollama.exe'), 'utf8'), 'stub');
	const [zip, prepare, publish] = calls;
	assert.deepEqual(zip.args.slice(0, 4), ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command']);
	assert.deepEqual(
		[zip.options.encoding, zip.options.windowsHide, zip.command],
		['utf8', true, runtime.POWERSHELL]
	);
	assert.match(
		zip.args[4],
		/^Add-Type -AssemblyName System\.IO\.Compression\.FileSystem; \[IO\.Compression\.ZipFile\]::Create/
	);
	const helper = path.join(OLLAMA, 'ollama_managed_files.ps1');
	const asked = ({ args }) => {
		assert.equal(args[args.indexOf('-File') + 1], helper);
		return named(args.slice(args.indexOf('-File') + 2));
	};
	const catalogue = path.join(work, 'catalogue.json');
	const archive = path.join(work, 'ollama-windows-amd64.zip');
	assert.deepEqual(asked(prepare), {
		...{
			Action: 'prepare',
			ManagedRoot: managedRoot,
			CataloguePath: catalogue,
			CatalogueSha256: digestOf(catalogue)
		},
		...{ AssetId: 'windows-amd64', ArchivePath: archive, TicketId: ticket }
	});
	assert.deepEqual(asked(publish), {
		...{ Action: 'publish', ManagedRoot: managedRoot, TicketId: ticket },
		...{ StageIdentity: 'stage', ManifestSha256: 'manifest' }
	});
	const parameters = declared(helper);
	for (const call of [prepare, publish])
		for (const name of Object.keys(asked(call))) assert.ok(parameters.has(name), name);
	assert.deepEqual(JSON.parse(fs.readFileSync(catalogue, 'utf8')), {
		schema_version: 1,
		version: '0.0.0',
		assets: {
			'windows-amd64': {
				filename: 'ollama-windows-amd64.zip',
				sha256: digestOf(archive),
				bytes: fs.statSync(archive).size
			}
		}
	});
	fs.mkdirSync(managedRoot, { recursive: true });
	dispose();
	assert.ok(!fs.existsSync(work));
	assert.deepEqual(fs.readdirSync(local), []);
});

test('a real release takes the place of the stub', (t) => {
	const { runtime, root } = windows(t, { answer: makes(), source: ANCHOR });
	const release = path.join(root, 'release', 'lib');
	fs.mkdirSync(release, { recursive: true });
	fs.writeFileSync(path.join(release, 'a.dll'), 'a');
	const profile = runtime.createProfile({ releaseDirectory: path.dirname(release) });
	assert.equal(fs.readFileSync(path.join(profile.work, 'release', 'lib', 'a.dll'), 'utf8'), 'a');
	profile.dispose();
});

for (const [step, said] of [
	['zip', 'The stub archive failed: refused'],
	['prepare', 'Managed prepare refused: \nrefused'],
	['publish', 'Managed publish refused: \nrefused']
])
	test(`a profile whose ${step} fails leaves nothing`, (t) => {
		const before = new Set(fs.readdirSync(os.tmpdir()));
		const { runtime, root } = windows(t, { answer: makes(step), source: ANCHOR });
		fs.writeFileSync(path.join(root, 'stub'), '');
		assert.throws(() => runtime.createProfile({ stubExecutable: path.join(root, 'stub') }), {
			message: said
		});
		const left = fs
			.readdirSync(os.tmpdir())
			.filter((name) => name.startsWith('ergopti-relay-e2e-') && !before.has(name));
		assert.deepEqual(left, []);
	});

test('a hosted command line is given files to speak through', async (t) => {
	const { runtime, root, hosts } = windows(t);
	const run = runtime.startHosted({ work: root }, 'the command', { environment: { MORE: '1' } });
	const [{ command, args, options, child }] = hosts;
	assert.equal(command, runtime.POWERSHELL);
	assert.deepEqual(args.slice(0, 7), [
		'-NoLogo',
		'-NoProfile',
		'-NonInteractive',
		'-ExecutionPolicy',
		'Bypass',
		'-File',
		HOST
	]);
	const files = named(args.slice(7), HOST);
	assert.equal(files.ParentPid, '321');
	assert.equal(fs.readFileSync(files.CommandFile, 'utf8'), 'the command');
	const folder = path.dirname(files.CommandFile);
	assert.ok(path.basename(folder).startsWith('host-') && path.dirname(folder) === root);
	const paths = [
		files.CommandFile,
		files.StdoutPath,
		files.StderrPath,
		files.ExitPath,
		files.StopPath
	];
	assert.equal(new Set(paths).size, 5);
	assert.deepEqual(
		[options.windowsHide, options.stdio, options.env.MORE, options.env.KEPT],
		[true, 'ignore', '1', '1']
	);
	assert.ok(!('ERGOPTI_E2E_NETONLY_PASSWORD' in options.env));
	assert.deepEqual(
		[run.stdout(), run.stderr(), run.hostError(), run.exitCode()],
		['', '', '', null]
	);
	fs.writeFileSync(files.StdoutPath, 'out');
	fs.writeFileSync(files.StderrPath, 'err');
	fs.writeFileSync(`${files.ExitPath}.error`, 'host');
	fs.writeFileSync(files.ExitPath, '3');
	assert.deepEqual(
		[run.stdout(), run.stderr(), run.hostError(), run.exitCode()],
		['out', 'err', 'host', 3]
	);
	let stopped = false;
	const stop = run.stop().then(() => (stopped = true));
	assert.ok(fs.existsSync(files.StopPath));
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(stopped, false, 'a stop waits for the end of the host');
	child.emit('exit', 0);
	await stop;
	assert.equal(await run.finished, 0);
	runtime.startHosted({ work: root }, 'c', { netOnly: { user: 'u', domain: 'd', password: 'p' } });
	const signed = hosts[1];
	const given = named(signed.args.slice(7), HOST);
	assert.deepEqual([given.NetOnlyUser, given.NetOnlyDomain], ['u', 'd']);
	assert.equal(signed.options.env.ERGOPTI_E2E_NETONLY_PASSWORD, 'p');
	assert.ok(!signed.args.includes('p'), 'the password is on no command line');
	runtime.startHosted({ work: root }, 'c');
	assert.equal(hosts.length, 3);
});

const PROFILE = {
	...{
		managedRoot: 'M:\\root',
		rootIdentity: 'R',
		versionPath: 'V',
		stageIdentity: 'S',
		ticket: 'T'
	},
	...{ manifestSha256: 'MS', vendorDirectory: 'VD', vendorSha256: 'VS' }
};
const TIMINGS = { deadlineMs: 1, dialMs: 2, handshakeMs: 3, idleMs: 4, probeMs: 5, listProbeMs: 6 };
const pinned = (name, file) => ({ [`${name}Path`]: file, [`${name}Sha256`]: digestOf(file) });
const LAUNCHER = path.join(OLLAMA, 'ollama-runtime-launch.ps1');
const OWNED = {
	...{
		ManagedRoot: 'M:\\root',
		RootIdentity: 'R',
		PublishedPath: 'V',
		StageIdentity: 'S',
		TicketId: 'T',
		ManifestSha256: 'MS'
	},
	...pinned('ManagedHelper', path.join(OLLAMA, 'ollama_managed_files.ps1')),
	...pinned('ServeEnvironment', path.join(SHARED, 'ai/data/managed_ollama_environment.json'))
};

test('the launcher is given each parameter it declares', (t) => {
	const { runtime } = windows(t);
	const options = { port: 11, runtimeTicket: 'RT', timings: TIMINGS };
	const { StartedTick, ...given } = named(runtime.launcherArguments(PROFILE, options), LAUNCHER);
	assert.ok(
		Math.abs(Number(StartedTick) - (os.uptime() * 1000 - 2000)) < 1000,
		'a tick two seconds ago'
	);
	assert.match(StartedTick, /^-?\d+$/);
	const data = (name) => path.join(SHARED, 'core/network/data', name);
	assert.deepEqual(given, {
		...OWNED,
		...{
			RuntimeTicket: 'RT',
			Port: '11',
			DeadlineMs: '1',
			VendorDirectory: 'VD',
			VendorSha256: 'VS'
		},
		...pinned('ProxyPolicy', data('proxy_policy.json')),
		...pinned('UpdaterDefaults', path.join(SHARED, 'updater/data/defaults.json')),
		...pinned('RouteOrigins', data('route_origins.json')),
		...pinned('ProxyRelayContract', data('proxy_auth_relay.json')),
		...{
			ProxyRelayDialMs: '2',
			ProxyRelayHandshakeMs: '3',
			ProxyRelayIdleMs: '4',
			ProxyRelayProbeMs: '5',
			ProxyListProbeMs: '6'
		}
	});
	const relayed = named(
		runtime.launcherArguments(PROFILE, { ...options, relayPath: 'relay', relaySha256: 'RS' }),
		LAUNCHER
	);
	assert.deepEqual([relayed.ProxyRelayPath, relayed.ProxyRelaySha256], ['relay', 'RS']);
});

test('a launch says where its receipt will be, on a port of its own', async (t) => {
	const { runtime, root, hosts } = windows(t);
	const profile = { ...PROFILE, work: root };
	const run = await runtime.launch(profile, { timings: TIMINGS, environment: { MORE: '2' } });
	assert.equal(run.port, 4567);
	assert.match(run.runtimeTicket, HEX);
	assert.equal(run.receiptPath, path.join('M:\\root', `.runtime-${run.runtimeTicket}.json`));
	const command = fs.readFileSync(named(hosts[0].args.slice(7)).CommandFile, 'utf8');
	const start = `"${runtime.POWERSHELL}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${LAUNCHER}" -ManagedHelperPath "${path.join(OLLAMA, 'ollama_managed_files.ps1')}" -`;
	assert.ok(command.startsWith(start), command.slice(0, start.length));
	assert.ok(
		command.includes(` -Port "4567" `) &&
			command.includes(` -RuntimeTicket "${run.runtimeTicket}" `)
	);
	assert.equal(hosts[0].options.env.MORE, '2');
	const other = await runtime.launch(profile, {
		timings: TIMINGS,
		port: 9,
		launcher: '/mine.ps1',
		netOnly: { user: 'u', domain: 'd', password: 'p' }
	});
	assert.equal(other.port, 9);
	assert.ok(
		fs
			.readFileSync(named(hosts[1].args.slice(7)).CommandFile, 'utf8')
			.includes('-File "/mine.ps1" ')
	);
	assert.equal(named(hosts[1].args.slice(7)).NetOnlyUser, 'u');
});

test('a receipt is read once it is whole', async (t) => {
	const { runtime, root } = windows(t);
	const receiptPath = path.join(root, 'receipt');
	const run = { receiptPath, finished: new Promise(() => {}) };
	setTimeout(() => fs.writeFileSync(receiptPath, '{"a":'), 60);
	setTimeout(() => fs.writeFileSync(receiptPath, '{"a":1}'), 130);
	setTimeout(() => fs.writeFileSync(receiptPath, '{bad}\n'), 200);
	setTimeout(() => fs.writeFileSync(receiptPath, '{"a":2}\n'), 300);
	const { receipt, image } = await runtime.waitForReceipt(run, 10000);
	assert.deepEqual([receipt, image.toString()], [{ a: 2 }, '{"a":2}\n']);
});

test('a launcher that ended or a wait that is over gives no receipt', async (t) => {
	const { runtime, root } = windows(t);
	const receiptPath = path.join(root, 'absent');
	const started = Date.now();
	assert.equal(
		await runtime.waitForReceipt({ receiptPath, finished: Promise.resolve() }, 60000),
		null
	);
	assert.ok(Date.now() - started < 5000, 'its end is not waited past');
	assert.equal(
		await runtime.waitForReceipt({ receiptPath, finished: new Promise(() => {}) }, 120),
		null
	);
	fs.writeFileSync(receiptPath, '{"late":true}\n');
	const { receipt } = await runtime.waitForReceipt(
		{ receiptPath, finished: Promise.resolve() },
		60000
	);
	assert.deepEqual(receipt, { late: true }, 'the receipt of a launcher that ended still counts');
	fs.rmSync(receiptPath);
	fs.mkdirSync(receiptPath);
	await assert.rejects(
		runtime.waitForReceipt({ receiptPath, finished: new Promise(() => {}) }, 500),
		{ code: 'EISDIR' }
	);
});

test('a pull is given each parameter its worker declares, and answers how it ended', async (t) => {
	const { runtime, root, hosts } = windows(t, {
		spawned({ args, child }) {
			const files = named(args.slice(7));
			fs.writeFileSync(files.ExitPath, '1');
			fs.writeFileSync(files.StdoutPath, 'out');
			fs.writeFileSync(files.StderrPath, 'err');
			fs.writeFileSync(`${files.ExitPath}.error`, 'host');
			setImmediate(() => child.emit('exit', 0));
		}
	});
	const image = Buffer.from('image');
	const ready = { image, receipt: { ready_file_identity: 'RF' } };
	const run = { runtimeTicket: 'RT', port: 12 };
	const profile = { ...PROFILE, work: root };
	const ended = await runtime.pull(profile, run, ready, 'tiny:latest', {
		environment: { MORE: '3' }
	});
	assert.deepEqual(ended, { code: 1, stdout: 'out', stderr: 'err', hostError: 'host' });
	assert.equal(hosts[0].options.env.MORE, '3');
	const worker = path.join(OLLAMA, 'ollama-model-pull.ps1');
	const command = fs.readFileSync(named(hosts[0].args.slice(7)).CommandFile, 'utf8');
	const [, script, rest] = /-File "([^"]*)" (.*)$/.exec(command);
	assert.equal(script, worker);
	const args = [...rest.matchAll(/(-\w+) "([^"]*)"/g)].flatMap(([, name, value]) => [name, value]);
	assert.equal(args.length, rest.split(' -').length * 2);
	assert.deepEqual(named(args, worker), {
		...OWNED,
		...pinned('RuntimeLauncher', LAUNCHER),
		...{
			RuntimeTicket: 'RT',
			ReadyFileIdentity: 'RF',
			ReadyImageSha256: digest(image),
			Port: '12',
			Model: 'tiny:latest'
		}
	});
	await runtime.pull(profile, run, ready, 'm', {
		netOnly: { user: 'u', domain: 'd', password: 'p' }
	});
	assert.equal(named(hosts[1].args.slice(7)).NetOnlyUser, 'u');
	await runtime.pull(profile, run, ready, 'm');
	assert.equal(hosts.length, 3);
});
