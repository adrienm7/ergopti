// tools/test/outside_lots/releases/lanes/linux_native_lanes.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Linux Lanes Test
 * DESCRIPTION:
 * The lanes that start the real driver parts of Linux (processes, network, HTTP
 * streams, digest) each decide from what their programs print. This holds those
 * decisions: what is started and how, the exact words that give credit, what a
 * refusal tells and keeps, and that another system never earns it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, sha256 } = require('../../support/native_run_world.cjs');
const { HANG_BOUND_MS } = require('../../../lib/hang-bound.cjs');

const DRIVER = path.join(ROOT, 'apps/ergoptia/src/linux');
const HARDWARE = path.join(DRIVER, 'tests/hardware');
const LUA_PATH = './?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;;';
const tool = (name) => require.resolve(`../../../${name}.cjs`);
const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

/** Calls a lane with doubles for its programs and its two outputs. */
function lane(name, answer, options = {}) {
	const world = { started: [], said: [], failed: [] };
	const status = require(tool(name)).run({
		platform: 'linux',
		spawn(command, args, given) {
			const phase = { command, args, options: given };
			world.started.push(phase);
			return answer(phase, world.started.length - 1);
		},
		log: (line) => world.said.push(line),
		error: (line) => world.failed.push(line),
		...options
	});
	return { status, ...world };
}

/** A case with these variables of the environment, given back after it. */
function withEnvironment(values, act) {
	const before = { ...process.env };
	for (const [name, value] of Object.entries(values))
		if (value === undefined) delete process.env[name];
		else process.env[name] = value;
	try {
		return act();
	} finally {
		for (const name of Object.keys(process.env)) if (!(name in before)) delete process.env[name];
		Object.assign(process.env, before);
	}
}

