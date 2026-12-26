// tools/test/test-linux-setup-permissions.cjs

/**
 * ==============================================================================
 * MODULE: Linux Permission Setup
 * DESCRIPTION:
 * Runs install/setup_permissions.sh with every privileged program stubbed and
 * the system folders it names moved below the case's own folder: who it
 * enrolls, which calls it refuses, what it installs and what it says when part
 * of the setup has to wait.
 *
 * FEATURES & RATIONALE:
 * 1. Keyboard access goes to the users of local graphical sessions only, and an
 *    account that cannot be identified gets none.
 * 2. An administrator's rule or module file is never replaced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

posixOnly('Linux permission setup', 'its cases plant links and stubs');

const INSTALL = appPath('linux', 'install');
const RULE = path.join('udev', 'rules.d', '99-ergopti-uinput.rules');
const MODULE = path.join('modules-load.d', 'ergopti-uinput.conf');
const HANG_BOUND_MS = 30000;
const { check, folder, plant, finish } = openCases('linux permission setup');

const MESSAGES = Object.fromEntries(
	fs
		.readFileSync(appPath('linux', '_generated', 'shell_messages', 'en.msg'), 'utf8')
		.split('\n')
		.filter((line) => line.includes('=') && !line.startsWith('#'))
		.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
);
const message = (name, argument) => MESSAGES[`permissions.${name}`].replace('{1}', argument);

// A desktop account per user number, both groups present, no session.
const PROGRAMS = {
	id: 'echo 0',
	getent: '[ "$1" != passwd ] || echo "user$2:x:$2:$2::/home/user$2:/bin/bash"',
	usermod: ':',
	addgroup: ':',
	groupadd: ':',
	loginctl:
		'[ "$1" != show-session ] || cat "$SESSIONS/$2"\n[ "$1" != list-sessions ] || cat "$SESSIONS/list"',
	modprobe: ':',
	udevadm: ':'
};

/**
 * Plants one machine.
 * @returns {Object} Its folders, stubs and a runner.
 */
function machine() {
	const root = folder();
	const at = {
		root,
		etc: path.join(root, 'etc'),
		bin: path.join(root, 'bin'),
		sessions: path.join(root, 'sessions'),
		control: path.join(root, 'control'),
		log: path.join(root, 'calls'),
		script: path.join(root, 'install', 'setup_permissions.sh')
	};
	plantScript(at);
	for (const directory of [at.bin, at.sessions]) fs.mkdirSync(directory);
	plant(path.join(at.sessions, 'list'), '');
	// Only these real programs: a host's own groupadd or usermod must not answer.
	for (const program of ['dirname', 'install', 'cat'])
		fs.symlinkSync(`/usr/bin/${program}`, path.join(at.bin, program));
	at.stub = (name, body) => {
		if (body === null) return fs.rmSync(path.join(at.bin, name));
		plant(path.join(at.bin, name), `#!/bin/bash\necho "${name} $*" >> "$CALLS"\n${body}\n`, 0o755);
	};
	for (const [name, body] of Object.entries(PROGRAMS)) at.stub(name, body);
	at.run = (args, env = {}) => {
		const result = spawnSync(bashExecutable(), [at.script, ...args], {
			encoding: 'utf8',
			env: { PATH: at.bin, LANG: 'C', CALLS: at.log, SESSIONS: at.sessions, ...env },
			timeout: HANG_BOUND_MS
		});
		assert.ifError(result.error);
		return result;
	};
	at.calls = (program) =>
		fs.existsSync(at.log)
			? fs
					.readFileSync(at.log, 'utf8')
					.split('\n')
					.filter((line) => line.startsWith(`${program} `))
			: [];
	return at;
}

