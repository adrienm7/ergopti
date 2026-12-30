// tools/test/shipped_shell/uninstall_admission.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Admission
 * DESCRIPTION:
 * The installations uninstall.sh refuses before it removes anything: a prefix
 * that is not one of ours, a receipt that names something else, a file or a
 * startup entry that was replaced. A refusal leaves every file as it was.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const {
	desktopExec,
	plantStandalone,
	sentence,
	systemdExec
} = require('./lib/uninstall_world.cjs');
const { SLUG } = require('./lib/product_names.cjs');

linuxOnly('Linux Uninstall Admission');

const cases = openCases('linux uninstall admission');
const { check, plant, finish } = cases;

/** The way a record spells a path. */
const spelled = (file) =>
	spawnSync('bash', ['-c', 'printf %q "$1"', 'x', file], { encoding: 'utf8' }).stdout;
const invalidSource = (file) => `[uninstall] code=invalid-source path=${spelled(file)}\n`;

/**
 * A case both --check and --yes refuse with one status and one text.
 * @param {string} name What the case shows.
 * @param {Function} arrange Changes the installation; may return `env` and `args`.
 * @param {string|Function} said What stderr holds, or what makes it from the installation.
 * @param {number} [status] The exit status.
 */
const refused = (name, arrange, said, status = 1) =>
	check(name, () => {
		const at = plantStandalone(cases);
		const { env, prefix = at.prefix } = arrange(at) || {};
		const before = at.files();
		for (const action of ['--check', '--yes']) {
			const run = at.spawn(['--prefix', prefix, action], env);
			assert.equal(run.stderr, typeof said === 'function' ? said(at) : said);
			assert.deepEqual([run.status, run.stdout], [status, '']);
			assert.deepEqual(at.files(), before);
		}
	});

/** An installation --check accepts. */
const accepted = (name, arrange) =>
	check(name, () => {
		const at = plantStandalone(cases);
		const { env } = arrange(at) || {};
		const run = at.run(['--check'], env);
		assert.deepEqual([run.status, run.stderr], [0, '']);
	});

/** The folder of the user's settings may be a link, or missing, but not something else. */
function configurationFolders() {
	const other = (at) => path.join(at.base, 'settings');
	const env = (folder) => ({ env: { XDG_CONFIG_HOME: folder } });
	refused(
		'a file in the place of the settings folder is refused',
		(at) => {
			plant(other(at));
			return env(other(at));
		},
		(at) => invalidSource(other(at))
	);
	refused(
		'a settings folder below a file is refused',
		(at) => {
			plant(other(at));
			return env(path.join(other(at), 'below'));
		},
		(at) => invalidSource(path.join(other(at), 'below'))
	);
	refused(
		'a settings folder that is a dangling link is refused',
		(at) => {
			fs.symlinkSync('nowhere', other(at));
			return env(other(at));
		},
		(at) => invalidSource(other(at))
	);
	check('a settings folder that may not be entered is refused', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(other(at), { mode: 0 });
		const run = at.run(['--check'], { XDG_CONFIG_HOME: other(at) });
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(invalidSource(other(at))), run.stderr);
	});
	accepted('a settings folder that does not exist is no obstacle', () =>
		env('/absent-folder/two/three')
	);
	check('the entries are looked for behind a linked settings folder', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(path.join(other(at), 'deep'), { recursive: true });
		const alias = path.join(at.base, 'alias');
		fs.symlinkSync(other(at), alias);
		plant(path.join(other(at), 'deep', 'autostart', `${SLUG}-standalone.desktop`), 'Exec=x\n');
		const run = at.run(['--check'], { XDG_CONFIG_HOME: path.join(alias, 'deep') });
		const entry = path.join(other(at), 'deep', 'autostart', `${SLUG}-standalone.desktop`);
		assert.deepEqual([run.status, run.stderr], [1, sentence('foreign_startup_entry', entry)]);
	});
}

