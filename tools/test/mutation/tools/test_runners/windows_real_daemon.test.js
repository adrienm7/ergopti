// tools/test/mutation/tools/test_runners/windows_real_daemon.test.js

/**
 * ==============================================================================
 * MODULE: What The Cases Of The Real Daemon Prove
 * DESCRIPTION:
 * The optional Windows cases that start the official ollama.exe: which release they
 * accept, what they start and ask, and that each is red when the daemon, its proxy
 * or its launcher does not do what the case is named after.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { tool } from '../lib/load-source.js';
import { RELEASE, cases, daemon, installed } from './lib/real_daemon.js';

const FETCH = `run node ${tool('test', 'fetch-real-ollama.cjs')} (about 1.5 GB)`;
const NAMES = {
	pull: 'real daemon: a pull through the proxy, then a real inference',
	bytes: 'real daemon: blob bytes come through the proxy too',
	digest: 'real daemon: a digest mismatch is named, retried from clean, and heals',
	quit: 'real daemon: quit during a pull leaves nothing running',
	relay: 'real daemon: the signed-in relay carries its TLS to the registry, which it then judges',
	refused: 'real daemon: a refused relay keeps the daemon up, refuses the pull, inference answers',
	socks: 'real daemon: a socks override reaches the registry through the socks proxy',
	https: 'real daemon: an https override makes the daemon judge the proxy certificate'
};

test('the pull error classes are read from the Windows source that owns them', () => {
	const { pullErrorClass } = daemon();
	assert.equal(pullErrorClass('Error: Digest Mismatch, retry'), 'digest_mismatch');
	assert.equal(pullErrorClass('x509: certificate signed by nobody'), 'certificate');
	assert.equal(pullErrorClass('all is well'), '');
	const moved = daemon({ bootstrap: 'global OTHER := []\n' });
	assert.throws(() => moved.pullErrorClass('x'), {
		message: 'the bootstrap names its pull error classes'
	});
});

test('the release is the pinned one, whole, or the row says how to fetch it', () => {
	const found = (install) => {
		const { local, home, release } = installed(install);
		const loaded = daemon({ env: { LOCALAPPDATA: local } });
		assert.equal(loaded.releaseHome(), home);
		return [loaded.findRealRelease(), release];
	};
	const [whole, release] = found();
	assert.deepEqual(whole, { directory: release });
	for (const [install, reason] of [
		[{ stamped: false }, 'no real Ollama release here'],
		[{ stamp: { archive_sha256: 'x' } }, 'the fetched release is not the pinned one'],
		[{ stamp: { ollama_sha256: 'x' } }, 'the fetched ollama.exe changed']
	])
		assert.deepEqual(found(install)[0], { reason: `${reason}: ${FETCH}` });
	assert.equal(
		daemon().releaseHome(),
		path.join('Programs', `ergopti-ollama-e2e-${RELEASE.version}`)
	);
	assert.equal(daemon().STAMP_NAME, 'ergopti-e2e-release.json');
});

test('without the release the cases are one skipped row', async () => {
	const { skipped, ran, world } = await cases({ install: { stamped: false } });
	assert.deepEqual(skipped, [
		[
			'real daemon: the pinned ollama.exe under the real launcher',
			`no real Ollama release here: ${FETCH}`
		]
	]);
	assert.deepEqual([ran, world.proxies.length, world.profile], [[], 0, null]);
});

test('a sound daemon passes every case and leaves nothing open', async () => {
	const { ran, red, world, asked, out, release, relay, netOnly } = await cases();
	assert.deepEqual(red, {});
	const signedIn = [NAMES.relay, NAMES.refused];
	assert.deepEqual(
		ran,
		Object.values(NAMES).map((name) => [signedIn.includes(name) ? 'signedIn' : 'check', name])
	);
	assert.equal(world.open.size, 0);
	assert.deepEqual(world.profile.given, { releaseDirectory: release });
	assert.deepEqual(
		asked,
		world.runs.map(({ pids }) => pids)
	);
	assert.deepEqual(out, [
		`# daemon: the official ollama.exe ${RELEASE.version}`,
		'# inference: 1 prompt, 4 generated',
		'# the daemon said: Error: digest mismatch, file must be downloaded again',
		'# the daemon said: tls: failed to verify certificate: x509: unknown authority',
		'# the daemon said: tls: failed to verify certificate: x509: unknown authority'
	]);
	const base = (port, plain = `http://127.0.0.1:${port}`, override = '') => ({
		USERPROFILE: path.join(world.profile.work, 'home'),
		HTTP_PROXY: plain,
		ERGOPTI_E2E_WININET_PROXY: `127.0.0.1:${port}`,
		ERGOPTI_E2E_WININET_PAC: '',
		ERGOPTI_PROXY_OVERRIDE: override
	});
	const given = (environment, identity = null) => ({ ...relay, netOnly: identity, environment });
	assert.deepEqual(
		world.runs.map(({ options }) => options),
		[
			given(base(3000)),
			given(base(3001)),
			given(base(3002)),
			given(base(3003, ''), netOnly.good),
			given(base(3004, ''), netOnly.wrong),
			given(base(3000, '', 'proxy://fake:3005')),
			given(base(3000, '', 'proxy://fake:3006'))
		]
	);
	const upstream = { port: world.tls.port };
	const plain = (port) => ({ mode: 'open', upstream, plainUpstream: { port } });
	assert.deepEqual(
		world.proxies.map(({ spec }) => spec),
		[
			plain(5000),
			plain(5001),
			plain(5002),
			{ mode: 'ntlm', upstream },
			{ mode: 'ntlm', upstream },
			{ upstream },
			{ mode: 'open', upstream, identity: { given: ['fake-proxy.invalid', 'ecdsa'] } }
		]
	);
	assert.ok(
		world.delays.includes(200) && world.delays.includes(3000),
		'what may restart is waited for'
	);
});

test('the registries serve a model the daemon can run', async () => {
	const { world } = await cases();
	assert.deepEqual(
		world.registries.map(({ spec }) => [spec.mode, String(spec.layers[0].bytes)]),
		[
			['ok', 'ergopti-tiny'],
			['digest_mismatch', 'ergopti-digest'],
			['stall', 'ergopti-stall']
		]
	);
	const [{ spec }] = world.registries;
	assert.equal(spec.config.mediaType, 'application/vnd.docker.container.image.v1+json');
	assert.deepEqual(
		spec.layers.map(({ mediaType }) => mediaType),
		['application/vnd.ollama.image.model']
	);
	assert.deepEqual(JSON.parse(spec.config.bytes), {
		model_format: 'gguf',
		model_family: 'llama',
		model_families: ['llama'],
		model_type: 'tiny',
		file_type: 'F32',
		architecture: 'amd64',
		os: 'windows'
	});
});

test('what the daemon, its command line and the system are asked', async () => {
	const { world } = await cases();
	const of = (kind) => world.journal.filter(([name]) => name === kind).map(([, ...rest]) => rest);
	const inference = {
		...{ model: 'tiny:latest', prompt: 'the', raw: true, stream: false },
		options: { num_predict: 4, seed: 1 }
	};
	assert.deepEqual(of('fetch'), [
		['/api/version', undefined, undefined, undefined],
		['/api/pull', 'POST', { model: 'tiny:latest', insecure: true, stream: true }, 120000],
		['/api/generate', 'POST', inference, 120000],
		['/api/generate', 'POST', inference, 120000]
	]);
	assert.ok(of('receipt').every(([ms]) => ms === 60000));
	assert.deepEqual(
		of('pull').map((row) => row.slice(1)),
		Array(4).fill(['tiny:latest', true])
	);
	const executable = path.join(world.profile.versionPath, 'ollama.exe');
	const pull = (model, run) => [
		`"${executable}" pull --insecure "${model}"`,
		{
			environment: {
				...world.runs[run].options.environment,
				OLLAMA_HOST: `127.0.0.1:${world.runs[run].port}`
			}
		}
	];
	assert.deepEqual(of('hosted'), [
		...Array(3).fill(pull('digest:latest', 1)),
		pull('stall:latest', 2)
	]);
	const [command, args, options] = of('processes')[0];
	assert.equal(command, 'powershell.exe');
	assert.deepEqual(args.slice(0, 4), ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command']);
	const root = world.profile.managedRoot.replaceAll("'", "''");
	assert.equal(
		args[4],
		`@(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith('${root}', [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { $_.ProcessId }) -join ','`
	);
	assert.deepEqual(options, { encoding: 'utf8', windowsHide: true });
});

/** One lie, the case it must turn red, and what that case says. */
const nth = (count, change) => {
	let seen = 0;
	return (sound, ...given) => {
		if (++seen === count) change(...given);
		return sound();
	};
};
const onPull = (index, change) => ({ pull: nth(index, change) });
const onHosted = (index, change) => ({ hosted: nth(index, change) });
const answered = (route, change) => ({
	fetch: (sound, reply, asked) => (asked === route && change(reply), sound())
});
const generated = (change) =>
	answered('/api/generate', (reply) => {
		reply.text = JSON.stringify({ ...JSON.parse(reply.text), ...change });
	});
