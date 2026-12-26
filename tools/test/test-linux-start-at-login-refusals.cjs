// tools/test/test-linux-start-at-login-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Linux Login Startup Refusals
 * DESCRIPTION:
 * Runs install/start_at_login.sh on planted installations: the calls, units and
 * entries it does not accept are left exactly as they are.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const {
	assertRefused,
	managed,
	plantInstallation,
	APP
} = require('./lib/linux-startup-installation.cjs');

posixOnly('Linux Login Startup Refusals', 'its cases plant links and stubs');

const cases = openCases('linux login startup refusals');
const { check, plant, finish } = cases;
const installation = (kind, name) => plantInstallation(cases, kind, name);

/** Calls and installations the script does not accept. */
function admission() {
	check('without an action it reports the state, and an unknown one is refused', () => {
		const at = installation();
		assert.equal(at.run().stdout, 'disabled\n');
		assert.equal(at.run('start').status, 64);
		assert.ok(!fs.existsSync(at.config));
	});
	const rejects = (name, kind, arrange) =>
		check(name, () => {
			const at = installation(kind);
			arrange(at);
			const run = at.run('enable');
			assert.equal(run.status, 78, run.stderr);
			assert.match(run.stderr, /install/i);
			assert.ok(!fs.existsSync(at.config));
		});
	rejects('an installation in no known place is refused', 'unknown', () => {});
	rejects('a checkout without its launcher is refused', 'source', (at) =>
		fs.rmSync(path.join(at.driver, 'install', 'ergopti-hotstrings'))
	);
	rejects('a checkout without its shared tree is refused', 'source', (at) =>
		fs.rmSync(path.join(at.driver, '..', '_shared'), { recursive: true })
	);
	rejects('a relative AppImage path is refused', 'appimage', (at) => {
		at.env.ERGOPTI_APPIMAGE_FILE = 'My.AppImage';
	});
	rejects('an AppImage that is gone is refused', 'appimage', (at) => fs.rmSync(at.launcher));
	rejects('an AppImage without its AppDir is refused', 'appimage', (at) => {
		delete at.env.ERGOPTI_APPIMAGE_DIR;
	});
	rejects('a driver outside the named AppDir is refused', 'appimage', (at) => {
		at.env.ERGOPTI_APPIMAGE_DIR = path.join(at.base, 'another');
	});
	rejects('an AppImage inside its own mount is refused', 'appimage', (at) => {
		at.env.ERGOPTI_APPIMAGE_FILE = path.join(at.base, 'appdir', 'My.AppImage');
		plant(at.env.ERGOPTI_APPIMAGE_FILE);
	});
}

const foreignUnit = (name, arrange, env) =>
	check(name, () => {
		const at = installation();
		const unit = path.join(at.config, 'systemd', 'user', `${APP}.service`);
		fs.mkdirSync(path.dirname(unit), { recursive: true });
		arrange(unit, at);
		assert.equal(at.run('status', env).stdout, 'other\n');
		const run = at.run('disable', env);
		assertRefused(at, run, /code=foreign-unit path=/);
		assert.equal(at.calls(), '');
	});

/** A unit that runs this very installation. */
const ownUnit = (at) => `[Service]\nExecStart=${at.launcher} --tray\n`;

/** A unit of the same name that is not this installation's. */
function units() {
	foreignUnit('a linked unit is foreign', (unit, at) => {
		plant(`${unit}.real`, ownUnit(at));
		fs.symlinkSync(`${unit}.real`, unit);
	});
	foreignUnit('a dangling unit link is foreign', (unit) => fs.symlinkSync('nowhere', unit));
	foreignUnit('a folder where the unit belongs is foreign', (unit) => fs.mkdirSync(unit));
	check('a folder where the unit belongs is never opened', () => {
		const at = installation();
		fs.mkdirSync(path.join(at.config, 'systemd', 'user', `${APP}.service`), { recursive: true });
		assert.equal(at.state(), 'other');
	});
	foreignUnit('a unit without a command is foreign', (unit) => plant(unit, '[Service]\n'));
}

