// tools/test/ci_readers/stress_conditions.test.cjs

/**
 * ==============================================================================
 * MODULE: Stress Conditions Tests
 * DESCRIPTION:
 * lib/stress-conditions.cjs gives a stress round its host: the loads it starts are real and
 * end with it, and its environment and its command prefix are those of every condition.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const LIB = require.resolve('../lib/stress-conditions.cjs');
const NODE = process.execPath;

/**
 * Loads the module with the programs it starts recorded instead.
 * @param {(command: string, args: string[]) => object} [answer] What a program that is waited for gives.
 */
function load(answer = () => ({ status: 0, stdout: '' })) {
	const kept = [childProcess.spawn, childProcess.spawnSync];
	const started = [];
	const asked = [];
	childProcess.spawn = (command, args, options) => {
		const child = {
			command,
			args,
			options,
			killed: null,
			kill: (signal) => (child.killed = signal)
		};
		started.push(child);
		return child;
	};
	childProcess.spawnSync = (command, args) => {
		asked.push([command, ...args]);
		return answer(command, args);
	};
	delete require.cache[LIB];
	try {
		return { ...require(LIB), started, asked };
	} finally {
		[childProcess.spawn, childProcess.spawnSync] = kept;
		delete require.cache[LIB];
	}
}
/** Runs a call as if on another system. */
function on(platform, call) {
	const real = Object.getOwnPropertyDescriptor(process, 'platform');
	Object.defineProperty(process, 'platform', { value: platform });
	try {
		return call();
	} finally {
		Object.defineProperty(process, 'platform', real);
	}
}
const ALL = [
	'cpu',
	'memory',
	'disk',
	'time-zone-east',
	'time-zone-half-hour',
	'language-turkish',
	'language-c',
	'no-ipv6',
	'no-network',
	'no-runtime-folder'
];

test('the conditions a host can give, and those it cannot', () => {
	const given = (platform, sudo, locales) => {
		const { availableConditions, asked } = load((command) =>
			command === 'sudo' ? { status: sudo } : { status: 0, stdout: locales }
		);
		return { ...on(platform, availableConditions), asked };
	};
	const whole = given('linux', 0, 'C\ntr_TR.utf8\nPOSIX\n');
	assert.deepEqual([whole.can, whole.cannot], [ALL, []]);
	assert.deepEqual(whole.asked, [
		['locale', '-a'],
		...Array(2).fill(['sudo', '--non-interactive', '--preserve-env', 'unshare', '--net', 'true'])
	]);
	assert.deepEqual(given('linux', 0, Buffer.from('TR_tr.UTF-8')).cannot, []);
	for (const locales of ['', 'tr_TR\ntr_TR.iso88599', 'xtr_TR.utf8', 'tr_TR.utf8x'])
		assert.deepEqual(given('linux', 0, locales).cannot, ['language-turkish'], locales);
	assert.deepEqual(given('linux', 1, 'tr_TR.utf8').cannot, ['no-ipv6', 'no-network']);
	const mac = given('darwin', 0, 'tr_TR.UTF-8');
	assert.deepEqual([mac.cannot, mac.asked], [['no-ipv6', 'no-network'], [['locale', '-a']]]);
});

test('a round without a condition is the host as it is', () => {
	const { openConditions, started } = load();
	const round = openConditions([]);
	assert.deepEqual([round.env, round.wrap, started], [{ ...process.env }, [], []]);
	assert.deepEqual(round.with({ A: 'b' }), { env: { ...process.env, A: 'b' }, wrap: [] });
	round.close();
	assert.throws(() => openConditions(['rain']), { message: 'Unknown stress condition rain.' });
});

test('a language, a time zone and a missing folder are in the environment', () => {
	const kept = process.env.XDG_RUNTIME_DIR;
	process.env.XDG_RUNTIME_DIR = '/run/user/1';
	try {
		const environment = (...names) => {
			const round = load().openConditions(names);
			round.close();
			const { TZ, LANG, LC_ALL, LANGUAGE } = round.env;
			return { TZ, LANG, LC_ALL, LANGUAGE, folder: round.env.XDG_RUNTIME_DIR };
		};
		const { TZ, LANG, LC_ALL, LANGUAGE } = process.env;
		const plain = { TZ, LANG, LC_ALL, LANGUAGE, folder: '/run/user/1' };
		assert.deepEqual(environment('time-zone-east'), { ...plain, TZ: 'Pacific/Kiritimati' });
		assert.deepEqual(environment('time-zone-half-hour'), { ...plain, TZ: 'America/St_Johns' });
		assert.deepEqual(environment('language-turkish'), {
			...plain,
			LANG: 'tr_TR.UTF-8',
			LC_ALL: 'tr_TR.UTF-8',
			LANGUAGE: 'tr'
		});
		assert.deepEqual(environment('language-c'), { ...plain, LANG: 'C', LC_ALL: 'C', LANGUAGE: '' });
		assert.deepEqual(environment('no-runtime-folder'), { ...plain, folder: undefined });
		assert.equal('XDG_RUNTIME_DIR' in load().openConditions(['no-runtime-folder']).env, false);
		assert.equal(process.env.XDG_RUNTIME_DIR, '/run/user/1');
	} finally {
		if (kept === undefined) delete process.env.XDG_RUNTIME_DIR;
		else process.env.XDG_RUNTIME_DIR = kept;
	}
});