const stamped = (index, change) => ({
	receipt: nth(index, ({ receipt }) => Object.assign(receipt, change))
});
const LIES = {
	'the launcher found no proxy': [stamped(1, { proxy_tunnel: 'none' }), 'pull', /probed the proxy/],
	'another build serves': [
		answered('/api/version', (r) => (r.text = '{"version":"0"}')),
		'pull',
		/pinned build/
	],
	'the pull ended early': [
		answered('/api/pull', (r) => (r.text = '{"status":"success"}\n{"status":"pulling"}')),
		'pull',
		/pulling/
	],
	'the pull said nothing': [answered('/api/pull', (r) => (r.text = '')), 'pull', /\{\}/],
	'the manifest was forwarded by nobody': [
		{ manifest: nth(1, (proxy) => (proxy.events.length = 0)) },
		'pull',
		/manifest came/
	],
	'the manifest was only refused': [
		{ manifest: nth(1, (proxy) => (proxy.events[0].outcome = 'refused')) },
		'pull',
		/manifest came/
	],
	'only another address was forwarded': [
		{ manifest: nth(1, (proxy) => (proxy.events[0].url = '/v2/')) },
		'pull',
		/manifest came/
	],
	'the daemon answers no inference': [
		answered('/api/generate', (r) => (r.status = 500)),
		'pull',
		/the daemon answers/
	],
	'the inference never ended': [generated({ done: false }), 'pull', /the inference ended/],
	'the runner read no prompt': [generated({ prompt_eval_count: 0 }), 'pull', /read the prompt/],
	'the inference has no text': [generated({ response: 4 }), 'pull', /number/],
	'the bytes came directly': [
		{ requests: nth(1, (rows) => (rows[3].proxied = false)) },
		'bytes',
		/"proxied":false/
	],
	'no byte was read': [{ requests: nth(1, (rows) => rows.pop()) }, 'bytes', /storage URL/],
	'the redirect came directly': [
		{ requests: nth(1, (rows) => (rows[2].proxied = false)) },
		'bytes',
		/falsy/
	],
	'no redirect was asked for': [
		{ requests: nth(1, (rows) => rows.splice(2, 1)) },
		'bytes',
		/falsy/
	],
	'a mismatch passed': [onHosted(1, (end) => (end.code = 0)), 'digest', /mismatch/],
	'a mismatch had no name': [onHosted(1, (end) => (end.stderr = 'why')), 'digest', /why/],
	'a second mismatch passed': [
		onHosted(2, (end) => (end.code = 0)),
		'digest',
		/second mismatch stays/
	],
	'a second mismatch had no name': [onHosted(2, (end) => (end.stderr = 'why')), 'digest', /why/],
	'the retry downloaded nothing': [
		{ requests: nth(3, (rows) => rows.pop()) },
		'digest',
		/downloads again/
	],
	'the retry never heals': [onHosted(3, (end) => (end.code = 1)), 'digest', /can succeed/],
	'the pull outlives its daemon as a success': [
		onHosted(4, (end) => (end.code = 0)),
		'quit',
		/not a success/
	],
	'the pull never ends': [
		onHosted(4, (end) => (end.finished = new Promise(() => {}))),
		'quit',
		/ended with its daemon/
	],
	'the relay was not used': [stamped(4, { proxy_tunnel: 'open' }), 'relay', /'open'/],
	'the relay asked for no sign-in': [stamped(4, { proxy_relay: 'none' }), 'relay', /'none'/],
	'the relay pull passed': [onPull(1, (end) => (end.code = 0)), 'relay', /x509/],
	'the relay hid the certificate': [
		onPull(1, (end) => (end.stderr = 'reset')),
		'relay',
		/end to end/
	],
	'the proof was never verified': [
		onPull(1, (_, proxy) => proxy.events.shift()),
		'relay',
		/verified/
	],
	'the relay opened no tunnel': [
		onPull(1, (_, proxy) => (proxy.events[1].outcome = 'refused')),
		'relay',
		/falsy/
	],
	'the tunnel went elsewhere': [
		onPull(1, (_, proxy) => (proxy.events[1].authority = 'other:443')),
		'relay',
		/falsy/
	],
	'the refused relay is not told': [stamped(5, { proxy_tunnel: 'relay' }), 'refused', /'relay'/],
	'the refusal has another name': [stamped(5, { proxy_relay: 'x' }), 'refused', /'x'/],
	'the refused pull ended as another failure': [
		onPull(2, (end) => (end.code = 1)),
		'refused',
		/sign_in/
	],
	'the refused pull does not say why': [onPull(2, (end) => (end.stderr = 'x')), 'refused', /match/],
	'the socks pull passed': [onPull(3, (end) => (end.code = 0)), 'socks', /x509/],
	'the socks pull hid the certificate': [
		onPull(3, (end) => (end.stderr = 'reset')),
		'socks',
		/match/
	],
	'the socks proxy saw nothing': [
		onPull(3, (_, proxy) => (proxy.events.length = 0)),
		'socks',
		/\[\]/
	],
	'the https pull passed': [onPull(4, (end) => (end.code = 0)), 'https', /x509/],
	'the https pull hid the certificate': [
		onPull(4, (end) => (end.stderr = 'reset')),
		'https',
		/match/
	],
	'a tunnel opened on a proxy nobody trusts': [
		onPull(4, (_, proxy) => proxy.events.push({})),
		'https',
		/no tunnel opens/
	]
};

