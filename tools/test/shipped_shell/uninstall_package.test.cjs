// tools/test/shipped_shell/uninstall_package.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Of A Package And Of Personal Data
 * DESCRIPTION:
 * uninstall.sh leaves an installation of apt, rpm or pacman to its package manager
 * alone. The menu's « erase everything » erases only the folders of the
 * application, only after a removal that succeeded, and names what is left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const {
	APP,
	desktopExec,
	plantPackage,
	plantStandalone,
	sentence
} = require('./lib/uninstall_world.cjs');
const { DISPLAY } = require('./lib/product_names.cjs');

linuxOnly('Linux Uninstall Package');

const cases = openCases('linux uninstall package');
const { check, plant, finish } = cases;
const GUI = ['--gui', 'The title', 'The body', 'Install {1} first'];

/** Each package manager: who owns the script, how it answers, what removes the package. */
const MANAGERS = {
	dpkg: {
		query: 'dpkg-query',
		asks: (at) => ['-S', at.script],
		owner: (at, name) => `echo ${quote(`${name}: ${at.script}`)}`,
		removes: ['/usr/bin/apt-get', 'remove', '-y', APP]
	},
	rpm: {
		query: 'rpm',
		asks: (at) => ['-qf', '--qf', '%{NAME}', at.script],
		owner: (_at, name) => `printf ${name}`,
		removes: ['/usr/bin/rpm', '-e', APP]
	},
	pacman: {
		query: 'pacman',
		asks: (at) => ['-Qoq', '--', at.script],
		owner: (_at, name) => `echo ${name}`,
		removes: ['/usr/bin/pacman', '-R', '--noconfirm', APP]
	}
};

/** The entry the menu of a package writes. */
const entry = (hidden) =>
	`[Desktop Entry]\nType=Application\nName=${DISPLAY}\n${desktopExec(`/usr/bin/${APP}`)}Terminal=false\nHidden=${hidden}\nX-Ergopti-Startup=true\n`;

/** A package of one manager, whose removal is recorded. */
function plantOwned(kind, name = APP) {
	const at = plantPackage(cases);
	at.stub(MANAGERS[kind].query, MANAGERS[kind].owner(at, name));
	at.stub('pkexec', 'exit 0');
	at.stub('apt-get', 'exit 99');
	plant(at.entry, entry(false));
	return at;
}

const kept = (name, arrange) =>
	check(name, () => {
		const at = plantOwned('dpkg');
		arrange(at);
		const before = fs.lstatSync(at.entry, { throwIfNoEntry: false })?.ino;
		const run = at.spawn(['--yes']);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.equal(fs.lstatSync(at.entry, { throwIfNoEntry: false })?.ino, before);
	});

