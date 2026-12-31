// tools/test/shipped_shell/uninstall_removal.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Removal
 * DESCRIPTION:
 * What uninstall.sh removes from a standalone installation, what it keeps, how
 * it stops the running session first, and that a removal which fails half way
 * puts every file back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { APP, plantStandalone, systemdExec, desktopExec } = require('./lib/uninstall_world.cjs');
const { quote } = require('./lib/moved_script.cjs');

linuxOnly('Linux Uninstall Removal');

const cases = openCases('linux uninstall removal');
const { check, plant, finish } = cases;
const lockFolder = (at) => path.join(at.env.XDG_RUNTIME_DIR, APP);
const lockFile = (at) => path.join(lockFolder(at), 'ergopti.lock');
const record = (text) => new RegExp(`^\\[uninstall\\] ${text}`, 'm');

/** An installation with its service and its login entry. */
function plantWithEntries() {
	const at = plantStandalone(cases);
	at.own('@service', at.unit, `[Service]\n${systemdExec(at.wrapper)}`);
	at.own('@login', at.login, `[Desktop Entry]\n${desktopExec(at.wrapper)}`);
	return at;
}

/** What goes and what stays. */
function removals() {
	check('everything of the installation goes, everything else stays', () => {
		const at = plantWithEntries();
		at.own('linux/deep/er/more.lua', path.join(at.driver, 'deep', 'er', 'more.lua'));
		at.own('linux/changed.lua', path.join(at.driver, 'changed.lua'));
		at.own('bin/ergopti-hotstrings', path.join(at.library, 'bin', 'ergopti-hotstrings'));
		fs.appendFileSync(path.join(at.driver, 'changed.lua'), 'mine\n');
		plant(path.join(at.library, '.bytecode', 'deep', 'x.luac'));
		plant(path.join(at.library, 'notes.txt'), 'mine\n');
		plant(path.join(at.prefix, 'bin', 'other'), 'other\n');
		plant(path.join(at.config, APP, 'config.toml'), 'settings\n');
		const kept = Object.entries(at.files()).filter(([name]) =>
			/changed\.lua$|notes\.txt$|bin\/other$|config\.toml$|_generated|linux\/install|linux\/uninstall\.sh/.test(
				name
			)
		);
		const run = at.run();
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
		assert.deepEqual(at.files(), Object.fromEntries(kept));
		assert.ok(!fs.existsSync(path.join(at.driver, 'deep')), 'an emptied folder goes');
		assert.ok(!fs.existsSync(path.join(at.library, '_shared')), 'an emptied folder goes');
		assert.ok(!fs.existsSync(path.join(at.library, '.bytecode')), 'the derived tree goes');
		assert.ok(fs.statSync(lockFile(at)).isFile());
		assert.equal(fs.statSync(lockFolder(at)).mode & 0o777, 0o700);
	});
	check('a listed name with a backslash above it is recognized', () => {
		const at = plantStandalone(cases);
		const moved = path.join(at.home, 'back\\slash');
		fs.renameSync(at.prefix, moved);
		const wrapper = path.join(moved, 'bin', APP);
		const library = path.join(moved, 'lib', 'ergopti');
		at.driver = path.join(library, 'linux');
		fs.writeFileSync(
			wrapper,
			`DRIVER_ROOT="${library}/linux"\nexec bash "\${DRIVER_ROOT}/install/launch.sh" --service "$@"\n`
		);
		at.receipt = path.join(library, '.ergopti-owned-files');
		at.owned = new Map([
			['linux/ergopti_hotstrings.lua', path.join(library, 'linux', 'ergopti_hotstrings.lua')],
			['@command', wrapper]
		]);
		at.record();
		assert.equal(at.spawn(['--prefix', moved, '--yes']).status, 0);
		assert.ok(!fs.existsSync(wrapper));
		assert.ok(!fs.existsSync(path.join(library, 'linux', 'ergopti_hotstrings.lua')));
	});
	check('a derived tree that is a link is not followed', () => {
		const at = plantStandalone(cases);
		const other = path.join(at.home, 'other');
		plant(path.join(other, 'keep'));
		fs.symlinkSync(other, path.join(at.library, '.bytecode'));
		assert.equal(at.run().status, 0);
		assert.ok(fs.existsSync(path.join(other, 'keep')));
		assert.ok(fs.lstatSync(path.join(at.library, '.bytecode')).isSymbolicLink());
	});
	check('the desktop integration is asked to leave, and may fail', () => {
		const at = plantStandalone(cases);
		const said = path.join(at.base, 'focus');
		plant(
			path.join(at.driver, 'install', 'compositor_focus.sh'),
			`[ -f ${quote(at.lua)} ] && printf '%s' "$*" > ${quote(said)}\nexit 3\n`
		);
		assert.equal(at.run().status, 0);
		assert.equal(fs.readFileSync(said, 'utf8'), 'remove');
		assert.ok(!fs.existsSync(at.lua));
	});
}

