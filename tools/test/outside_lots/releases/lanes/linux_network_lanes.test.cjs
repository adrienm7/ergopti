// tools/test/outside_lots/releases/lanes/linux_network_lanes.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Linux Network Lanes Test
 * DESCRIPTION:
 * The lanes that start the HTTP streams and the network runtimes of Linux decide from
 * what their programs print. This holds what is started and how, the exact words that
 * give credit, and what a refusal tells and keeps.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, linux, repo, sha256 } = require('../../support/native_run_world.cjs');
const { HANG_BOUND_MS } = require('../../../lib/hang-bound.cjs');
const { DRIVER, LUA_PATH, inFolder, lane, tool } = require('../../support/started_lanes.cjs');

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

const PORTABLE = [
	'PASS actual staged AppDir network runtime: 7 native groups; real AppImage/Flatpak delivery unqualified.',
	'Actual PPID census controls: 2 passed; 0 skipped; native-7 credit unchanged.'
];

const FACTORY = 'PASS network runtime factory controls: 4 passed; 0 skipped\n';

const NETWORK = [
	'PASS actual LuaJIT refuses missing luv from an unrelated installed CWD',
	'PASS actual installed GLib with dummy resolver refuses native package admission',
	'PASS actual missing compiled schema refuses helper and installer before resolver construction',
	'PASS actual installed runtime locates native and shared sources independently of CWD',
	'Linux network runtime: 4 passed; 0 skipped. Actual native probes require --native.',
	''
].join('\n');

/** Both refusals are written down whole, for us alone. */
function keepsTheRefusal(folders, told) {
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
}

test('the HTTP streams are proved by two programs, both started', () => {
	const name = 'run-linux-http-stream-receipts.cjs';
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
		[[{ status: 0 }, { status: 1 }], 1, []],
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

test('the portable network runtime is proved by both its lines, once', () => {
	const name = 'run-linux-portable-network-native.cjs';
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
		[process.execPath, [tool('test-linux-portable-network-runtime.cjs'), '--native']]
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

test('the network runtime is proved in its model and for real', () => {
	const name = 'run-linux-network-runtime.cjs';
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
		path.join(ROOT, repo('{tools.test}/fixtures/linux-network-runtime-factory.lua')),
		DRIVER
	]);
	assert.deepEqual(real.args, [tool('test-linux-network-runtime.cjs'), '--native']);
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
	const name = 'run-linux-network-runtime.cjs';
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
		keepsTheRefusal(folders, told);
	});
});

linux('what is kept of a refusal is new, and open to nobody else for an instant', () => {
	const name = 'run-linux-network-runtime.cjs';
	const refused = () => ({ status: 1, signal: null, stdout: Buffer.from('private'), stderr: null });
	inFolder((evidenceRoot) => {
		const { chmodSync, mkdtempSync } = fs;
		const seen = [];
		const mask = process.umask(0);
		fs.chmodSync = (place, mode) => {
			seen.push([path.basename(place), fs.statSync(place).mode & 0o777]);
			return chmodSync(place, mode);
		};
		try {
			lane(name, refused, { evidenceRoot });
		} finally {
			process.umask(mask);
			fs.chmodSync = chmodSync;
		}
		const files = seen.filter(([file]) => /^(result\.json|stdout\.bin)$/.test(file));
		assert.equal(files.length, 4);
		assert.ok(files.every(([, mode]) => mode === 0o600));
		fs.mkdtempSync = (...given) => {
			const folder = mkdtempSync(...given);
			fs.writeFileSync(path.join(folder, 'result.json'), 'planted');
			return folder;
		};
		try {
			assert.throws(() => lane(name, refused, { evidenceRoot }), { code: 'EEXIST' });
		} finally {
			fs.mkdtempSync = mkdtempSync;
		}
	});
});

linux('one part that refuses does not hide the other', () => {
	const name = 'run-linux-network-runtime.cjs';
	const failure = Object.assign(new Error('no such program'), { code: 'ENOENT' });
	inFolder((evidenceRoot) => {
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
		const TOOL = tool('linux-network-runtime-evidence.cjs');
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

test('what the portable lane says reaches the two outputs of the runner', () => {
	const kept = [];
	const outputs = [process.stdout, process.stderr];
	const own = outputs.map((output) => output.write);
	const run = (stdout, stderr) => {
		kept.length = 0;
		outputs.forEach((output, index) => {
			output.write = (text) => kept.push([index, text]);
		});
		try {
			lane('run-linux-portable-network-native.cjs', () => ({ status: 0, stdout, stderr }));
		} finally {
			outputs.forEach((output, index) => (output.write = own[index]));
		}
		return [...kept];
	};
	assert.deepEqual(run('told', 'why'), [
		[0, 'told'],
		[1, 'why']
	]);
	assert.deepEqual(run('', ''), []);
	assert.deepEqual(run(undefined, undefined), []);
});