/** The prefix must hold a complete installation of ours. */
function prefixes() {
	refused(
		'a prefix that does not exist is refused',
		() => ({ prefix: '/absent-folder' }),
		sentence('prefix_missing')
	);
	for (const prefix of ['/', '/usr', '/usr/local'])
		refused(
			`the system folder ${prefix} is refused`,
			() => ({ prefix }),
			sentence('system_prefix')
		);
	const incomplete = (name, arrange) => refused(name, arrange, sentence('incomplete_installation'));
	const replaceByLink = (file) => {
		fs.renameSync(file, `${file}.real`);
		fs.symlinkSync(`${file}.real`, file);
	};
	incomplete('a linked library is refused', (at) => replaceByLink(at.library));
	incomplete('a linked launcher is refused', (at) => replaceByLink(at.wrapper));
	incomplete('an installation without its driver is refused', (at) => fs.rmSync(at.lua));
	incomplete('an installation without its texts is refused', (at) => fs.rmSync(at.locale));
	incomplete('an installation without its launcher is refused', (at) => fs.rmSync(at.wrapper));
	refused(
		'a library reached through a link is refused',
		(at) => replaceByLink(path.join(at.prefix, 'lib')),
		sentence('symlink_in_path')
	);
	const launcher = (name, lines, own) => {
		const text = (at) => `#!/bin/bash\n${lines(at).join('\n')}\n`;
		const arrange = (at) => {
			fs.writeFileSync(at.wrapper, text(at));
			at.record();
		};
		if (own) accepted(name, arrange);
		else refused(name, arrange, sentence('foreign_launcher'));
	};
	const INNER = 'exec bash "${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"';
	const SERVICE = 'exec bash "${DRIVER_ROOT}/install/launch.sh" --service "$@"';
	const DIRECT = 'exec luajit "${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"';
	const root = (at) => `INSTALL_ROOT=${at.quotedLibrary}`;
	const driver = (at) => `DRIVER_ROOT=${at.quotedLibrary}/linux`;
	const literal = (at) => `DRIVER_ROOT="${at.library}/linux"`;
	launcher('a launcher naming the library alone is foreign', (at) => [root(at)]);
	launcher('a launcher naming no library is foreign', () => ['INSTALL_ROOT=/other', INNER]);
	launcher('a launcher naming the driver alone is foreign', (at) => [driver(at)]);
	launcher('a former launcher naming no driver is foreign', () => ['DRIVER_ROOT=/other', SERVICE]);
	launcher('a launcher of the service is ours', (at) => [driver(at), SERVICE], true);
	launcher('a launcher of the former driver is ours', (at) => [literal(at), DIRECT], true);
	launcher('a direct launcher is ours', (at) => [driver(at), DIRECT], true);
	accepted('the former command is still found', (at) => {
		fs.renameSync(at.wrapper, path.join(at.prefix, 'bin', 'ergopti-hotstrings'));
	});
	refused(
		'a dangling link in the place of the command is not looked past',
		(at) => {
			fs.renameSync(at.wrapper, path.join(at.prefix, 'bin', 'ergopti-hotstrings'));
			fs.symlinkSync('nowhere', at.wrapper);
		},
		sentence('incomplete_installation')
	);
}

/** A source checkout is never removed. */
function checkouts() {
	refused(
		'a checkout inside the library is refused',
		(at) => plant(path.join(at.library, 'deep', '.git')),
		sentence('source_checkout')
	);
	for (const [name, arrange] of [
		['a checkout around the prefix', (at) => fs.mkdirSync(path.join(at.home, '.git'))],
		['a checkout of the prefix itself', (at) => plant(path.join(at.prefix, '.git'))],
		['a dangling checkout link', (at) => fs.symlinkSync('nowhere', path.join(at.prefix, '.git'))]
	])
		refused(`${name} is refused`, arrange, sentence('inside_source_checkout'));
	refused(
		'a library that cannot be searched whole is refused',
		(at) => at.stub('find', 'exit 1'),
		(at) => `[uninstall] code=scan-refused role=library path=${spelled(at.library)}\n`
	);
}

