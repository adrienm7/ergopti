// tools/test/lib/stress-conditions.cjs

/**
 * ==============================================================================
 * MODULE: Stress Conditions
 * DESCRIPTION:
 * The host conditions a stress round runs a suite under: a busy processor, a
 * full memory, a slow disk, another time zone or language, no IPv6, no network,
 * no session runtime folder. Each one is a wrapper around the suite's command
 * or a process beside it, undone when the round ends.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');

const NODE = process.execPath;
// Busy processes for each core: the scheduler then gives a test a third of one.
const BUSY_PER_CORE = 2;
// The share of the free memory the pressure process keeps touching.
const MEMORY_SHARE = 0.6;
const MEMORY_BLOCK = 64 * 1024 * 1024;
const DISK_BLOCK = 4 * 1024 * 1024;

const BUSY = 'for (;;) {}';
const MEMORY = `const blocks = []; const wanted = Number(process.argv[1]);
while (blocks.length * ${MEMORY_BLOCK} < wanted) blocks.push(Buffer.alloc(${MEMORY_BLOCK}, 1));
setInterval(() => { for (const block of blocks) for (let at = 0; at < block.length; at += 4096) block[at]++; }, 50);`;
const DISK = `const fs = require('node:fs'); const file = fs.openSync(process.argv[1], 'w');
const block = Buffer.alloc(${DISK_BLOCK}, 7);
for (let at = 0; ; at = (at + 1) % 16) { fs.writeSync(file, block, 0, block.length, at * block.length); fs.fsyncSync(file); }`;

const SUDO = ['--non-interactive', '--preserve-env'];
// A network namespace of its own: loopback up, IPv6 off when asked, then the
// caller's own user again. It is opened by sudo and not by a user namespace: there
// the system's files belong to nobody, and 212 tests saw the driver refuse them.
const NAMESPACE = (lines) => (env) => [
	...['sudo', ...SUDO, 'unshare', '--net'],
	...['/bin/sh', '-c', `${lines}; exec "$@"`, 'sh'],
	...['setpriv', `--reuid=${process.getuid()}`, `--regid=${process.getgid()}`, '--init-groups'],
	// The round's environment is given back whole. sudo replaces the search path and
	// the user's name, from which Wine takes its user's folders, and the sudo of
	// newer Ubuntu images ignores --preserve-env: the suite then looked for its
	// files in root's home, without the round's language or time zone.
	...['env', '-i', ...Object.entries(withUser(env)).map(([name, value]) => `${name}=${value}`)]
];
/** The environment with the user's name, which a container may leave out. */
const withUser = (env) => ({
	...env,
	USER: env.USER || os.userInfo().username,
	LOGNAME: env.LOGNAME || os.userInfo().username
});
const LOOPBACK = 'ip link set lo up';
// Absent where the kernel has no IPv6 at all, which is the same condition.
const NO_IPV6 =
	'[ ! -e /proc/sys/net/ipv6/conf/all/disable_ipv6 ] || echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6';

/** Whether this process may open a network namespace here. */
function namespaces() {
	return (
		process.platform === 'linux' &&
		spawnSync('sudo', [...SUDO, 'unshare', '--net', 'true']).status === 0
	);
}

/** A process that runs until the round ends. */
const beside = (code, ...args) => ({ command: NODE, args: ['-e', code, ...args] });

const CONDITIONS = {
	cpu: {
		load: () =>
			Array.from({ length: os.availableParallelism() * BUSY_PER_CORE }, () => beside(BUSY))
	},
	memory: { load: () => [beside(MEMORY, String(Math.floor(os.freemem() * MEMORY_SHARE)))] },
	disk: { load: (folder) => [beside(DISK, path.join(folder, 'disk-load'))] },
	'time-zone-east': { env: { TZ: 'Pacific/Kiritimati' } },
	'time-zone-half-hour': { env: { TZ: 'America/St_Johns' } },
	'language-turkish': {
		available: () => /^tr_TR\.utf-?8$/im.test(String(spawnSync('locale', ['-a']).stdout)),
		env: { LANG: 'tr_TR.UTF-8', LC_ALL: 'tr_TR.UTF-8', LANGUAGE: 'tr' }
	},
	'language-c': { env: { LANG: 'C', LC_ALL: 'C', LANGUAGE: '' } },
	'no-ipv6': { available: namespaces, wrap: NAMESPACE(`${LOOPBACK} && ${NO_IPV6}`) },
	'no-network': { available: namespaces, wrap: NAMESPACE(LOOPBACK) },
	'no-runtime-folder': { env: { XDG_RUNTIME_DIR: undefined } }
};

/**
 * Opens the conditions of one round.
 * @param {string[]} names Condition names.
 * @returns {{env: object, wrap: string[], with: (variables: object) => {env: object,
 *   wrap: string[]}, close: () => string[]}} The environment and command prefix of the
 *   suite, the same with more variables, and what ends the round and names the
 *   conditions whose load had ended before it.
 */
function openConditions(names) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-stress-'));
	const env = { ...process.env };
	let namespace = null;
	const children = [];
	for (const name of names) {
		const condition = CONDITIONS[name];
		if (!condition) throw new Error(`Unknown stress condition ${name}.`);
		for (const [key, value] of Object.entries(condition.env || {}))
			if (value === undefined) delete env[key];
			else env[key] = value;
		// Two namespaces would only nest; the first one asked for wins.
		namespace ??= condition.wrap;
		for (const { command, args } of condition.load?.(folder) || [])
			children.push({ name, child: spawn(command, args, { stdio: 'ignore' }) });
	}
	// The prefix restores the environment itself, so both always carry the same one:
	// a variable set beside it alone stopped at sudo.
	const carrying = (variables) => {
		const whole = { ...env, ...variables };
		return { env: whole, wrap: namespace ? namespace(whole) : [] };
	};
	return {
		// Last, so that it carries what every condition of the round set.
		...carrying({}),
		with: carrying,
		close() {
			const ended = children.filter(
				({ child }) => (child.exitCode ?? child.signalCode ?? null) !== null
			);
			for (const { child } of children) child.kill('SIGKILL');
			fs.rmSync(folder, { recursive: true, force: true });
			return [...new Set(ended.map(({ name }) => name))];
		}
	};
}

/** The conditions this host can give, and those it cannot. */
function availableConditions() {
	const names = Object.keys(CONDITIONS);
	const can = names.filter((name) => CONDITIONS[name].available?.() ?? true);
	return { can, cannot: names.filter((name) => !can.includes(name)) };
}

module.exports = { availableConditions, openConditions };