/** The service is stopped before, disabled once the session is known to be over. */
function services() {
	const SHOW = ['--user', 'show-environment'];
	const units = [`${APP}.service`];
	const each = (action) => units.map((unit) => ['--user', action, unit]);
	check('the service is stopped, then disabled, and systemd reads its units again', () => {
		const at = plantWithEntries();
		at.own('@unit', at.formerUnit, systemdExec(at.wrapper));
		at.stub(
			'systemctl',
			`[ -f ${quote(at.lua)} ] || [ "$2" = daemon-reload ] || [ "$2" = show-environment ]`
		);
		assert.equal(at.run().status, 0);
		const both = (action) => [
			['--user', action, 'ergopti-hotstrings.service'],
			['--user', action, `${APP}.service`]
		];
		assert.deepEqual(at.calls('systemctl'), [
			SHOW,
			...both('stop'),
			...both('disable'),
			SHOW,
			['--user', 'daemon-reload']
		]);
	});
	check('without a service nothing is stopped', () => {
		const at = plantStandalone(cases);
		at.stub('systemctl', 'exit 0');
		assert.equal(at.run().status, 0);
		assert.deepEqual(at.calls('systemctl'), [SHOW, ['--user', 'daemon-reload']]);
	});
	check('a systemd that does not answer is not used', () => {
		const at = plantWithEntries();
		at.stub('systemctl', 'echo noise; echo noise >&2; exit 1');
		const run = at.run();
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
		assert.deepEqual(at.calls('systemctl'), [SHOW, SHOW]);
		assert.ok(!fs.existsSync(at.unit));
	});
	for (const [action, before] of [
		['stop', [SHOW, ...each('stop')]],
		['disable', [SHOW, ...each('stop'), ...each('disable')]]
	])
		check(`a service systemd does not ${action} keeps the installation`, () => {
			const at = plantWithEntries();
			const files = at.files();
			at.stub('systemctl', `[ "$2" != ${action} ] || exit 5`);
			assert.equal(at.run().status, 5);
			assert.deepEqual(at.files(), files);
			assert.deepEqual(at.calls('systemctl'), before);
		});
}

