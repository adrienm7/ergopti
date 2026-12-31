// tools/test/test-linux-start-at-login-recovery.cjs

/**
 * ==============================================================================
 * MODULE: Linux Login Startup Recovery
 * DESCRIPTION:
 * Runs install/start_at_login.sh on planted installations: what each kind
 * writes, which receipt or unit authorizes a change, what a failed step
 * restores and how the former package entry is migrated.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const {
	assertRefused,
	managed,
	plantInstallation,
	APP
} = require('./lib/linux-startup-installation.cjs');

posixOnly('Linux Login Startup Recovery', 'its cases plant links and stubs');

const cases = openCases('linux login startup recovery');
const { check, plant, finish } = cases;
const installation = (kind, name) => plantInstallation(cases, kind, name);
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

/** What each kind of installation writes. */
function writing() {
	const expected = {
		standalone: (at) => `Exec=/bin/bash "${at.launcher}" --session-start --tray`,
		former: (at) => `Exec=/bin/bash "${at.launcher}" --session-start --tray`,
		package: (at) => `Exec=/bin/bash "${at.base}/usr/bin/${APP}" --session-start --tray`,
		appimage: (at) => `Exec="${at.launcher}" --session-start --tray`,
		source: (at) => `Exec=/bin/bash "${at.driver}/install/ergopti-hotstrings" --tray`
	};
	for (const [kind, exec] of Object.entries(expected))
		check(`a ${kind} installation writes its own entry`, () => {
			const at = installation(kind);
			plant(at.manifest, `${sha256('x')}\tlinux/x\n`);
			const run = at.run('enable');
			assert.equal(run.status, 0, run.stderr);
			assert.ok(at.entry().split('\n').includes(exec(at)), at.entry());
			const receipted = fs.readFileSync(at.manifest, 'utf8');
			// Only a standalone installation is removed by its receipt.
			if (kind === 'standalone') assert.match(receipted, /\t@login\n/);
			else if (kind === 'former') assert.match(receipted, /\t@autostart\n/);
			else assert.equal(receipted, `${sha256('x')}\tlinux/x\n`);
		});
	const rightsOf = (folder) => fs.statSync(folder).mode & 0o777;
	check('the startup folder other programs share keeps its rights', () => {
		for (const [action, shared] of [
			['enable', 0o755],
			['disable', 0o750]
		]) {
			const at = installation();
			const folder = path.dirname(at.desktop);
			fs.mkdirSync(folder, { recursive: true });
			fs.chmodSync(folder, shared);
			assert.equal(at.run(action).status, 0);
			assert.equal(rightsOf(folder), shared, action);
		}
	});
	check('a startup folder not there yet is made with ordinary rights', () => {
		const at = installation();
		assert.equal(at.run('enable').status, 0);
		assert.equal(rightsOf(path.dirname(at.desktop)), 0o755);
	});
	check('the entry the package ships starts it at login', () => {
		const at = installation('package');
		plant(path.join(at.base, 'etc', 'xdg', 'autostart', `${APP}.desktop`));
		assert.equal(at.state(), 'enabled');
	});
	for (const [name, tail] of [
		['with its last newline', '\n'],
		['without a last newline', '']
	])
		check(`an entry ${name} keeps its line endings`, () => {
			const at = installation();
			const exec = `Exec=/bin/bash "${at.launcher}" --session-start --tray`;
			plant(at.desktop, `[Desktop Entry]\n${exec}${tail}`);
			assert.equal(at.run('disable').status, 0);
			assert.equal(at.entry(), `[Desktop Entry]\n${exec}\nHidden=true\nX-Ergopti-Startup=true\n`);
		});
	check('the choice is written at the end of the primary group', () => {
		const at = installation();
		const exec = `Exec=/bin/bash "${at.launcher}" --session-start --tray`;
		plant(at.desktop, `[Desktop Entry]\n${exec}\n[Desktop Action A]\nName=a\n`);
		assert.equal(at.run('disable').status, 0);
		assert.equal(
			at.entry(),
			`[Desktop Entry]\n${exec}\nHidden=true\nX-Ergopti-Startup=true\n[Desktop Action A]\nName=a\n`
		);
	});
	check('an entry spelled with spaces and no last newline is rewritten in place', () => {
		const at = installation();
		const exec = `Exec=/bin/bash "${at.launcher}" --session-start --tray`;
		plant(at.desktop, `  [Desktop Entry]  \r\n  ${exec}\r\n  Hidden=true\r\n# mine`);
		assert.equal(at.run('enable').status, 0);
		assert.equal(
			at.entry(),
			`  [Desktop Entry]  \r\n${exec}\r\n# mine\nHidden=false\nX-Ergopti-Startup=true\n`
		);
	});
}