for (const [lie, [lies, name, said]] of Object.entries(LIES))
	test(`${lie}: its case is red, and closes what it opened`, async () => {
		const { red, world } = await cases({ lies });
		assert.match(red[NAMES[name]] ?? 'green', said);
		assert.doesNotMatch(red[NAMES[name]], / left /);
		assert.equal(world.open.size, 0);
	});

test('the name of the registry must have crossed in the case itself', async () => {
	for (const [index, name] of [
		[1, 'relay'],
		[3, 'socks']
	]) {
		const lies = {
			pull: (sound, end, proxy, options, world) => (
				++world.pulls === index && world.tls.serverNames.pop(),
				sound()
			)
		};
		const { red } = await cases({
			lies: { ...lies, delay: (sound, ms, world) => ((world.pulls ??= 0), sound()) }
		});
		assert.ok(red[NAMES[name]], `${name}: an earlier hello is no proof`);
	}
});

test('a daemon without a receipt is stopped and tells what it said', async () => {
	const { red, world } = await cases({ lies: { receipt: () => null }, only: 'inference' });
	assert.deepEqual(
		Object.values(red),
		Array(2).fill('no receipt from the real daemon: daemon said host said')
	);
	assert.equal(world.runs.length, 2);
	assert.equal(world.open.size, 0, 'no server is left listening');
});

