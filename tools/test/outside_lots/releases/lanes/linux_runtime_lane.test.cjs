// tools/test/outside_lots/releases/lanes/linux_runtime_lane.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Linux Runtime Lane Test
 * DESCRIPTION:
 * The runtime of the Linux driver is proved in both Lua, part by part. This holds each
 * part that is started, the words that give it credit, and that nothing is started
 * without both Lua; another system never earns any credit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { test } = require('node:test');
const { linux } = require('../../support/native_run_world.cjs');
const { HANG_BOUND_MS } = require('../../../lib/hang-bound.cjs');
const { DRIVER, LUA_PATH, inFolder, lane, tool } = require('../../support/started_lanes.cjs');

const HARDWARE = path.join(DRIVER, 'tests/hardware');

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

test('another system starts nothing and says which lane proves it', () => {
	const none = () => assert.fail('nothing is started');
	for (const [name, line] of [
		[
			'run-linux-runtime-native.cjs',
			'[DEFERRED] Native Linux runtime prerequisites require Linux; mandatory Linux CI owns this proof.'
		],
		[
			'run-linux-portable-network-native.cjs',
			'[DEFERRED] Portable Linux network runtime requires the mandatory native Linux lane.'
		],
		[
			'run-linux-http-stream-receipts.cjs',
			'[DEFERRED] Native libuv/curl streaming receipts require Linux; mandatory CI runs the loopback fixture.'
		],
		[
			'run-linux-network-runtime.cjs',
			'[DEFERRED] Actual Linux network runtime admission requires its Linux lane.'
		]
	]) {
		const { status, said } = lane(name, none, { platform: 'darwin' });
		assert.deepEqual([status, said], [0, [line]]);
	}
});

test('the Linux runtime is proved in both Lua, each part once', () => {
	const name = 'run-linux-runtime-native.cjs';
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
	const name = 'run-linux-runtime-native.cjs';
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
		[owned, ({ stdout }) => ({ stdout: `${stdout}SKIP`, stderr: '' })],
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
	const name = 'run-linux-runtime-native.cjs';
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

test('each part says its own line, and has its own owner, or gives no credit', () => {
	const name = 'run-linux-runtime-native.cjs';
	const without = (match, line) =>
		lane(
			name,
			(phase) => {
				const answer = runtime(phase);
				if (!phase.args.some((word) => word.endsWith(match))) return answer;
				return { ...answer, stdout: answer.stdout.replace(`${line}\n`, '') };
			},
			{ environment: {} }
		).status;
	const install = 'run_ollama_install_files_native.py';
	for (const [part, line] of [
		...PROBES,
		[install, 'Install native filesystem receipts: 11 passed, 0 failed.'],
		[install, REAPED]
	])
		assert.equal(without(part, line), 1, `${part}: ${line}`);
	assert.equal(without(install, 'nothing'), 0);
	const { said, started } = lane(name, runtime, { environment: {} });
	const parts = started.filter(({ command }) => command === 'python3');
	assert.deepEqual(
		said.slice(0, -1),
		parts.map((phase) => runtime(phase).stdout)
	);
	const absent = Object.assign(new Error('absent'), { code: 'ENOENT' });
	const other = lane(
		name,
		(phase) => (phase.command === 'luajit' ? { error: absent } : runtime(phase)),
		{ environment: {} }
	);
	assert.deepEqual(
		[other.status, other.failed],
		[1, ['[FAIL] Native Linux runtime prerequisites: Both Linux LuaJIT and Lua 5.4 are required.']]
	);
});

linux('each lane is a command that fails where its programs are not', () =>
	inFolder((folder) => {
		const env = { ...process.env, PATH: '/nowhere', TMPDIR: folder };
		for (const [name, words] of [
			['run-linux-runtime-native.cjs', /Native Linux runtime prerequisites/],
			['run-linux-http-stream-receipts.cjs', /Native Linux HTTP receipts could not run/],
			['run-linux-network-runtime.cjs', /completed execution receipt refused/],
			['run-linux-portable-network-native.cjs', /lacks completed owned receipts/]
		]) {
			const { status, stderr } = spawnSync(process.execPath, [tool(name)], {
				encoding: 'utf8',
				env
			});
			assert.notEqual(status, 0, name);
			assert.match(stderr, words, name);
		}
	})
);
