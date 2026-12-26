// tools/test/test-linux-launcher-start.cjs

/**
 * ==============================================================================
 * MODULE: Linux Launcher Start
 * DESCRIPTION:
 * Runs install/launch.sh on a planted driver: which launches go to the systemd
 * unit, what reaches the daemon, which helpers run on the way, and how the one
 * instance lock is taken from another process.
 *
 * FEATURES & RATIONALE:
 * 1. The unit represents the bare tray request only; anything else must reach
 *    the daemon itself.
 * 2. A running application is asked to quit by a direct launch, never by the
 *    login autostart, and never across App Cloner clones.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { APP, plantLauncher } = require('./lib/linux-launch-installation.cjs');

posixOnly('Linux launcher start', 'its cases lock files through /proc');

const cases = openCases('linux launcher start');
const { check, plant, finish } = cases;
const installation = (layout, name) => plantLauncher(cases, layout, name);
const unitCalls = (at) =>
	at.called('systemctl').map((line) => line.slice('systemctl --user '.length));

/** The launches the unit takes over, and what it is told first. */
function unitStarts() {
	check('a bare tray launch starts the unit, restarting a running one aloud', () => {
		const at = installation();
		plant(path.join(at.base, 'prefix', 'bin', APP), '');
		assert.equal(at.run(['--tray']).status, 0);
		assert.deepEqual(unitCalls(at), [
			'show-environment',
			'daemon-reload',
			`is-active --quiet ${APP}.service`,
			`start ${APP}.service`
		]);
		const again = at.run(['--tray'], { IS_ACTIVE: '0' });
		assert.equal(again.status, 0);
		assert.match(again.stderr, /restart/i);
		assert.equal(unitCalls(at).at(-1), `restart ${APP}.service`);
		assert.ok(!at.started());
	});
	check('the login autostart never restarts a running unit', () => {
		const at = installation('package');
		assert.equal(at.run(['--session-start'], { IS_ACTIVE: '0' }).status, 0);
		assert.equal(unitCalls(at).at(-1), `start ${APP}.service`);
	});
	check('an installation not yet renamed starts its former unit', () => {
		const at = installation();
		assert.equal(at.run(['--tray']).status, 0);
		assert.equal(unitCalls(at).at(-1), 'start ergopti-hotstrings.service');
	});
	check('the session’s display is published, and a missing Wayland socket retired', () => {
		const at = installation('package');
		at.run(['--tray'], { DISPLAY: ':0', XDG_SESSION_TYPE: 'x11', session_variables: 'STRAY' });
		assert.ok(unitCalls(at).includes('import-environment DISPLAY XDG_SESSION_TYPE'));
		assert.ok(unitCalls(at).includes('unset-environment WAYLAND_DISPLAY'));
		const wayland = installation('package');
		wayland.run(['--tray'], { WAYLAND_DISPLAY: 'wayland-0' });
		assert.ok(unitCalls(wayland).includes('import-environment WAYLAND_DISPLAY'));
		assert.ok(!unitCalls(wayland).includes('unset-environment WAYLAND_DISPLAY'));
		const none = installation('package');
		none.run(['--tray']);
		assert.ok(!unitCalls(none).some((call) => /environment [A-Z]|^import/.test(call)));
	});
	for (const [name, args, env] of [
		['more daemon arguments', ['--tray', '--verbose'], {}],
		['the unit’s own start', ['--service', '--tray'], {}],
		['a portable run', ['--tray'], { ERGOPTI_PORTABLE_LAUNCH: '1' }],
		['a clone', ['--tray'], { ERGOPTI_APP_CLONE: 'two' }],
		['no user manager', ['--tray'], { NO_MANAGER: '1' }]
	])
		check(`with ${name} the daemon is started here`, () => {
			const at = installation('checkout');
			assert.equal(at.run(args, env).status, 0);
			assert.deepEqual(
				at.daemon().args,
				args.filter((arg) => arg !== '--service')
			);
			assert.ok(!unitCalls(at).some((call) => call.startsWith('start ')));
		});
}

