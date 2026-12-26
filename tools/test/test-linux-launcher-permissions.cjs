// tools/test/test-linux-launcher-permissions.cjs

/**
 * ==============================================================================
 * MODULE: Linux Launcher Permissions
 * DESCRIPTION:
 * Runs install/launch.sh on a planted driver for a tray launch whose account or
 * process lacks the input groups: what is asked of pkexec, what the daemon is
 * told when a program is missing, and how the launcher takes the new groups.
 *
 * FEATURES & RATIONALE:
 * 1. Root cannot read an AppImage's mount, so pkexec gets a readable copy of
 *    the privileged part, removed afterwards.
 * 2. A desktop launch has no terminal: the daemon's tray names what is wrong
 *    wherever it can still start.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { plantLauncher } = require('./lib/linux-launch-installation.cjs');

posixOnly('Linux launcher permissions', 'its cases lock files through /proc');

const cases = openCases('linux launcher permissions');
const { check, finish } = cases;
// No user manager: a tray launch reaches the daemon from this launcher.
const installation = () => {
	const at = plantLauncher(cases, 'checkout');
	at.env.NO_MANAGER = '1';
	return at;
};
const lacking = { ACCOUNT_GROUPS: 'users', PROCESS_GROUPS: 'users input uinput' };

/** Who is asked for permissions, and what a refusal leaves. */
function authorization() {
	check('an account in both groups asks nothing', () => {
		const at = installation();
		assert.equal(at.run(['--tray']).status, 0);
		assert.deepEqual(at.called('pkexec'), []);
		assert.ok(at.started());
	});
	for (const groups of ['users input', 'users uinput'])
		check(`an account in « ${groups} » alone is enrolled for its own number`, () => {
			const at = installation();
			at.run(['--tray'], { ...lacking, ACCOUNT_GROUPS: groups }, 'export status=5');
			assert.deepEqual(at.called('pkexec'), [
				`pkexec /bin/bash ${at.driver}/install/setup_permissions.sh --user 7`
			]);
			assert.ok(at.started());
		});
	check('help on a tray launch asks for nothing', () => {
		const at = installation();
		at.run(['--tray', '--help'], lacking);
		assert.deepEqual(at.called('pkexec'), []);
	});
	check('a system without pkexec says so once and tells the daemon', () => {
		const at = installation();
		at.stub('pkexec', null);
		const run = at.run(['--tray', '--tray'], lacking);
		assert.equal(run.stderr, 'missing-program pkexec\n');
		assert.equal(at.daemon().env.ERGOPTI_MISSING_PROGRAM, 'pkexec');
	});
	check('a program the setup misses reaches the daemon, after one request', () => {
		const at = installation();
		at.stub('pkexec', 'echo "missing-program getent" >&2; exit 69');
		const run = at.run(['--tray', '--tray'], lacking);
		assert.equal(run.stderr, 'missing-program getent\n');
		assert.equal(at.daemon().env.ERGOPTI_MISSING_PROGRAM, 'getent');
		assert.equal(at.called('pkexec').length, 1);
	});
	for (const [name, body] of [
		['a refused request', 'echo refused >&2; exit 126'],
		['status 69 without a program', 'echo refused >&2; exit 69']
	])
		check(`${name} stops the launch and says why`, () => {
			const at = installation();
			at.stub('pkexec', body);
			const run = at.run(['--tray'], lacking);
			assert.equal(run.status, 78, run.stderr);
			assert.match(run.stderr, /^refused\n.+\n$/);
			assert.ok(!at.started());
		});
}

// What root would have to read of a portable run's privileged copy.
const COPIED = [
	'install/setup_permissions.sh',
	'install/messages.sh',
	'install/uinput/99-ergopti-uinput.rules',
	'install/uinput/ergopti-uinput.conf',
	'_generated/shell_messages/en.msg'
];

/** The AppImage's private copy. */
function portable() {
	const inspect = [
		'root="${2%/install/setup_permissions.sh}"',
		`for file in ${COPIED.join(' ')}; do`,
		'	case "$(/usr/bin/stat -c %A "$root/$file")" in ???????r??) ;; *) exit 9 ;; esac',
		'done',
		'echo "$root" > "$STATE/root"'
	].join('\n');
	const run = (at, body) => {
		at.stub('pkexec', body);
		return at.run(['--tray', '--tray'], { ...lacking, ERGOPTI_PORTABLE_LAUNCH: '1' }, 'umask 077');
	};
	check('root gets a readable copy of the privileged part, removed afterwards', () => {
		const at = installation();
		const result = run(at, inspect);
		assert.equal(result.status, 0, result.stderr);
		const copy = fs.readFileSync(path.join(at.base, 'state', 'root'), 'utf8').trim();
		assert.notEqual(copy, at.driver);
		assert.ok(!fs.existsSync(copy), 'the copy is left behind');
		assert.ok(at.started());
	});
	check('a refused request still starts the daemon, after one request', () => {
		const at = installation();
		const result = run(at, 'exit 126');
		assert.equal(result.status, 0, result.stderr);
		assert.equal(at.called('pkexec').length, 1);
		assert.ok(at.started());
	});
}

/** The launcher takes groups the session does not hold yet. */
function newGroups() {
	const asked = (at) => at.called('sg').map((line) => line.split(' ')[1]);
	check('one missing group is taken, the arguments kept as they were', () => {
		const at = installation();
		const run = at.run(['--tray', "it's a b"], { PROCESS_GROUPS: 'users uinput' });
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(asked(at), ['input']);
		assert.deepEqual(at.daemon().args, ['--tray', "it's a b"]);
		assert.doesNotMatch(at.called('sg')[0], /--service/);
	});
	check('both missing groups are nested, and a service stays a service', () => {
		const at = installation();
		const run = at.run(['--service', '--tray'], { PROCESS_GROUPS: 'users' });
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(asked(at), ['uinput', 'input']);
		assert.match(at.called('sg')[0], /--groups-refreshed --service/);
		assert.deepEqual(at.daemon().args, ['--tray']);
	});
	check('groups still missing after being taken stop the launch with a reason', () => {
		const at = installation();
		at.stub('sg', 'exec /bin/sh -c "$3"');
		const run = at.run(['--tray'], { PROCESS_GROUPS: 'users' });
		assert.equal(run.status, 78, run.stderr);
		assert.notEqual(run.stderr, '');
		assert.ok(!at.started());
	});
	check('a second tray argument asks the account’s groups no second time', () => {
		const at = installation();
		at.run(['--tray', '--tray'], { ACCOUNT_GROUPS: 'users' });
		assert.equal(at.called('pkexec').length, 1);
	});
}

try {
	authorization();
	portable();
	newGroups();
} finally {
	finish();
}