/** A case with a temporary folder, removed after it. */
function inFolder(act) {
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-lanes-'));
	try {
		return act(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

test('another system starts nothing and says which lane proves it', () => {
	const none = () => assert.fail('nothing is started');
	for (const [name, line] of [
		[
			'run-linux-runtime-native',
			'[DEFERRED] Native Linux runtime prerequisites require Linux; mandatory Linux CI owns this proof.'
		],
		[
			'run-linux-portable-network-native',
			'[DEFERRED] Portable Linux network runtime requires the mandatory native Linux lane.'
		],
		[
			'run-linux-http-stream-receipts',
			'[DEFERRED] Native libuv/curl streaming receipts require Linux; mandatory CI runs the loopback fixture.'
		],
		[
			'run-linux-network-runtime',
			'[DEFERRED] Actual Linux network runtime admission requires its Linux lane.'
		]
	]) {
		const { status, said } = lane(name, none, { platform: 'darwin' });
		assert.deepEqual([status, said], [0, [line]]);
	}
});

test('the HTTP streams are proved by two programs, both started', () => {
	const name = 'run-linux-http-stream-receipts';
	const good = withEnvironment({ ERGOPTI_NATIVE_LUA_CPATH: '/own/?.so', KEPT: 'yes' }, () =>
		lane(name, () => ({ status: 0 }))
	);
	assert.equal(good.status, 0);
	assert.deepEqual(good.said, [
		'[OK] Actual libuv/curl HTTP receipts and native owner settlement passed.'
	]);
	assert.deepEqual(
		good.started.map(({ command, args }) => [command, args]),
		[
			['luajit', ['tests/hardware/run_http_stream_receipts.lua']],
			['luajit', ['tests/hardware/core/run_local_api_auth.lua']]
		]
	);
	for (const { options } of good.started) {
		const { env, ...owned } = options;
		assert.deepEqual(owned, { cwd: DRIVER, stdio: 'inherit', timeout: 180000 });
		assert.deepEqual([env.LUA_PATH, env.LUA_CPATH, env.KEPT], [LUA_PATH, '/own/?.so', 'yes']);
	}
	const plain = withEnvironment({ ERGOPTI_NATIVE_LUA_CPATH: undefined, LUA_CPATH: '/mine' }, () =>
		lane(name, () => ({ status: 0 }))
	);
	assert.equal(plain.started[0].options.env.LUA_CPATH, '/mine');
	for (const [answers, status, failed] of [
		[[{ status: 3 }, { status: 0 }], 3, []],
		[[{ status: 0 }, { status: 4 }], 4, []],
		[[{ status: 3 }, { status: 4 }], 3, []],
		[[{ status: null }, { status: 0 }], 1, []],
		[
			[{ error: new Error('absent') }, { status: 5 }],
			1,
			['[FAIL] Native Linux HTTP receipts could not run: absent']
		]
	]) {
		const told = lane(name, (_phase, index) => answers[index]);
		assert.deepEqual([told.status, told.said, told.failed], [status, [], failed]);
		assert.equal(told.started.length, 2);
	}
});

const PORTABLE = [
	'PASS actual staged AppDir network runtime: 7 native groups; real AppImage/Flatpak delivery unqualified.',
	'Actual PPID census controls: 2 passed; 0 skipped; native-7 credit unchanged.'
];

test('the portable network runtime is proved by both its lines, once', () => {
	const name = 'run-linux-portable-network-native';
	const written = [];
	const outputs = {
		write: (text) => written.push(['out', text]),
		writeError: (text) => written.push(['error', text])
	};
	const good = `first\n${PORTABLE.join('\r\n')}\n`;
	const told = lane(name, () => ({ status: 0, stdout: good, stderr: 'why' }), outputs);
	assert.deepEqual([told.status, told.said, told.failed], [0, [], []]);
	assert.deepEqual(written, [
		['out', good],
		['error', 'why']
	]);
	const [{ command, args, options }] = told.started;
	assert.deepEqual(
		[command, args],
		[process.execPath, [tool('test-linux-portable-network-runtime'), '--native']]
	);
	assert.deepEqual(options, {
		cwd: ROOT,
		env: process.env,
		encoding: 'utf8',
		maxBuffer: 8 * 1024 * 1024
	});
	written.length = 0;
	for (const [answer, status] of [
		[{ status: 0 }, 1],
		[{ status: 0, stdout: PORTABLE[0] }, 1],
		[{ status: 0, stdout: PORTABLE[1] }, 1],
		[{ status: 0, stdout: `${good}${PORTABLE[0]}\n` }, 1],
		[{ status: 0, stdout: good.replace('PASS', 'a PASS') }, 1],
		[{ status: 0, stdout: `${good}[SKIP] one\n` }, 1],
		[{ status: 0, stdout: `${good} \tSKIP one\n` }, 1],
		[{ status: 0, stdout: good, error: new Error('late') }, 1],
		[{ status: 7, stdout: good }, 7],
		[{ status: -1, stdout: good }, 1],
		[{ status: null, stdout: good }, 1]
	]) {
		const { status: got, failed } = lane(name, () => answer, outputs);
		assert.equal(got, status, JSON.stringify(answer));
		assert.deepEqual(failed, [
			'[FAIL] Native portable network qualification lacks completed owned receipts.'
		]);
	}
	assert.ok(
		written.every(([, text]) => text),
		'an empty output is not written'
	);
	for (const line of ['a SKIP', 'SKIPPED'])
		assert.equal(lane(name, () => ({ status: 0, stdout: `${good}${line}\n` }), outputs).status, 0);
});

const FACTORY = 'PASS network runtime factory controls: 4 passed; 0 skipped\n';
const NETWORK = [
	'PASS actual LuaJIT refuses missing luv from an unrelated installed CWD',
	'PASS actual installed GLib with dummy resolver refuses native package admission',
	'PASS actual missing compiled schema refuses helper and installer before resolver construction',
	'PASS actual installed runtime locates native and shared sources independently of CWD',
	'Linux network runtime: 4 passed; 0 skipped. Actual native probes require --native.',
	''
].join('\n');

test('the network runtime is proved in its model and for real', () => {
	const name = 'run-linux-network-runtime';
	const bytes = [FACTORY, NETWORK].map(Buffer.from);
	const answer = (_phase, index) => ({ status: 0, signal: null, stdout: bytes[index] });
	const good = withEnvironment({ ERGOPTI_NATIVE_LUA_CPATH: '/own/?.so' }, () => lane(name, answer));
	assert.deepEqual([good.status, good.failed], [0, []]);
	assert.deepEqual(good.said, [
		'[OK] Linux network runtime factory-model: 4 model groups passed; 0 skipped.',
		'[OK] Linux network runtime actual-native: 4 actual native groups passed; 0 skipped.'
	]);
	const [model, real] = good.started;
	assert.deepEqual([model.command, real.command], ['luajit', process.execPath]);
	assert.deepEqual(model.args, [
		path.join(ROOT, 'tools/test/fixtures/linux-network-runtime-factory.lua'),
		DRIVER
	]);
	assert.deepEqual(real.args, [tool('test-linux-network-runtime'), '--native']);
	const { env, ...bounds } = model.options;
	assert.equal(env.LUA_CPATH, '/own/?.so');
	assert.deepEqual(bounds, { cwd: ROOT, maxBuffer: 65536, timeout: HANG_BOUND_MS });
	assert.ok(!('timeout' in real.options), 'the owner of real programs is not killed');
	const own = withEnvironment({ ERGOPTI_NATIVE_LUA_CPATH: '', LUA_CPATH: '/mine' }, () =>
		lane(name, answer)
	);
	assert.equal(own.started[0].options.env.LUA_CPATH, '/mine');
});

linux('a network runtime that refuses keeps its output, privately', () => {
	const name = 'run-linux-network-runtime';
	const failure = Object.assign(new Error('no such program'), { code: 'ENOENT' });
	inFolder((evidenceRoot) => {
		const mask = process.umask(0o277);
		let told;
		try {
			told = lane(
				name,
				(_phase, index) =>
					index
						? { status: 0, signal: null, stdout: Buffer.from('private'), stderr: null, pid: 5 }
						: { status: null, signal: null, error: failure },
				{ evidenceRoot }
			);
		} finally {
			process.umask(mask);
		}
		assert.deepEqual([told.status, told.said, told.failed.length], [1, [], 2]);
		const folders = told.failed.map((line, index) => {
			const match =
				/^\[FAIL\] Linux network runtime ([\w-]+): completed execution receipt refused; status=(\w+) evidence="(.+)"$/.exec(
					line
				);
			assert.deepEqual(
				match.slice(1, 3),
				[
					['factory-model', 'null'],
					['actual-native', '0']
				][index]
			);
			assert.equal(path.dirname(match[3]), evidenceRoot);
			assert.equal(fs.statSync(match[3]).mode & 0o777, 0o700);
			return match[3];
		});
		const kept = folders.map((folder) => fs.readdirSync(folder));
		assert.deepEqual(kept, [['result.json'], ['result.json', 'stdout.bin']]);
		folders.forEach((folder, index) =>
			kept[index].forEach((file) =>
				assert.equal(fs.statSync(path.join(folder, file)).mode & 0o777, 0o600)
			)
		);
		const [model, real] = folders.map((folder) =>
			fs.readFileSync(path.join(folder, 'result.json'), 'utf8')
		);
		const { stack, ...error } = JSON.parse(model).error;
		assert.match(stack, /no such program/);
		assert.deepEqual(error, { name: 'Error', message: 'no such program', code: 'ENOENT' });
		assert.deepEqual(JSON.parse(model).stdout, { kind: 'undefined' });
		assert.equal(
			real,
			`${JSON.stringify(
				{
					phase: 'actual-native',
					command: process.execPath,
					args: told.started[1].args,
					cwd: ROOT,
					pid: 5,
					status: 0,
					signal: null,
					error: null,
					stdout: { kind: 'buffer', bytes: 7, sha256: sha256('private') },
					stderr: { kind: 'null' }
				},
				null,
				2
			)}\n`
		);
		assert.equal(fs.readFileSync(path.join(folders[1], 'stdout.bin'), 'utf8'), 'private');
		const good = [FACTORY, NETWORK].map(Buffer.from);
		for (const odd of [
			{ status: 1 },
			{ signal: 'SIGKILL' },
			{ error: failure },
			{ stdout: Buffer.from(`${FACTORY}more`) }
		]) {
			const answer = (_phase, index) => ({
				status: 0,
				signal: null,
				stdout: good[index],
				...(index === 0 && odd)
			});
			const { status, said } = lane(name, answer, { evidenceRoot });
			assert.equal(status, 1);
			assert.deepEqual(said, [
				'[OK] Linux network runtime actual-native: 4 actual native groups passed; 0 skipped.'
			]);
		}
		assert.throws(() => lane(name, () => ({ status: 0, stdout: 'text' }), { evidenceRoot }), {
			name: 'TypeError',
			message: 'Native stream capture must be a Buffer, null or undefined.'
		});
	});
});

linux('the count of the network runtime is read from its one line', () =>
	inFolder((folder) => {
		const TOOL = tool('linux-network-runtime-evidence');
		const { readActualNativeCount } = require(TOOL);
		const line =
			'[OK] Linux network runtime actual-native: 4 actual native groups passed; 0 skipped.';
		const refusal = { message: 'Native network runtime receipt refused.' };
		assert.equal(readActualNativeCount(`first\n${line}\n`), 4);
		assert.equal(readActualNativeCount(`${line}\n`.padEnd(65536)), 4);
		for (const text of [
			7,
			'',
			`${line}\n${line}`,
			`${line}!`,
			`${line}\n[DEFERRED] later`,
			`${line}\n`.padEnd(65537)
		])
			assert.throws(() => readActualNativeCount(text), refusal);
		const log = path.join(folder, 'log');
		fs.writeFileSync(log, `${line}\n`);
		const command = (...words) => {
			const { status, stdout, stderr } = childProcess.spawnSync(
				process.execPath,
				[TOOL, ...words],
				{
					encoding: 'utf8'
				}
			);
			return [status, stdout, stderr];
		};
		assert.deepEqual(command(log), [0, '4\n', '']);
		for (const words of [[], [log, 'more'], [folder]])
			assert.deepEqual(command(...words), [1, '', `${refusal.message}\n`]);
	})
);

const PROBES = [
	['run_owned_process_native.lua', 'Actual owned processes: 10 passed, 0 failed'],
	['run_finite_process_port_native.lua', 'Finite shared process native: 4 passed, 0 failed.'],
	['run_service_process_port_native.lua', 'Service shared process native: 4 passed, 0 failed.'],
	['run_service_running_native.lua', 'Actual service running controls: 2 passed, 0 failed.']
];
const REAPED = 'Native subreaper: 1 adopted descendants physically reaped';
const POST = [4, 5].map(
	(count) => `Actual owned POST: ${count} passed, 0 failed; exact native cleanup complete.`
);
/** What each program of the runtime lane prints when it passed. */
function runtime({ command, args }) {
	if (command !== 'python3') {
		if (args[0] !== '-e') return { status: 0, stdout: 'Lua 5.1' };
		return { status: 0, stdout: `Linux native ABI ready: ${command}\n` };
	}
	const script = path.basename(args[0]);
	const lines = {
		'run_native_subreaper.py': () => [PROBES.find(([probe]) => args[2].endsWith(probe))[1], REAPED],
		'run_ollama_install_files_native.py': () => [
			'Install native filesystem receipts: 11 passed, 0 failed.',
			REAPED
		],
		'run_http_owned_post_native.py': () => [
			...POST,
			REAPED,
			REAPED,
			'Actual owned POST paired receipts: 9 passed, 0 failed.'
		],
		'run_native_subreaper_teardown.py': () => [
			'Native wrapper failure teardown: 2 passed, 0 failed'
		]
	}[script]();
	return { status: 0, stdout: `${lines.join('\n')}\n`, stderr: '' };
}

test('the Linux runtime is proved in both Lua, each part once', () => {
	const name = 'run-linux-runtime-native';
	const environment = { LUA_PATH: '/more/?.lua', KEPT: 'yes' };
	const { status, started, said, failed } = lane(name, runtime, { environment });
	assert.deepEqual([status, failed], [0, []]);
	assert.equal(
		said.at(-1),
		'PASS native Linux runtime prerequisites: 82 checks (64 original, 18 owned POST)'
	);
	const lua = (abi) =>
		started.find(({ command, args }) => command === abi && args[0] === '-e').args[1];
	const same = (version, witness, more = '') =>
		`assert(_VERSION == "${version}"); ${more}assert(require("luv").os_uname().sysname == "Linux"); io.write("Linux native ABI ready: ${witness}\\n")`;
	assert.equal(
		lua('luajit'),
		same(
			'Lua 5.1',
			'luajit',
			'assert(type(jit) == "table" and type(jit.version) == "string" and jit.version:match("^LuaJIT %d") and jit.os == "Linux"); '
		)
	);
	assert.equal(lua('lua5.4'), same('Lua 5.4', 'lua5.4'));
	const at = (file) => path.join(HARDWARE, file);
	assert.deepEqual(
		started.filter(({ command }) => command === 'python3').map(({ args }) => args),
		[
			...['luajit', 'lua5.4'].flatMap((abi) => [
				...PROBES.map(([probe]) => [at('core/run_native_subreaper.py'), abi, at(probe)]),
				[at('ai/run_ollama_install_files_native.py'), DRIVER, '--lua', abi],
				[
					...[at('run_http_owned_post_native.py'), DRIVER, '--shared-lua'],
					...[path.join(DRIVER, '../common'), '--lua', abi]
				]
			]),
			[at('core/run_native_subreaper_teardown.py')]
		]
	);
	for (const { command, options, args } of started) {
		assert.equal(options.cwd, DRIVER);
		assert.deepEqual(options.env, { KEPT: 'yes', LUA_PATH: `${LUA_PATH}/more/?.lua` });
		assert.equal(options.timeout, command === 'python3' ? 120000 : HANG_BOUND_MS);
		if (command === 'python3') assert.equal(options.maxBuffer, 16 * 1024 * 1024);
		if (command === 'python3' || args[0] === '-e') assert.equal(options.encoding, 'utf8');
	}
	const own = lane(
		name,
		(phase) => runtime({ ...phase, command: phase.command === 'py' ? 'python3' : phase.command }),
		{
			environment: { PYTHON: 'py' }
		}
	);
	assert.equal(own.status, 0);
	assert.ok(own.started.some(({ command }) => command === 'py'));
	assert.equal(own.started[0].options.env.LUA_PATH, LUA_PATH);
});

test('a part of the runtime that does not say it passed is a failure', () => {
	const name = 'run-linux-runtime-native';
	/** The lane with the answer of the matching programs changed. */
	const changed = (match, change) =>
		lane(
			name,
			(phase) => {
				const answer = runtime(phase);
				return match(phase) ? { ...answer, ...change(answer) } : answer;
			},
			{ environment: {} }
		);
	const script =
		(file) =>
		({ args }) =>
			args.some((word) => word.endsWith(file));
	const add =
		(line) =>
		({ stdout }) => ({ stdout: `${stdout}${line}\n` });
	const drop =
		(line) =>
		({ stdout }) => ({ stdout: stdout.replace(`${line}\n`, '') });
	const [owned, ownedLine] = PROBES[0];
	const post = 'run_http_owned_post_native.py';
	for (const [file, change] of [
		[owned, drop(ownedLine)],
		[owned, add(ownedLine)],
		[owned, add('1 SKIP')],
		[owned, add('one skipped')],
		[owned, () => ({ stderr: 'SKIPPED one' })],
		[owned, drop(REAPED)],
		[owned, add(REAPED)],
		[owned, ({ stdout }) => ({ stdout: stdout.replace('adopted', 'other') })],
		[post, drop(POST[0])],
		[post, drop(POST[1])],
		[post, add(POST[0])],
		[post, drop(REAPED)],
		['run_native_subreaper_teardown.py', () => ({ stdout: '' })]
	]) {
		const told = changed(script(file), change);
		assert.equal(told.status, 1, file);
		assert.ok(
			told.failed.some((line) =>
				/^\[FAIL\] Native prerequisite \S+: exit 0; incomplete receipt$/.test(line)
			)
		);
		assert.ok(!told.said.some((line) => /^PASS native/.test(line)));
		assert.equal(told.started.filter(({ command }) => command === 'python3').length, 13);
	}
	// A word that only holds « skip » is none, and a teardown reaps nothing.
	assert.equal(changed(script(owned), add('skipper')).status, 0);
	assert.equal(
		changed(script(owned), ({ stdout }) => ({ stdout: stdout.replaceAll('\n', '\r\n') })).status,
		0
	);
	const died = changed(script(owned), () => ({ status: 7 }));
	assert.equal(died.status, 7);
	assert.deepEqual(
		died.failed,
		Array(2).fill('[FAIL] Native prerequisite run_native_subreaper.py: exit 7; incomplete receipt')
	);
	const late = changed(script(owned), () => ({
		status: null,
		error: new Error('too late'),
		stderr: 'why'
	}));
	assert.equal(late.status, 1);
	assert.deepEqual(late.failed.slice(0, 2), [
		'why',
		'[FAIL] Native prerequisite run_native_subreaper.py: too late'
	]);
	assert.equal(changed(script(owned), () => ({ status: -1 })).status, 1);
	let first = true;
	const twice = changed(script(owned), () => ({ status: first ? ((first = false), 3) : 4 }));
	assert.equal(twice.status, 3, 'the first failure is the one told');
	const silent = changed(script(owned), () => ({ stdout: undefined, stderr: undefined }));
	assert.equal(silent.status, 1);
	assert.ok(silent.said.every((line) => typeof line === 'string'));
});

test('without both Lua and their event loop nothing else is started', () => {
	const name = 'run-linux-runtime-native';
	const without = (answer) => {
		const told = lane(name, (phase) => answer(phase) ?? runtime(phase), { environment: {} });
		assert.ok(told.started.every(({ command }) => command !== 'python3'));
		assert.deepEqual(told.said, []);
		return [told.status, told.failed];
	};
	const admission = (abi, change) =>
		without(({ command, args }) => (command === abi && args[0] === '-e' ? change : undefined));
	const lines = (abi, why) => [`[FAIL] Required actual ${abi}/luv admission: ${why}`];
	assert.deepEqual(admission('luajit', { status: 4, stdout: '', stderr: 'no luv' }), [
		4,
		lines('luajit', 'no luv')
	]);
	assert.deepEqual(admission('lua5.4', { status: 0, stdout: 'x', stderr: '' }), [
		1,
		lines('lua5.4', 'exit 0')
	]);
	assert.deepEqual(admission('lua5.4', { status: null, error: new Error('late') }), [
		1,
		lines('lua5.4', 'late')
	]);
	assert.deepEqual(admission('lua5.4', { status: -1 }), [1, lines('lua5.4', 'exit -1')]);
	const [status, [line, ...more]] = without(({ command }) =>
		command === 'luajit' ? { status: 1, error: new Error('absent') } : undefined
	);
	assert.deepEqual([status, more], [1, []]);
	assert.match(line, /^\[FAIL\] Native Linux runtime prerequisites: /);
});