/** What reaches the daemon. */
function daemonEnvironment() {
	check('a session start adds one tray argument before the others', () => {
		for (const given of [['x y'], ['x y', '--tray']]) {
			const at = installation('checkout');
			at.run(['--session-start', ...given], { NO_MANAGER: '1' });
			assert.deepEqual(at.daemon().args, given.includes('--tray') ? given : ['--tray', ...given]);
		}
	});
	check('inherited literal paths do not reach the daemon of a plain path', () => {
		const at = installation('checkout');
		const stale = Object.fromEntries(
			['DIRECT', 'DAEMON', 'DRIVER_ROOT', 'SHARED_ROOT', 'NATIVE_MODULES'].map((name) => [
				`ERGOPTI_LITERAL_${name}`,
				'stale'
			])
		);
		at.run([], stale);
		assert.deepEqual(Object.keys(at.daemon().env), ['ERGOPTI_SESSION_LOCK_FD']);
		assert.equal(at.daemon().env.ERGOPTI_SESSION_LOCK_FD, '9');
	});
	for (const [layout, shared] of [
		['checkout', '../_shared'],
		['package', '_shared']
	])
		check(`a ${layout} path Lua cannot search travels literally`, () => {
			const at = installation(layout, 'a;b');
			if (layout === 'checkout')
				plant(path.join(at.driver, '..', '_shared', 'core', 'i18n', 'data', 'locales', 'en.json'));
			at.run([]);
			const { env } = at.daemon();
			assert.equal(env.ERGOPTI_LITERAL_DRIVER_ROOT, at.driver);
			assert.equal(env.ERGOPTI_LITERAL_SHARED_ROOT, `${at.driver}/${shared}`);
		});
	check('a package runtime is the one that runs the daemon', () => {
		const at = installation('checkout');
		const prefix = path.join(at.base, 'runtime');
		plant(
			path.join(prefix, 'bin', 'luajit'),
			'#!/bin/bash\necho runtime > "$DAEMON_SEEN"\n',
			0o755
		);
		at.run([], { ERGOPTI_RUNTIME_PREFIX: prefix });
		assert.equal(fs.readFileSync(at.seen, 'utf8'), 'runtime\n');
	});
	check('help takes no lock and runs nothing before the daemon', () => {
		for (const help of ['--help', '-h']) {
			const at = installation('checkout');
			at.run([help], { XDG_RUNTIME_DIR: 'relative' });
			assert.deepEqual(at.daemon().args, [help]);
			assert.deepEqual(at.called('compositor_focus.sh'), []);
		}
	});
}

/** The helpers that run before the daemon, none of which can stop it. */
function helpers() {
	const failing = { HELPER_STATUS: '1' };
	check('the desktop integration is installed for every kind, the rest where it applies', () => {
		const at = installation();
		at.run([], failing);
		assert.ok(at.started());
		assert.deepEqual(at.called('compositor_focus.sh'), [
			`compositor_focus.sh install ${at.driver}`
		]);
		assert.deepEqual(at.called('start_at_login.sh'), []);
		assert.deepEqual(at.called('public_names.sh'), [
			`public_names.sh rename ${at.base}/prefix ${at.base}/.config`
		]);
	});
	check('a package migrates the former login entry, whatever the helper answers', () => {
		const at = installation('package');
		at.run([], failing);
		assert.ok(at.started());
		assert.deepEqual(at.called('start_at_login.sh'), ['start_at_login.sh migrate']);
		assert.deepEqual(at.called('public_names.sh'), []);
	});
}

/** A launch whose lock cannot be made. */
function lockPlace() {
	for (const [name, env] of [
		['a relative runtime folder', { XDG_RUNTIME_DIR: 'run' }],
		['no runtime folder and a relative HOME', { XDG_RUNTIME_DIR: '', HOME: 'home' }]
	])
		check(`${name} is refused with its reason`, () => {
			const at = installation('checkout');
			const run = at.run([], env);
			assert.equal(run.status, 78);
			assert.notEqual(run.stderr, '');
			assert.ok(!at.started());
		});
	check('without a runtime folder the lock is in the cache', () => {
		const at = installation('checkout');
		assert.equal(at.run([], { XDG_RUNTIME_DIR: '' }).status, 0);
		assert.ok(fs.existsSync(path.join(at.base, '.cache', APP, 'ergopti.lock')));
	});
	check('a pipe where the lock belongs is refused by its path', () => {
		const at = installation('checkout');
		fs.mkdirSync(path.dirname(at.lock), { recursive: true });
		assert.equal(spawnSync('mkfifo', [at.lock]).status, 0);
		const run = at.run([]);
		assert.equal(run.status, 78);
		assert.equal(run.stderr, `[session_lock] code=not_regular path=${at.lock}\n`);
		assert.ok(!at.started());
	});
	check('what the lock program warns about is kept', () => {
		const at = installation('checkout');
		fs.rmSync(path.join(at.stubs, 'flock'));
		at.stub('flock', 'echo warning >&2');
		const run = at.run([]);
		assert.equal(run.stderr, 'warning\n');
		assert.ok(at.started());
	});
	check('a lock program that fails otherwise keeps its status', () => {
		const at = installation('checkout');
		fs.rmSync(path.join(at.stubs, 'flock'));
		at.stub('flock', 'echo broken >&2; exit 5');
		const run = at.run([]);
		assert.deepEqual([run.status, run.stderr], [5, 'broken\n']);
		assert.ok(!at.started());
	});
}