/** Copies the script and what it installs, its system folders moved. */
function plantScript(at) {
	const source = fs
		.readFileSync(path.join(INSTALL, 'setup_permissions.sh'), 'utf8')
		.replaceAll('/etc/', `${at.etc}/`)
		.replaceAll('/run/udev/control', at.control)
		.replaceAll('[ -S ', '[ -e ');
	plant(at.script, source);
	for (const name of [
		'messages.sh',
		'uinput/99-ergopti-uinput.rules',
		'uinput/ergopti-uinput.conf'
	])
		plant(path.join(at.root, 'install', name), fs.readFileSync(path.join(INSTALL, name), 'utf8'));
	fs.cpSync(
		appPath('linux', '_generated', 'shell_messages'),
		path.join(at.root, '_generated', 'shell_messages'),
		{ recursive: true }
	);
}

/** Plants the sessions loginctl lists, each with its properties. */
function sessions(at, list) {
	plant(
		path.join(at.sessions, 'list'),
		Object.keys(list)
			.map((id) => `${id} x\n`)
			.join('')
	);
	for (const [id, properties] of Object.entries(list))
		plant(path.join(at.sessions, id), properties);
}

const graphical = (uid) => `Type=wayland\nRemote=no\nClass=user\nActive=yes\nUser=${uid}\n`;

/** Who may call it, how, and for which account. */
function refusals() {
	check('only an administrator may run it', () => {
		const at = machine();
		at.stub('id', 'echo 1000');
		const run = at.run(['--active-sessions']);
		assert.equal(run.status, 77);
		assert.equal(run.stderr, `${message('requires_admin')}\n`);
		assert.deepEqual([at.calls('groupadd'), fs.existsSync(at.etc)], [[], false]);
	});
	check('a call of another shape is refused before anything changes', () => {
		for (const args of [
			[],
			['bogus'],
			['--active-sessions', 'x'],
			['--user'],
			['--user', '1000', 'x']
		]) {
			const at = machine();
			assert.equal(at.run(args).status, 64, args.join(' '));
			assert.ok(!fs.existsSync(at.etc));
		}
	});
	const rejected = (name, uid, sentence, getent) =>
		check(name, () => {
			const at = machine();
			if (getent) at.stub('getent', getent);
			const run = at.run(['--user', uid]);
			assert.equal(run.status, 1, run.stderr);
			assert.equal(run.stderr, sentence ? `${message(sentence)}\n` : '');
			assert.deepEqual([at.calls('usermod'), fs.existsSync(at.etc)], [[], false]);
		});
	for (const uid of ['someone', '999', '65534'])
		rejected(`account ${uid} is not a desktop account`, uid, 'non_desktop_account');
	rejected(
		'two accounts under one number are refused',
		'1000',
		'identity_mismatch',
		'printf "a:x:1000\\nb:x:1000\\n"'
	);
	rejected('a record of another number is refused', '1000', 'identity_mismatch', 'echo a:x:1001::');
	rejected('a record without a name is refused', '1000', 'identity_mismatch', 'echo :x:1000::');
}