/** The receipt lists what may be removed, and nothing outside. */
function receipts() {
	const ROW = 'f'.repeat(64);
	const missing = (name, arrange) => refused(name, arrange, sentence('manifest_missing'));
	missing('an installation without a receipt is refused', (at) => fs.rmSync(at.receipt));
	missing('an empty receipt is refused', (at) => fs.writeFileSync(at.receipt, ''));
	missing('a linked receipt is refused', (at) => {
		fs.renameSync(at.receipt, `${at.receipt}.real`);
		fs.symlinkSync(`${at.receipt}.real`, at.receipt);
	});
	const row = (name, text, said) => {
		refused(`${name} is refused`, (at) => at.record(`${text}\n`), sentence(said));
		refused(
			`${name} is refused on a last line without its end`,
			(at) => at.record(text),
			sentence(said)
		);
	};
	row('a digest that is too short', `${ROW.slice(1)}\tlinux/x`, 'invalid_digest');
	row('a digest in capitals', `${ROW.toUpperCase()}\tlinux/x`, 'invalid_digest');
	row('a row without a digest', '\tlinux/x', 'invalid_digest');
	row('a row without a path', ROW, 'invalid_path');
	for (const file of ['lib/x', '/etc/passwd', '@other', 'bin/other'])
		row(`the path « ${file} »`, `${ROW}\t${file}`, 'invalid_path');
	for (const file of [
		'linux/../../x',
		'linux/./x',
		'linux//x',
		'linux/a\\b',
		'linux/..',
		'_shared/../x'
	])
		row(`the path « ${file} »`, `${ROW}\t${file}`, 'unsafe_path');
	row('a path listed twice', `${ROW}\tlinux/ergopti_hotstrings.lua`, 'duplicate_path');
	accepted('a listed file that is already gone is no obstacle', (at) =>
		at.record(`${ROW}\tlinux/gone/deeper.lua\n${ROW}\t@unit\n${ROW}\t@autostart\n`)
	);
	const replaced = (name, arrange) => refused(name, arrange, sentence('owned_file_replaced'));
	const listed = (at, name) => {
		const file = path.join(at.driver, ...name.split('/'));
		at.own(`linux/${name}`, file);
		return file;
	};
	replaced('a listed file replaced by a link is refused', (at) => {
		const file = listed(at, 'more.lua');
		fs.renameSync(file, `${file}.real`);
		fs.symlinkSync(`${file}.real`, file);
	});
	replaced('a listed file replaced by a folder is refused', (at) => {
		const file = listed(at, 'more.lua');
		fs.rmSync(file);
		fs.mkdirSync(file);
	});
	replaced('a listed file in a folder replaced by a link is refused', (at) => {
		const folder = path.dirname(listed(at, 'deep/more.lua'));
		fs.renameSync(folder, path.join(at.home, 'elsewhere'));
		fs.symlinkSync(path.join(at.home, 'elsewhere'), folder);
	});
	check('a listed file that cannot be read stops the removal', () => {
		const at = plantStandalone(cases);
		fs.chmodSync(listed(at, 'more.lua'), 0);
		const run = at.run();
		assert.equal(run.status, 1);
		assert.match(run.stderr, /^sha256sum: .*Permission denied\n$/);
		assert.ok(fs.existsSync(at.lua));
	});
	refused(
		'a listed file in a folder that may not be entered is refused',
		(at) => {
			at.own('@unit', at.formerUnit, systemdExec(at.wrapper));
			// The folder answers no question about what it holds.
			at.stub('find', 'case "$*" in *-maxdepth*) exit 7 ;; esac; exec find "$@"');
			fs.renameSync(path.dirname(at.formerUnit), path.join(at.config, 'systemd', 'other'));
			fs.mkdirSync(path.dirname(at.formerUnit));
		},
		(at) => invalidSource(at.formerUnit),
		7
	);
}