/**
 * A shell line that starts a holder of the lock and waits until it holds it.
 * @param {Object} at Installation.
 * @param {string} name Tag of the holder.
 * @param {{env?: string, deaf?: boolean}} [holder] Its environment and manners.
 * @returns {string} Shell text run before the launcher.
 */
function holding(at, name, { env = '', deaf = false } = {}) {
	const ready = path.join(at.base, `${name}.ready`);
	// A holder asked for no variable clears the ones Bash adds of its own.
	const last = env ? '/usr/bin/sleep 8' : '/usr/bin/env -i /usr/bin/sleep 8';
	const body = `${deaf ? 'trap "" TERM; ' : ''}: > '${ready}'; exec ${last}`;
	// The descriptor stays in the shell that is replaced, so it holds the lock.
	return [
		`/usr/bin/mkdir -p '${path.dirname(at.lock)}'`,
		`/usr/bin/env -i ${env} /bin/bash -c 'exec 7>>"$1"; /usr/bin/flock -s 7; eval "$2"' x '${at.lock}' ${JSON.stringify(body)} </dev/null >/dev/null 2>&1 &`,
		`while [ ! -e '${ready}' ]; do /usr/bin/sleep 0.05; done`
	].join('\n');
}

/** Another process holds the instance lock. */
function held() {
	const clone = (name) => `ERGOPTI_APP_CLONE=${name}`;
	check('the login autostart leaves the running instance alone', () => {
		const at = installation('checkout');
		const run = at.run(['--session-start'], { NO_MANAGER: '1' }, holding(at, 'a', { env: 'A=1' }));
		assert.equal(run.status, 0);
		assert.match(run.stderr, /already/i);
		assert.ok(!at.started());
	});
	check('a direct launch asks the holder to quit and takes its place', () => {
		const at = installation('checkout');
		const run = at.run([], { restart_status: '5' }, holding(at, 'a', { env: 'A=1' }));
		assert.equal(run.status, 0, run.stderr);
		assert.match(run.stderr, /restart/i);
		assert.ok(at.started());
	});
	for (const [name, args, status] of [
		['a direct launch', [], 75],
		['a tray launch', ['--tray'], 0]
	])
		check(`${name} gives up on a holder that will not quit, and says so`, () => {
			const at = installation('checkout');
			const notifier = path.join(at.base, 'notify-send');
			plant(notifier, `#!/bin/bash\necho "$*" >> '${at.base}/notified'\nexit 1\n`, 0o755);
			const run = at.run(args, { NO_MANAGER: '1' }, holding(at, 'a', { env: 'A=1', deaf: true }));
			assert.equal(run.status, status, run.stderr);
			assert.match(run.stderr, /already/i);
			assert.match(fs.readFileSync(path.join(at.base, 'notified'), 'utf8'), /already/i);
			assert.ok(!at.started());
		});
	check('without a notifier the refusal stays on stderr', () => {
		const at = installation('checkout');
		const run = at.run([], {}, holding(at, 'a', { env: clone('two') }));
		assert.equal(run.status, 75);
		assert.match(run.stderr, /clone/i);
		assert.ok(!at.started());
	});
	check('a clone never closes the original, and looks past a holder that left', () => {
		const at = installation('checkout');
		const before = [holding(at, 'gone'), holding(at, 'original', { env: 'A=1' })].join('\n');
		const run = at.run([], { ERGOPTI_APP_CLONE: 'two' }, before);
		assert.equal(run.status, 75, run.stderr);
		assert.ok(!at.started());
	});
	check('a holder without an environment is nobody’s application', () => {
		const at = installation('checkout');
		const run = at.run([], { ERGOPTI_APP_CLONE: 'two' }, holding(at, 'gone'));
		assert.equal(run.status, 0, run.stderr);
		assert.ok(at.started());
	});
	check('a clone restarts its own running copy', () => {
		const at = installation('checkout');
		const run = at.run([], { ERGOPTI_APP_CLONE: 'two' }, holding(at, 'a', { env: clone('two') }));
		assert.equal(run.status, 0, run.stderr);
		assert.ok(at.started());
	});
}

try {
	unitStarts();
	daemonEnvironment();
	helpers();
	lockPlace();
	held();
} finally {
	finish();
}