/** A receipt that cannot authorize the change, and a unit that cannot be verified. */
function authority() {
	const row = `${sha256('x')}\tlinux/x\n`;
	for (const [name, arrange, record] of [
		['a linked receipt', (at) => fs.symlinkSync('real', at.manifest), /linked|symbolic/i],
		['a folder for a receipt', (at) => fs.mkdirSync(at.manifest), /role=receipt/]
	])
		check(`${name} stops the change`, () => {
			const at = installation();
			plant(path.join(at.manifest, '..', 'real'), row);
			arrange(at);
			const run = at.run('enable');
			assertRefused(at, run, /code=invalid-source role=receipt/);
			assert.match(run.stderr, record);
			assert.equal(/link/i.test(run.stderr), name.includes('linked'), run.stderr);
		});
	for (const body of [
		'',
		'short\tlinux/x\n',
		`${sha256('x')}\telsewhere/x\n`,
		`${sha256('x')}\tlinux/../x\n`,
		row + row
	])
		check(`the receipt ${JSON.stringify(body.slice(-24))} stops the change`, () => {
			const at = installation();
			plant(at.manifest, body);
			assertRefused(at, at.run('enable'), /code=invalid-receipt/);
			assert.equal(fs.readFileSync(at.manifest, 'utf8'), body);
		});
	const listed = { LISTED: `${APP}.service` };
	const fragment = (at) => {
		const file = path.join(at.base, 'fragment.service');
		plant(file, `[Service]\nExecStart=${at.launcher} --tray\n`);
		return file;
	};
	for (const [name, show] of [
		['two unit files', (file) => `FragmentPath=${file}\nFragmentPath=${file}\nDropInPaths=\n`],
		['no override list', (file) => `FragmentPath=${file}\n`],
		['a relative unit file', () => 'FragmentPath=fragment.service\nDropInPaths=\n']
	])
		check(`a unit systemd describes with ${name} is not disabled`, () => {
			const at = installation();
			const run = at.run('enable', { ...listed, SHOW: show(fragment(at)) });
			assertRefused(at, run, /code=foreign-unit role=unit path=/);
			assert.doesNotMatch(at.calls(), /--no-reload disable/);
			assert.ok(!fs.existsSync(at.desktop));
		});
	check('a verified unit of this installation is disabled', () => {
		const at = installation();
		const run = at.run('enable', { ...listed, FRAGMENT: fragment(at) });
		assert.equal(run.status, 0, run.stderr);
		assert.ok(at.calls().includes(`--user --no-reload disable ${APP}.service`), at.calls());
	});
	check('an unverifiable unit that is already disabled lets the change through', () => {
		const at = installation();
		const run = at.run('enable', { ...listed, SHOW_REFUSE: '1' });
		assert.equal(run.status, 0, run.stderr);
	});
	check('without a receipt, an unverifiable disabled unit blocks enabling only', () => {
		const at = installation('package');
		const env = { ...listed, SHOW_REFUSE: '1' };
		assertRefused(at, at.run('enable', env), /code=unit-unverified role=unit/);
		assert.equal(at.run('disable', env).status, 0);
	});
	check('an unverifiable unit that is not disabled stops the change', () => {
		const at = installation();
		const run = at.run('enable', { ...listed, SHOW_REFUSE: '1', UNIT_STATE: 'enabled' });
		assertRefused(at, run, /code=unit-unverified role=unit/);
	});
}

// Each program refuses the one operation named, and runs every other.
const REFUSING = (program, pattern) =>
	`case "$*" in ${pattern}) exit 1 ;; esac\nexec /usr/bin/${program} "$@"`;

/** A step that fails after the change began. */
function failures() {
	const enabled = () => {
		const at = installation();
		assert.equal(at.run('enable').status, 0);
		return at;
	};
	const refusedDisable = { LISTED: `${APP}.service`, SHOW_REFUSE: '1', UNIT_STATE: 'enabled' };
	check('a restore that fails says where the previous entry is kept', () => {
		const at = enabled();
		const before = at.entry();
		at.stub('mv', REFUSING('mv', '*.previous.*'));
		const run = at.run('disable', refusedDisable);
		assert.equal(run.status, 1, run.stderr);
		const kept = /code=rollback-failed role=recovery path=(\S+)/.exec(run.stderr)?.[1];
		assert.equal(fs.readFileSync(kept, 'utf8'), before);
		assert.doesNotMatch(run.stderr, /role=desktop/);
	});
	check('a new entry that cannot be taken back is named', () => {
		const at = installation();
		at.stub('rm', REFUSING('rm', '*.desktop'));
		const run = at.run('enable', refusedDisable);
		assert.equal(run.status, 1, run.stderr);
		assert.match(run.stderr, /code=rollback-failed role=desktop path=.*\.desktop/);
	});
	check('a receipt that cannot be restored is kept and named', () => {
		const at = installation();
		plant(at.manifest, `${sha256('x')}\tlinux/x\n`);
		at.stub('mv', REFUSING('mv', '*owned-files.previous.*'));
		const run = at.run('enable', refusedDisable);
		assert.equal(run.status, 1, run.stderr);
		assert.match(run.stderr, /role=recovery path=.*owned-files\.previous/);
	});
	check('a temporary that cannot be removed fails the change by name', () => {
		const at = enabled();
		at.stub('rm', REFUSING('rm', '*.previous.*'));
		const run = at.run('disable');
		assert.equal(run.status, 1, run.stderr);
		assert.match(run.stderr, /code=cleanup-failed role=temporary path=.*\.previous\./);
	});
	check('a snapshot that reads as binary is not rewritten', () => {
		const at = enabled();
		const before = at.entry();
		at.stub('cp', '/usr/bin/cp "$@" || exit 1\nprintf "\\0" >> "${@: -1}"');
		const run = at.run('disable');
		assert.equal(run.status, 78, run.stderr);
		assert.match(run.stderr, /code=invalid-source role=desktop/);
		assert.equal(at.entry(), before);
	});
}