test(
	'a round without a network runs in a namespace that gives the environment back',
	{ skip: process.platform === 'win32' },
	() => {
		const { openConditions } = load();
		const loopback = 'ip link set lo up';
		const wall = '/proc/sys/net/ipv6/conf/all/disable_ipv6';
		const prefix = (lines) => [
			...['sudo', '--non-interactive', '--preserve-env', 'unshare', '--net'],
			...['/bin/sh', '-c', `${lines}; exec "$@"`, 'sh'],
			...['setpriv', `--reuid=${process.getuid()}`, `--regid=${process.getgid()}`, '--init-groups'],
			...['env', '-i']
		];
		const opened = (names, more = {}) => {
			const round = openConditions(names);
			round.close();
			const { env, wrap } = round.with(more);
			return {
				head: wrap.slice(0, 15),
				given: Object.fromEntries(wrap.slice(15).map((each) => each.split(/=(.*)/s, 2))),
				env
			};
		};
		const none = opened(['no-network', 'time-zone-east'], { EXTRA: 'a=b\nc' });
		assert.deepEqual(none.head, prefix(loopback));
		assert.deepEqual(none.given, {
			...none.env,
			USER: none.given.USER,
			LOGNAME: none.given.LOGNAME
		});
		assert.deepEqual([none.given.TZ, none.given.EXTRA], ['Pacific/Kiritimati', 'a=b\nc']);
		assert.deepEqual(
			opened(['no-ipv6']).head,
			prefix(`${loopback} && [ ! -e ${wall} ] || echo 1 > ${wall}`)
		);
		// Two namespaces would only nest: the first one asked for wins.
		assert.deepEqual(opened(['no-ipv6', 'no-network']).head, opened(['no-ipv6']).head);
		assert.deepEqual(opened(['no-network', 'no-ipv6']).head, prefix(loopback));
		const { username } = os.userInfo();
		const named = opened(['no-network'], { USER: '', LOGNAME: '' }).given;
		assert.deepEqual([named.USER, named.LOGNAME], [username, username]);
		const other = opened(['no-network'], { USER: 'a', LOGNAME: 'b' }).given;
		assert.deepEqual([other.USER, other.LOGNAME], ['a', 'b']);
	}
);

test('the loads of a round are started beside it, and killed with it', () => {
	const { openConditions, started } = load();
	const round = openConditions(['cpu', 'memory', 'disk']);
	const cores = os.availableParallelism() * 2;
	assert.equal(started.length, cores + 2);
	assert.ok(
		started.every(
			({ command, args, options }) =>
				command === NODE && args[0] === '-e' && options.stdio === 'ignore'
		)
	);
	assert.deepEqual(
		started.slice(0, cores).map(({ args }) => args.slice(1)),
		Array(cores).fill(['for (;;) {}'])
	);
	const wanted = started[cores].args[2];
	assert.match(wanted, /^\d+$/);
	assert.ok(
		Math.abs(Number(wanted) - os.freemem() * 0.6) < os.totalmem() * 0.2,
		`${wanted} of ${os.freemem()}`
	);
	const file = started[cores + 1].args[2];
	assert.equal(path.basename(file), 'disk-load');
	const folder = path.dirname(file);
	assert.equal(path.dirname(folder), os.tmpdir());
	assert.ok(fs.statSync(folder).isDirectory());
	fs.writeFileSync(file, 'x');
	assert.ok(started.every(({ killed }) => killed === null));
	round.close();
	assert.ok(started.every(({ killed }) => killed === 'SIGKILL'));
	assert.equal(fs.existsSync(folder), false);
});

/** The code a load runs, played by a small machine of ours for a few turns. */
function play(code, argument, machine) {
	class Stopped extends Error {}
	let turns = 0;
	const stop = () => {
		if (++turns > machine.turns) throw new Stopped();
	};
	const names = { process: { argv: ['node', argument] }, ...machine.names(stop) };
	try {
		new Function(...Object.keys(names), code)(...Object.values(names));
	} catch (error) {
		if (!(error instanceof Stopped)) throw error;
	}
}

test('the memory load fills what it is told, and keeps touching every page', () => {
	const { openConditions, started } = load();
	openConditions(['memory']).close();
	const block = 64 * 1024 * 1024;
	const sizes = [];
	const blocks = [];
	let touch;
	let every;
	play(started[0].args[1], String(block * 2 + 1), {
		turns: 9,
		names: () => ({
			Buffer: {
				alloc: (size, value) => {
					sizes.push([size, value]);
					blocks.push(Buffer.alloc(3 * 4096, value));
					return blocks.at(-1);
				}
			},
			setInterval: (call, period) => ([touch, every] = [call, period])
		})
	});
	assert.deepEqual([sizes, every], [Array(3).fill([block, 1]), 50]);
	touch();
	for (const each of blocks)
		assert.deepEqual([each[0], each[1], each[4096], each[8192], each[8193]], [2, 1, 2, 2, 1]);
});

test('the disk load writes the same sixteen blocks again and again, down to the disk', () => {
	const { openConditions, started } = load();
	openConditions(['disk']).close();
	const block = 4 * 1024 * 1024;
	const calls = [];
	play(started[0].args[1], '/x/disk-load', {
		turns: 34,
		names: (stop) => ({
			require: (name) => {
				assert.equal(name, 'node:fs');
				return {
					openSync: (...args) => (calls.push(['open', ...args]), 9),
					writeSync: (file, bytes, from, size, at) => {
						stop();
						calls.push(['write', file, bytes.length, bytes[0], from, size, at]);
					},
					fsyncSync: (file) => calls.push(['sync', file])
				};
			}
		})
	});
	assert.deepEqual(calls[0], ['open', '/x/disk-load', 'w']);
	const writes = calls.filter(([what]) => what === 'write');
	assert.deepEqual(
		writes,
		Array.from({ length: 34 }, (_, at) => ['write', 9, block, 7, 0, block, (at % 16) * block])
	);
	assert.deepEqual(calls[2], ['sync', 9]);
	assert.equal(calls.filter(([what]) => what === 'sync').length, 34);
});