/** The documented manual unit is claimed only for this account and prefix. */
function manualUnits() {
	const manual = (unit) => plant(unit, `[Service]\nExecStart=%h/.local/bin/${APP} --tray\n`);
	const account = (at, home, uid = '7') => {
		at.stub('id', 'echo 7');
		at.stub('getent', `printf 'me:x:${uid}:7::%s:/bin/bash\\n' '${home}'`);
	};
	foreignUnit('a manual unit is not claimed when the user number is unknown', (unit, at) => {
		manual(unit);
		fs.symlinkSync(path.join(at.base, 'prefix'), path.join(at.base, '.local'));
		account(at, at.base);
		// It prints the number, then fails: a failed lookup names no account.
		at.stub('id', 'echo 7; exit 1');
	});
	foreignUnit('a manual unit is not claimed when the account lookup fails', (unit, at) => {
		manual(unit);
		fs.symlinkSync(path.join(at.base, 'prefix'), path.join(at.base, '.local'));
		account(at, at.base);
		at.stub('getent', `printf 'me:x:7:7::${at.base}:/bin/bash\\n'; exit 2`);
	});
	foreignUnit('two accounts under one number claim nothing', (unit, at) => {
		manual(unit);
		at.stub('id', 'echo 7');
		fs.symlinkSync(path.join(at.base, 'prefix'), path.join(at.base, '.local'));
		at.stub('getent', `printf 'me:x:7:7::${at.base}:/bin/bash\\nyou:x:7:7::/x:/bin/bash\\n'`);
	});
	foreignUnit('a relative account folder claims nothing', (unit, at) => {
		manual(unit);
		fs.symlinkSync(path.join(at.base, 'prefix'), path.join(at.base, '.local'));
		account(at, '.');
	});
	foreignUnit('an account folder without this prefix claims nothing', (unit, at) => {
		manual(unit);
		account(at, path.join(at.base, 'absent'));
	});
	check('a manual unit of this very prefix is this installation', () => {
		const at = installation();
		manual(path.join(at.config, 'systemd', 'user', `${APP}.service`));
		fs.symlinkSync(path.join(at.base, 'prefix'), path.join(at.base, '.local'));
		account(at, at.base);
		assert.equal(at.state(), 'disabled');
	});
	check('a package claims no manual unit, even one that names its launcher', () => {
		const at = installation('package');
		manual(path.join(at.config, 'systemd', 'user', `${APP}.service`));
		fs.symlinkSync(path.join(at.base, 'usr'), path.join(at.base, '.local'));
		account(at, at.base);
		assert.equal(at.state(), 'other');
	});
	check('a manual unit is not claimed on a system without getent', () => {
		const at = installation();
		manual(path.join(at.config, 'systemd', 'user', `${APP}.service`));
		account(at, at.base);
		fs.rmSync(path.join(at.stubs, 'getent'));
		const bare = path.join(at.base, 'bare');
		fs.mkdirSync(bare);
		for (const program of ['bash', 'dirname'])
			fs.symlinkSync(`/usr/bin/${program}`, path.join(bare, program));
		assert.equal(at.state({ PATH: `${at.stubs}:${bare}` }), 'other');
	});
	check('a launcher systemd cannot spell claims no unit', () => {
		const at = installation('standalone', 'tab\there');
		plant(path.join(at.config, 'systemd', 'user', `${APP}.service`), ownUnit(at));
		assert.equal(at.run('status').stdout, 'other\n');
	});
	check('a unit whose last line has no newline is read', () => {
		const at = installation();
		plant(path.join(at.config, 'systemd', 'user', `${APP}.service`), ownUnit(at).trimEnd());
		assert.equal(at.state(), 'disabled');
	});
}

/** Entries that are stale, foreign or not plain files. */
function entries() {
	check('an entry naming a launcher that is gone is stale and can be rewritten', () => {
		const at = installation('source');
		plant(at.desktop, managed('/gone/launcher'));
		assert.equal(at.state(), 'stale');
		assert.equal(at.run('enable').status, 0);
		assert.equal(at.state(), 'enabled');
	});
	const held = (name, arrange, kind = 'source') =>
		check(name, () => {
			const at = installation(kind);
			arrange(at);
			const before = fs.readFileSync(at.desktop, 'utf8');
			assert.equal(at.state(), 'other');
			const run = at.run('enable');
			assert.equal(run.status, 78, run.stderr);
			assert.equal(fs.readFileSync(at.desktop, 'utf8'), before);
		});
	held('an entry naming another program that exists is not stale', (at) => {
		plant(path.join(at.base, 'other'), 'program\n');
		plant(at.desktop, managed(path.join(at.base, 'other')));
	});
	held('an entry this menu did not write is never stale', (at) =>
		plant(at.desktop, '[Desktop Entry]\nExec=/bin/bash "/gone/x" --session-start --tray\n')
	);
	held(
		'a standalone entry is held by its receipt, stale or not',
		(at) => plant(at.desktop, managed('/gone/launcher')),
		'standalone'
	);
	check('a linked entry is never read as stale', () => {
		const at = installation('source');
		plant(`${at.desktop}.real`, managed('/gone/launcher'));
		fs.symlinkSync(`${at.desktop}.real`, at.desktop);
		assert.equal(at.state(), 'other');
	});
	for (const [name, arrange, linked] of [
		['a linked entry', (at) => fs.symlinkSync(`${at.desktop}.real`, at.desktop), true],
		['a dangling entry link', (at) => fs.symlinkSync('nowhere', at.desktop), true],
		['a folder where the entry belongs', (at) => fs.mkdirSync(at.desktop), false]
	])
		check(`${name} is left as it is`, () => {
			const at = installation('source');
			plant(`${at.desktop}.real`, managed('/gone/launcher'));
			arrange(at);
			const run = at.run('enable');
			assert.equal(run.status, 78, run.stderr);
			assert.match(run.stderr, /code=invalid-source role=desktop/);
			assert.equal(/link/i.test(run.stderr), linked, run.stderr);
		});
	check('a foreign entry is named to the user', () => {
		const at = installation();
		plant(at.desktop, '[Desktop Entry]\nExec=/bin/true\n');
		const run = at.run('disable');
		assert.equal(run.status, 78);
		assert.notEqual(run.stderr, '');
	});
	check('a launcher no entry can spell changes nothing', () => {
		const at = installation('standalone', 'tab\there');
		const run = at.run('enable');
		assert.equal(run.status, 78, run.stderr);
		assert.ok(!fs.existsSync(at.config));
	});
}

try {
	admission();
	units();
	manualUnits();
	entries();
} finally {
	finish();
}