/** A write that fails while an entry is rewritten. */
function failedWrites() {
	const temporaries = (at) =>
		fs.readdirSync(path.dirname(at.desktop)).filter((name) => /desktop\./.test(name));
	// The loop that rewrites an entry runs with errexit off: each write must
	// report its own failure, or a truncated entry is published.
	const anotherGroup = '# mine\n[Desktop Action A]\nName=a\n';
	for (const [written, pattern, rest] of [
		['a line it keeps', '*"# mine"*', anotherGroup],
		// The one write of three parts: the command line in its place.
		['the command line', '"%s%s%s "*', anotherGroup],
		['the choice at the end of the group', '*Hidden=*', anotherGroup],
		['the choice at the end of the entry', '*Hidden=*', '# mine\n']
	])
		check(`a failed write of ${written} keeps the previous entry`, () => {
			const at = installation();
			plant(at.desktop, managed(at.launcher, rest));
			const before = at.entry();
			const run = at.run('disable', {
				'BASH_FUNC_printf%%': `() { case "$*" in ${pattern}) return 1 ;; esac; builtin printf "$@"; }`
			});
			assert.notEqual(run.status, 0);
			assert.equal(at.entry(), before);
			assert.deepEqual(temporaries(at), []);
		});
	check('an entry with a second primary group states the choice once', () => {
		const at = installation('source');
		plant(at.desktop, managed('/gone/launcher', '[Desktop Action A]\n[Desktop Entry]\n'));
		assert.equal(at.run('enable').status, 0);
		assert.equal(
			at
				.entry()
				.split('\n')
				.filter((line) => line === 'Hidden=false').length,
			1
		);
	});
}

/** The former package name's entry. */
function migration() {
	const former = (at) => path.join(at.config, 'autostart', 'ergopti.desktop');
	const entry = (at, extra) =>
		`[Desktop Entry]\nExec=/bin/bash "${at.base}/usr/bin/ergopti" --session-start --tray\n${extra}`;
	const old = (at, extra = '') => plant(former(at), entry(at, extra));
	check('an installation that was never packaged has nothing to migrate', () => {
		const at = installation();
		assert.deepEqual([at.run('migrate').status, at.calls()], [0, '']);
		assert.ok(!fs.existsSync(at.config));
	});
	check('a disabled former entry carries its choice and goes, by name', () => {
		const at = installation('package');
		old(at, 'Hidden=true\n');
		const run = at.run('migrate');
		assert.equal(run.status, 0, run.stderr);
		assert.match(run.stderr, /code=migrated path=.*ergopti\.desktop/);
		assert.ok(!fs.existsSync(former(at)));
		assert.match(at.entry(), /^Hidden=true$/m);
	});
	check('a choice that cannot be carried keeps the former entry', () => {
		const at = installation('package');
		old(at, 'Hidden=true\n');
		plant(at.desktop, '[Desktop Entry]\nExec=/bin/true\n');
		assert.equal(at.run('migrate').status, 78);
		assert.ok(fs.existsSync(former(at)));
	});
	check('a former entry that is linked or not there is left', () => {
		const at = installation('package');
		assert.deepEqual([at.run('migrate').status, at.run('migrate').stderr], [0, '']);
		plant(`${former(at)}.real`, entry(at, ''));
		fs.symlinkSync(`${former(at)}.real`, former(at));
		assert.equal(at.run('migrate').status, 0);
		assert.ok(fs.lstatSync(former(at)).isSymbolicLink());
	});
	check('the link a package enabled takes the unit’s new name', () => {
		const at = installation('package');
		const wants = path.join(at.config, 'systemd', 'user', 'graphical-session.target.wants');
		fs.mkdirSync(wants, { recursive: true });
		fs.symlinkSync(
			'/usr/lib/systemd/user/ergopti-hotstrings.service',
			path.join(wants, 'ergopti-hotstrings.service')
		);
		assert.equal(at.run('migrate').status, 0);
		assert.deepEqual(fs.readdirSync(wants), [`${APP}.service`]);
	});
}

try {
	writing();
	authority();
	failures();
	failedWrites();
	migration();
} finally {
	finish();
}