/** Startup entries: only those that start this very installation. */
function startupEntries() {
	const NAMES = ['unit', 'formerUnit', 'login', 'formerLogin'];
	const ROWS = {
		unit: '@service',
		formerUnit: '@unit',
		login: '@login',
		formerLogin: '@autostart'
	};
	const own = (at, key, text) => at.own(ROWS[key], at[key], text);
	for (const key of NAMES) {
		refused(
			`the foreign ${key} is refused`,
			(at) => own(at, key, 'Exec=/bin/other --tray\n'),
			(at) => sentence('foreign_startup_entry', at[key])
		);
		refused(
			`the linked ${key} is refused`,
			(at) => {
				plant(`${at[key]}.real`, `Exec=${at.wrapper} --tray\n`);
				fs.symlinkSync(`${at[key]}.real`, at[key]);
			},
			(at) => invalidSource(at[key])
		);
		refused(
			`a folder in the place of the ${key} is refused`,
			(at) => fs.mkdirSync(at[key], { recursive: true }),
			(at) => invalidSource(at[key])
		);
		refused(
			`the ${key} in a linked folder is refused`,
			(at) => {
				const folder = path.dirname(at[key]);
				plant(
					path.join(at.home, 'elsewhere', path.basename(at[key])),
					`Exec=${at.wrapper} --tray\n`
				);
				fs.mkdirSync(path.dirname(folder), { recursive: true });
				fs.symlinkSync(path.join(at.home, 'elsewhere'), folder);
			},
			// The former entry of the folder is looked for first.
			(at) => invalidSource(at[key.endsWith('nit') ? 'formerUnit' : 'formerLogin'])
		);
	}
	for (const [name, text] of [
		['a former spelling', (at) => `Exec=${at.wrapper} --tray\n`],
		['the desktop spelling', (at) => desktopExec(at.wrapper)],
		['the service spelling', (at) => systemdExec(at.wrapper)],
		['the former command', (at) => desktopExec(path.join(at.prefix, 'bin', 'ergopti-hotstrings'))]
	])
		accepted(`an entry in ${name} is ours`, (at) => own(at, 'unit', text(at)));
	refused(
		'a line that only begins like ours is foreign',
		(at) => own(at, 'login', `${desktopExec(at.wrapper).trim()} --more\n`),
		(at) => sentence('foreign_startup_entry', at.login)
	);
	accepted('a login entry the receipt does not list may be there', (at) =>
		plant(at.login, desktopExec(at.wrapper))
	);
	for (const key of ['unit', 'formerUnit']) {
		refused(
			`the ${key} without a row is refused`,
			(at) => plant(at[key], systemdExec(at.wrapper)),
			sentence('service_refused')
		);
		refused(
			`the ${key} changed since the installation is refused`,
			(at) => {
				own(at, key, systemdExec(at.wrapper));
				fs.appendFileSync(at[key], 'Environment=X=1\n');
			},
			sentence('service_refused')
		);
	}
}

function startupFolders() {
	check('an entry in a folder that cannot be listed is refused with its status', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(path.dirname(at.unit), { recursive: true });
		at.stub('find', 'case "$*" in *-maxdepth*) find "$@"; exit 9 ;; esac; exec find "$@"');
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stderr], [9, invalidSource(at.formerUnit)]);
	});
	check('an entry in a folder that may not be entered is refused', () => {
		const at = plantStandalone(cases);
		plant(at.formerUnit, systemdExec(at.wrapper));
		const folder = path.join(at.config, 'systemd');
		fs.chmodSync(folder, 0o600);
		try {
			const run = at.run(['--check']);
			assert.deepEqual([run.status, run.stderr], [1, invalidSource(at.formerUnit)]);
		} finally {
			fs.chmodSync(folder, 0o755);
		}
	});
}

try {
	configurationFolders();
	prefixes();
	checkouts();
	receipts();
	startupEntries();
	startupFolders();
} finally {
	finish();
}