/** No session may run, or start, while its files go. */
function locks() {
	const kept = (name, arrange, status, said) =>
		check(name, () => {
			const at = plantStandalone(cases);
			const env = arrange(at) || {};
			const files = at.files();
			const run = at.run(['--yes'], env);
			assert.equal(run.status, status, run.stderr);
			assert.match(run.stderr, said);
			assert.deepEqual(at.files(), files);
		});
	kept(
		'a session that runs keeps its files',
		(at) => at.stub('flock', 'exit 1'),
		75,
		record('code=busy role=lock path=.*ergopti\\.lock\n$')
	);
	kept(
		'a lock that fails with a reason is no running session',
		(at) => at.stub('flock', 'echo broken >&2; exit 1'),
		1,
		/^broken\n$/
	);
	kept(
		'a lock that fails without one keeps its status',
		(at) => at.stub('flock', 'exit 66'),
		66,
		/^$/
	);
	check('what a lock that succeeds says is passed on', () => {
		const at = plantStandalone(cases);
		at.stub('flock', 'echo odd >&2; exit 0');
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [0, 'odd\n']);
	});
	check('the lock is asked for without waiting, on the file of the sessions', () => {
		const at = plantStandalone(cases);
		at.stub(
			'flock',
			`[ "$(stat -Lc %i /proc/self/fd/9)" = "$(stat -c %i ${quote(lockFile(at))})" ]`
		);
		assert.equal(at.run().status, 0);
		assert.deepEqual(at.calls('flock'), [['-n', '9']]);
	});
	kept(
		'a relative session folder is refused',
		() => ({ XDG_RUNTIME_DIR: 'relative' }),
		1,
		record('code=invalid-source role=lock path=relative\n$')
	);
	kept(
		'without a session folder nor an account nothing is removed',
		(at) => ({ XDG_RUNTIME_DIR: '', HOME: undefined, XDG_CONFIG_HOME: at.config }),
		1,
		record("code=invalid-source role=lock path=''\n$")
	);
	kept(
		'a lock that is no file is refused',
		(at) => {
			fs.mkdirSync(lockFolder(at));
			fs.symlinkSync('/dev/null', lockFile(at));
		},
		1,
		record('code=invalid-source role=lock path=.*ergopti\\.lock\n$')
	);
	check('without a session folder the lock is in the cache of the account', () => {
		const at = plantStandalone(cases);
		assert.equal(at.run(['--yes'], { XDG_RUNTIME_DIR: undefined }).status, 0);
		assert.ok(fs.existsSync(path.join(at.home, '.cache', APP, 'ergopti.lock')));
	});
}

const recoveries = (at) =>
	fs.readdirSync(at.library).filter((name) => name.startsWith('.ergopti-uninstall.'));

/** Before the first removal every file has a verified copy. */
function snapshots() {
	const untouched = (name, arrange, status, said = /^$/) =>
		check(name, () => {
			const at = plantWithEntries();
			const files = at.files();
			arrange(at);
			const run = at.run();
			assert.equal(run.status, status, run.stderr);
			assert.match(run.stderr, said);
			assert.deepEqual(at.files(), files);
			assert.deepEqual(recoveries(at), []);
			assert.deepEqual(
				at.calls('rm').filter((args) => args[0] === '--'),
				[]
			);
		});
	untouched(
		'without room for the copies nothing is removed',
		(at) => {
			at.stub('rm');
			at.stub('mktemp', 'mktemp "$@"; rmdir "$(dirname "$2")"/.ergopti-uninstall.*; exit 1');
		},
		1
	);
	untouched(
		'a copy that fails removes nothing',
		(at) => {
			at.stub('rm');
			at.stub('cp', 'exit 4');
		},
		4
	);
	untouched(
		'a copy that differs removes nothing',
		(at) => {
			at.stub('rm');
			at.stub('cp', 'cp "$@"; echo more >> "${@: -1}"');
		},
		1,
		record('code=snapshot-refused role=original path=.*ergopti_hotstrings\\.lua\n$')
	);
	untouched(
		'copies that cannot be read again remove nothing',
		(at) => {
			at.stub('rm');
			at.stub(
				'sha256sum',
				'case "$*" in *.ergopti-uninstall.*) exit 1 ;; esac; exec sha256sum "$@"'
			);
		},
		1,
		record('code=snapshot-refused role=snapshot path=.*\\.ergopti-uninstall\\..*\n$')
	);
}

// The first removals succeed, the one of the receipt fails.
const failing = (at) =>
	at.stub('rm', `[ "\${@: -1}" != ${quote(at.receipt)} ] || exit 6\nexec rm "$@"`);