test('a daemon that touches the port of the user, or stays, is red', async () => {
	const touched = await cases({ ports: () => '11434' });
	for (const name of Object.values(NAMES).filter((name) => name !== NAMES.bytes))
		assert.match(touched.red[name], /no owned process touched port 11434/);
	const stays = await cases({ lies: { stop: () => {} } });
	assert.match(stays.red[NAMES.pull], /nothing of the daemon is left running/);
});

test('a process list that cannot be read is no proof that nothing runs', async () => {
	const { red } = await cases({ lies: { processes: (_, done) => ({ ...done, status: 1 }) } });
	assert.match(red[NAMES.pull], /^why/);
});

test('a layer the daemon kept, or lost, is red', async () => {
	const { default: fs } = await import('node:fs');
	const kept = await cases({
		lies: onHosted(1, (_, { blob }) => {
			fs.mkdirSync(path.dirname(blob), { recursive: true });
			fs.writeFileSync(blob, 'x');
		})
	});
	assert.match(kept.red[NAMES.digest], /removed the bad layer/);
	const lost = await cases({ lies: onHosted(3, (_, { blob }) => fs.rmSync(blob)) });
	assert.match(lost.red[NAMES.digest], /the layer is stored/);
});

test('the quit case waits for the bytes, then sees both processes', async () => {
	let clock = 0;
	const now = () => clock;
	const late = {
		requests: (sound, rows, world) =>
			world.registries.at(-1).mode === 'stall' ? ((world.late = rows.splice(3)), rows) : sound()
	};
	const never = await cases({ lies: { ...late, delay: (_, ms) => (clock += ms) }, now });
	assert.match(never.red[NAMES.quit], /never reached the storage URL/);
	assert.equal(never.world.delays.filter((ms) => ms === 100).length, 120000 / 100);
	const arrives = {
		...late,
		delay: (_, ms, world) => ms === 100 && world.registries.at(-1).requests.push(...world.late)
	};
	assert.deepEqual((await cases({ lies: arrives })).red, {});
	const alone = await cases({ lies: onHosted(4, () => {}), only: NAMES.quit });
	assert.deepEqual(alone.red, {});
	const lonely = {
		hosted: (_, end, { mode }, world) => mode === 'stall' && (world.running = [120])
	};
	assert.match((await cases({ lies: lonely })).red[NAMES.quit], /the daemon and its pull run: 120/);
	const pair = { hosted: (_, end, { mode }, world) => mode === 'stall' && world.running.shift() };
	assert.deepEqual((await cases({ lies: pair })).red, {}, 'the daemon and its pull are two');
	const none = { hosted: (_, end, { mode }, world) => mode === 'stall' && (world.running = []) };
	assert.match((await cases({ lies: none })).red[NAMES.quit], /the daemon and its pull run: $/m);
});

test('a command line that starts a daemon of its own after the quit is red', async () => {
	const { red } = await cases({
		lies: { delay: (_, ms, world) => ms === 3000 && (world.running = [900]) }
	});
	assert.match(red[NAMES.quit], /started no daemon of its own/);
});

test('the receipt of a stopped run is no receipt for the next', async () => {
	const { default: fs } = await import('node:fs');
	const { world } = await cases({ only: 'inference' });
	assert.equal(fs.existsSync(world.runs[0].receiptPath), false);
	assert.ok(fs.existsSync(world.runs[0].options.environment.USERPROFILE));
	const cleaned = await cases({
		lies: {
			stop(sound, own) {
				fs.rmSync(path.join(own.profile.work, 'receipt.json'), { force: true });
				return sound();
			}
		}
	});
	assert.deepEqual(cleaned.red, {}, 'a launcher may remove its own receipt');
});

test('the evidence is one short line', () => {
	const { lastLine } = daemon();
	assert.equal(lastLine('a\r\nb\n'), 'b');
	assert.equal(lastLine(`a\n${'x'.repeat(300)}`), 'x'.repeat(200));
});