function packages() {
	for (const [kind, manager] of Object.entries(MANAGERS)) {
		check(`${kind} removes its own package, and the login entry goes with it`, () => {
			const at = plantOwned(kind);
			const run = at.spawn(['--yes']);
			assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
			assert.deepEqual(at.calls(manager.query), [manager.asks(at)]);
			assert.deepEqual(at.calls('pkexec'), [manager.removes]);
			assert.ok(!fs.existsSync(at.entry));
			assert.ok(fs.existsSync(at.script), 'the files of the package are left to it');
		});
		check(`a check of a ${kind} package asks for no right`, () => {
			const at = plantOwned(kind);
			const run = at.spawn(['--check']);
			assert.deepEqual([run.status, run.stderr, at.calls('pkexec')], [0, '', []]);
			assert.ok(fs.existsSync(at.entry));
		});
		check(`a refused ${kind} removal keeps the login entry`, () => {
			const at = plantOwned(kind);
			at.stub('pkexec', 'exit 126');
			assert.equal(at.spawn(['--yes']).status, 126);
			assert.ok(fs.existsSync(at.entry));
		});
		check(`a script ${kind} gives to another package is not removed`, () => {
			const at = plantOwned(kind, 'other');
			const run = at.spawn(['--yes']);
			assert.deepEqual([run.status, run.stderr], [1, sentence('no_package_owner')]);
			assert.deepEqual(at.calls('pkexec'), []);
			assert.ok(fs.existsSync(at.entry));
		});
	}
	for (const kind of ['rpm', 'pacman'])
		check(`a ${kind} that fails is not believed`, () => {
			const at = plantOwned(kind);
			at.stub(MANAGERS[kind].query, `${MANAGERS[kind].owner(at, APP)}; exit 1`);
			const run = at.spawn(['--yes']);
			assert.deepEqual([run.status, run.stderr], [1, sentence('no_package_owner')]);
			assert.deepEqual(at.calls('pkexec'), []);
		});
	check('a script no package manager knows is not removed', () => {
		const at = plantPackage(cases);
		at.stub('pkexec', 'exit 0');
		const run = at.spawn(['--yes']);
		assert.deepEqual([run.status, run.stderr], [1, sentence('no_package_owner')]);
		assert.deepEqual(at.calls('pkexec'), []);
	});
	check('a missing apt is named to a script and in the dialog', () => {
		const at = plantOwned('dpkg');
		fs.rmSync(path.join(at.tools, 'apt-get'));
		plant(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
		at.stub('luajit', 'exit 0');
		const run = at.spawn(['--yes', ...GUI]);
		assert.deepEqual([run.status, run.stderr], [69, 'missing-program apt-get\n']);
		assert.equal(at.calls('luajit')[0].at(-1), '--text=Install apt-get first');
		assert.deepEqual(at.calls('pkexec'), []);
	});
	check('another failure keeps the text of the menu', () => {
		const at = plantOwned('dpkg');
		at.stub('pkexec', 'exit 69');
		plant(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
		at.stub('luajit', 'exit 0');
		assert.equal(at.spawn(['--yes', ...GUI]).status, 69);
		assert.equal(at.calls('luajit')[0].at(-1), '--text=The body');
	});
	kept('a login entry the user changed stays', (at) => fs.appendFileSync(at.entry, 'X=1\n'));
	kept('no login entry is no obstacle', (at) => fs.rmSync(at.entry));
	kept('a linked login entry stays', (at) => {
		fs.renameSync(at.entry, `${at.entry}.real`);
		fs.symlinkSync(`${at.entry}.real`, at.entry);
	});
	check('a login entry turned off by the menu goes too', () => {
		const at = plantOwned('dpkg');
		plant(at.entry, entry(true));
		assert.equal(at.spawn(['--yes']).status, 0);
		assert.ok(!fs.existsSync(at.entry));
	});
}

function packageEntries() {
	check('a login entry that cannot be read is told', () => {
		const at = plantOwned('dpkg');
		fs.chmodSync(at.entry, 0);
		assert.equal(at.spawn(['--yes']).status, 1);
		assert.ok(fs.existsSync(at.entry));
	});
	check('a login entry whose command cannot be spelled is told, and stays', () => {
		const at = plantOwned('dpkg');
		const run = at.spawn(['--yes'], {
			'BASH_FUNC_printf%%':
				'() { [ "${FUNCNAME[1]:-}" != ergopti_desktop_exec ] || return 7; builtin printf "$@"; }'
		});
		assert.equal(run.status, 1);
		assert.ok(fs.existsSync(at.entry));
	});
	check('a login entry that cannot be compared is told', () => {
		const at = plantOwned('dpkg');
		at.stub('sha256sum');
		at.hook('sha256sum', 'exit 1', 2);
		assert.equal(at.spawn(['--yes']).status, 1);
		assert.ok(fs.existsSync(at.entry));
	});
}

const names = `Ergopti:${APP}`;
/** An installation and one folder of the application to erase. */
function plantData() {
	const at = plantStandalone(cases);
	at.data = path.join(at.config, APP);
	plant(path.join(at.data, 'deep', 'settings.toml'), 'mine\n');
	at.stub('secret-tool', 'exit 0');
	at.erase = (folders, more = []) =>
		at.run([
			'--yes',
			...folders.flatMap((folder) => ['--erase-data', folder]),
			...['--erase-names', names, ...more]
		]);
	return at;
}
const left = (folder) =>
	new RegExp(`^\\[uninstall\\] code=erase-incomplete path=.*${path.basename(folder)}\n$`);
const refused = (name, make) =>
	check(name, () => {
		const at = plantData();
		const { folder, keep } = make(at);
		const other = path.join(at.home, 'data', APP);
		plant(path.join(other, 'metrics.db'));
		const run = at.erase([folder, other]);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /^\[uninstall\] code=erase-incomplete path=[^\n]*\n$/);
		assert.ok(fs.existsSync(keep), 'it is still there');
		assert.ok(!fs.existsSync(other), 'the other folder goes all the same');
		assert.ok(!fs.existsSync(at.lua), 'the application is gone');
	});
const settings = (at) => path.join(at.data, 'deep', 'settings.toml');

/** The folders of the user, erased on request alone. */
function erasure() {
	check('the named folders and the stored keys go once the application is gone', () => {
		const at = plantData();
		const former = path.join(at.home, 'data', 'Ergopti');
		plant(path.join(former, 'metrics.db'));
		const absent = path.join(at.home, 'absent', APP);
		at.stub('secret-tool', `[ ! -e ${quote(at.lua)} ]`);
		const run = at.erase([at.data, former, absent], ['--erase-secrets', 'service', 'ergopti']);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(!fs.existsSync(at.data) && !fs.existsSync(former));
		assert.deepEqual(at.calls('secret-tool'), [['clear', 'service', 'ergopti']]);
	});
	check('without the request everything of the user stays', () => {
		const at = plantData();
		assert.equal(at.run(['--yes', '--erase-names', names]).status, 0);
		assert.ok(fs.existsSync(at.data));
		assert.deepEqual(at.calls('secret-tool'), []);
	});
	check('a check erases nothing', () => {
		const at = plantData();
		const args = ['--check', '--erase-data', at.data, '--erase-names', names];
		assert.equal(at.run(args).status, 0);
		assert.ok(fs.existsSync(at.data));
	});
	check('a removal that failed erases nothing', () => {
		const at = plantData();
		at.stub('flock', 'exit 1');
		assert.equal(at.erase([at.data], ['--erase-secrets', 'service', 'ergopti']).status, 75);
		assert.ok(fs.existsSync(at.data));
		assert.deepEqual(at.calls('secret-tool'), []);
	});
	refused('a folder of another name is named and kept', (at) => {
		const keep = path.join(at.home, 'documents', 'keep');
		plant(keep);
		return { folder: path.dirname(keep), keep };
	});
	for (const [name, folder] of [
		['with « .. »', (at) => `${at.data}/deep/../../${APP}`],
		['with « . »', (at) => `${path.dirname(at.data)}/./${APP}`],
		['with « // »', (at) => `${path.dirname(at.data)}//${APP}`],
		['ending with a slash', (at) => `${at.data}/`]
	])
		refused(`a path ${name} is named and kept`, (at) => ({
			folder: folder(at),
			keep: settings(at)
		}));
	refused('a link is named and kept, with what it leads to', (at) => {
		const folder = path.join(at.home, 'linked', APP);
		fs.mkdirSync(path.dirname(folder));
		fs.symlinkSync(at.data, folder);
		return { folder, keep: settings(at) };
	});
	refused('a file is named and kept', (at) => {
		const folder = path.join(at.home, 'filed', APP);
		plant(folder);
		return { folder, keep: folder };
	});
	refused('a dangling link is named', (at) => {
		const folder = path.join(at.home, 'dangling', APP);
		fs.mkdirSync(path.dirname(folder));
		fs.symlinkSync('nowhere', folder);
		return { folder, keep: settings(at) };
	});
	check('the home of the user is never erased, whatever its name', () => {
		const at = plantData();
		const home = path.join(at.home, 'house', APP);
		plant(path.join(home, 'keep'));
		const args = ['--yes', '--erase-data', home, '--erase-names', names];
		const run = at.run(args, { HOME: home, XDG_CONFIG_HOME: at.config });
		assert.equal(run.status, 1);
		assert.match(run.stderr, left(home));
		assert.ok(fs.existsSync(path.join(home, 'keep')));
	});
}

function erasureFailures() {
	check('a folder of another account is never erased', () => {
		const at = plantData();
		at.stub('rm', '[ "$1" = -rf ] && [ "${@: -1}" = /etc ] || exec rm "$@"');
		const run = at.run(['--yes', '--erase-data', '/etc', '--erase-names', 'etc']);
		assert.equal(run.status, 1);
		assert.match(run.stderr, left('/etc'));
		assert.ok(!at.calls('rm').some((args) => args.includes('/etc')));
	});
	check('a folder that holds this very script is never erased', () => {
		const at = plantData();
		const run = at.run(
			['--yes', '--erase-data', at.home, '--erase-names', path.basename(at.home)],
			{
				HOME: path.join(at.base, 'other'),
				XDG_CONFIG_HOME: at.config
			}
		);
		assert.equal(run.status, 1);
		assert.match(run.stderr, left(at.home));
		assert.ok(fs.existsSync(settings(at)));
	});
	check('a folder that resists is named, in the dialog too', () => {
		const at = plantData();
		at.stub(
			'rm',
			'case "$1" in -rf) case "${@: -1}" in *settings*|*/.config/*) exit 1 ;; esac ;; esac; exec rm "$@"'
		);
		plant(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
		at.stub('luajit', 'exit 0');
		const run = at.erase([at.data], [...GUI, '--erase-incomplete', 'Left: {1}']);
		assert.equal(run.status, 1);
		assert.match(run.stderr, left(at.data));
		assert.equal(at.calls('luajit')[0].at(-1), `--text=Left: ${at.data}`);
	});
	check('a key that stays is named', () => {
		const at = plantData();
		at.stub('secret-tool', 'exit 1');
		const run = at.erase([at.data], ['--erase-secrets', 'service', 'ergopti']);
		assert.deepEqual(
			[run.status, run.stderr],
			[1, '[uninstall] code=erase-incomplete path=service=ergopti\n']
		);
		assert.ok(!fs.existsSync(at.data));
	});
	check('without a secret service no key was ever stored', () => {
		const at = plantData();
		fs.rmSync(path.join(at.tools, 'secret-tool'));
		const run = at.erase([at.data], ['--erase-secrets', 'service', 'ergopti']);
		assert.deepEqual([run.status, run.stderr], [0, '']);
	});
}

try {
	packages();
	packageEntries();
	erasure();
	erasureFailures();
} finally {
	finish();
}