const retained = (name, arrange, said, look = () => {}) =>
	check(name, () => {
		const at = plantWithEntries();
		failing(at);
		arrange(at);
		const run = at.run();
		assert.equal(run.status, 1, run.stderr);
		assert.match(run.stderr, record(said));
		assert.match(run.stderr, record('code=recovery-retained role=snapshot path='));
		const [recovery, ...more] = recoveries(at);
		assert.deepEqual(more, []);
		const folder = path.join(at.library, recovery);
		const names = fs.readFileSync(path.join(folder, 'paths'), 'utf8').split('\0');
		assert.equal(names.pop(), '');
		assert.deepEqual(names, [...at.owned.values(), at.receipt]);
		const digests = fs.readFileSync(path.join(folder, 'digests'), 'utf8').trim().split('\n');
		assert.equal(digests.length, names.length);
		look(at, run, folder);
		// The other files are back all the same.
		assert.ok(fs.existsSync(at.unit) && fs.existsSync(at.login));
	});
const FAILED = 'code=rollback-failed role=original path=.*ergopti_hotstrings\\.lua$';
const onReceipt = (at, script) =>
	at.hook('rm', `if [ "\${@: -1}" = ${quote(at.receipt)} ]; then ${script}; fi`);

/** A removal that stops half way. */
function rollbacks() {
	check('a removal that fails puts every file back, with its rights', () => {
		const at = plantWithEntries();
		fs.chmodSync(at.lua, 0o640);
		const files = at.files();
		failing(at);
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [6, '']);
		assert.deepEqual(at.files(), files);
		assert.ok(
			at.calls('rm').some((args) => args.at(-1) === at.lua),
			'the driver had gone'
		);
	});
	for (const [name, make] of [
		// Rights the installation never gives: the look below knows what came by them.
		['another file', (lua) => `echo foreign > ${lua}; chmod 664 ${lua}`],
		['a link', (lua) => `ln -s nowhere ${lua}`],
		[
			'a link to the same content',
			(lua) => `echo ergopti_hotstrings.lua > ${lua}.same; ln -s ${lua}.same ${lua}`
		],
		['a folder', (lua) => `mkdir ${lua}`],
		[
			'the same content with other rights',
			(lua) => `echo ergopti_hotstrings.lua > ${lua}; chmod 600 ${lua}`
		]
	])
		retained(
			`${name} that came in the place of a removed one is not overwritten`,
			(at) => {
				onReceipt(at, make(quote(at.lua)));
			},
			FAILED,
			(at) => {
				assert.notEqual(fs.lstatSync(at.lua).mode & 0o777, 0o644, 'what came is still there');
			}
		);
	check('a file that is back by itself needs nothing', () => {
		const at = plantWithEntries();
		const files = at.files();
		failing(at);
		onReceipt(at, `echo ergopti_hotstrings.lua > ${quote(at.lua)}; chmod 644 ${quote(at.lua)}`);
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [6, '']);
		assert.deepEqual(at.files(), files);
	});
	const deep = (at) => at.own('linux/deep/more.lua', path.join(at.driver, 'deep', 'more.lua'));
	const DEEP = 'code=rollback-failed role=original path=.*deep/more\\.lua$';
	retained(
		'a folder that is gone receives nothing',
		(at) => {
			deep(at);
			onReceipt(at, `rmdir ${quote(path.join(at.driver, 'deep'))}`);
		},
		DEEP
	);
	retained(
		'a folder replaced by a link receives nothing',
		(at) => {
			deep(at);
			const folder = quote(path.join(at.driver, 'deep'));
			onReceipt(
				at,
				`rmdir ${folder}; mkdir ${quote(at.home)}/other; ln -s ${quote(at.home)}/other ${folder}`
			);
		},
		DEEP,
		(at) => assert.deepEqual(fs.readdirSync(path.join(at.home, 'other')), [])
	);
}

function deepRollbacks() {
	retained(
		'a folder that receives no file is told',
		(at) => {
			at.stub('mktemp');
			// The first call makes the folder of the copies.
			at.hook('mktemp', 'exit 1', 2);
		},
		FAILED,
		(_at, run) => assert.doesNotMatch(run.stderr, /cleanup-failed/)
	);
}

try {
	removals();
	services();
	locks();
	snapshots();
	rollbacks();
	deepRollbacks();
} finally {
	finish();
}