/** What an administrator owns stays. */
function files() {
	check('missing files are installed, readable by all', () => {
		const at = machine();
		const run = at.run(['--user', '1000']);
		assert.equal(run.status, 0, run.stderr);
		for (const [file, shipped] of [
			[RULE, 'uinput/99-ergopti-uinput.rules'],
			[MODULE, 'uinput/ergopti-uinput.conf']
		]) {
			const installed = path.join(at.etc, file);
			assert.equal(
				fs.readFileSync(installed, 'utf8'),
				fs.readFileSync(path.join(INSTALL, shipped), 'utf8')
			);
			assert.equal(fs.statSync(installed).mode & 0o777, 0o644);
		}
		assert.deepEqual(at.calls('groupadd'), []);
		assert.deepEqual(at.calls('usermod'), ['usermod -aG input,uinput user1000']);
	});
	check('a file of the administrator, or a mask, is left as it is', () => {
		const at = machine();
		plant(path.join(at.etc, RULE), 'mine\n');
		fs.mkdirSync(path.dirname(path.join(at.etc, MODULE)), { recursive: true });
		fs.symlinkSync('/dev/null', path.join(at.etc, MODULE));
		const run = at.run(['--user', '1000']);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(fs.readFileSync(path.join(at.etc, RULE), 'utf8'), 'mine\n');
		assert.ok(fs.lstatSync(path.join(at.etc, MODULE)).isSymbolicLink());
	});
	check('a module file the administrator wrote keeps its content', () => {
		const at = machine();
		plant(path.join(at.etc, MODULE), 'mine\n');
		assert.equal(at.run(['--user', '1000']).status, 0);
		assert.equal(fs.readFileSync(path.join(at.etc, MODULE), 'utf8'), 'mine\n');
	});
	check('an absent group is created, and no other', () => {
		const at = machine();
		at.stub('getent', `[ "$2" != uinput ] || exit 2\n${PROGRAMS.getent}`);
		assert.equal(at.run(['--user', '1000']).status, 0);
		assert.deepEqual(at.calls('groupadd'), ['groupadd --system uinput']);
		const clean = machine();
		assert.equal(clean.run(['--user', '1000'], { missing_groups: 'stray' }).status, 0);
		assert.deepEqual(clean.calls('groupadd'), []);
	});
}

/** Which sessions give their user keyboard access. */
function sessionUsers() {
	const enrolled = (at) => at.calls('usermod').map((line) => line.split(' ').at(-1));
	check('an empty line in the list is passed over, the next session still read', () => {
		const at = machine();
		sessions(at, { 2: graphical(1000) });
		plant(path.join(at.sessions, 'list'), '\n2 x\n');
		assert.equal(at.run(['--active-sessions']).status, 0);
		assert.deepEqual(enrolled(at), ['user1000']);
	});
	check('a session keeps nothing from the one read before it', () => {
		const at = machine();
		sessions(at, { 1: graphical(1000), 2: 'User=1001\n' });
		assert.equal(at.run(['--active-sessions']).status, 0);
		assert.deepEqual(enrolled(at), ['user1000']);
	});
	const failed = (name, programs) =>
		check(name, () => {
			const at = machine();
			for (const [program, body] of Object.entries(programs)) at.stub(program, body);
			sessions(at, { 4: graphical(1000) });
			const run = at.run(['--active-sessions']);
			assert.equal(run.status, 75, run.stderr);
			assert.match(run.stderr, /code=session-enrollment-failed session=4 uid=1000/);
		});
	failed('an account lookup that fails enrolls nobody, whatever it printed', {
		getent: `${PROGRAMS.getent}\n[ "$1" != passwd ] || exit 2`
	});
	failed('a group that refuses the account is reported, where addgroup serves', {
		usermod: null,
		addgroup: '[ "$2" != input ] || exit 1'
	});
}

/** What the setup says when a part has to wait. */
function deferred() {
	const said = (at) => {
		const run = at.run(['--active-sessions']);
		assert.equal(run.status, 0, run.stderr);
		return run.stderr;
	};
	check('a running udev reloads the rules for uinput and says nothing', () => {
		const at = machine();
		plant(at.control);
		assert.equal(said(at), '');
		assert.deepEqual(at.calls('udevadm'), [
			'udevadm control --reload-rules',
			'udevadm trigger --subsystem-match=misc --sysname-match=uinput'
		]);
	});
	check('what waits for udev, for the module or for a login manager is said', () => {
		const at = machine();
		at.stub('modprobe', 'exit 1');
		at.stub('loginctl', 'exit 1');
		assert.equal(
			said(at),
			[
				message('no_login_manager'),
				message('uinput_next_boot'),
				message('udev_not_running'),
				''
			].join('\n')
		);
		assert.deepEqual(at.calls('udevadm'), []);
	});
}

try {
	refusals();
	files();
	sessionUsers();
	deferred();
} finally {
	finish();
}
