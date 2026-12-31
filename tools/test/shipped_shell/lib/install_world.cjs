// tools/test/shipped_shell/lib/install_world.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install World
 * DESCRIPTION:
 * Plants a small release bundle, or a small source checkout, and runs the real
 * install.sh of the driver from it. The PATH holds the plain tools the script
 * needs and stand-ins, nothing else of this host: the package manager is played,
 * and a capability exists only once its package was asked for or the case gave it.
 *
 * The helpers with an effect outside the prefix (permissions, startup, focus,
 * former names) are stand-ins that note how they were called; those that decide
 * what is copied and owned are the real ones.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const { appPath } = require('../../../lib/paths.cjs');
const { rel } = require('../../../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { openStandIns, quote } = require('./moved_script.cjs');
const { filesBelow } = require('./planted_files.cjs');
const { SLUG } = require('./product_names.cjs');

/** Where the layouts are, in a checkout and in what is installed. */
const REGISTRY = rel('layouts.registry');

// The rights of what is planted and installed must not depend on who runs the test.
process.umask(0o022);

const LINUX = appPath('linux');
const COMMON = appPath('linux', '..', 'common');
const REAL_HELPERS = [
	...['messages.sh', 'config_home.sh', 'layout_registry.sh', 'xkb_helpers.sh', 'ownership.sh'],
	...['ownership_schema.sh', 'native_source_build.sh', 'canonical_packs.sh'],
	...['standalone_launcher.sh', 'startup/desktop_entry.sh']
];
const PLAYED_HELPERS = {
	'install/setup_permissions.sh': 'setup_permissions',
	'install/compositor_focus.sh': 'compositor_focus',
	'install/start_at_login.sh': 'start_at_login',
	'install/startup/public_names.sh': 'public_names'
};
const PROGRAMS = [
	...['basename', 'bash', 'cat', 'chmod', 'cp', 'dd', 'dirname', 'env', 'find', 'grep', 'install'],
	...['ln', 'mkdir', 'mktemp', 'mv', 'rm', 'rmdir', 'sed', 'sha256sum', 'sort', 'stat'],
	...['tar', 'tr']
];
/** The commands the installer checks for, in its order. */
const COMMANDS = [
	...['luajit', 'notify-send', 'secret-tool', 'sqlite3', 'openssl', 'sha256sum'],
	...['xdg-open', 'xkbcli', 'xclip', 'wl-copy']
];
/** The libraries it loads through LuaJIT, in its order. */
const LIBRARIES = [
	...['libatspi.so.0', 'libxkbcommon.so.0', 'libxkbcommon-x11.so.0'],
	...['libX11.so.6', 'libX11-xcb.so.1']
];
/** What LuaJIT answers for, apart from the libraries. */
const MODULES = ['tray', 'webkit', 'lfs', 'posix', 'lgi', 'network', 'digest', 'bytecode'];
const MANAGERS = ['apt-get', 'zypper', 'dnf', 'pacman', 'xbps-install', 'apk'];
const NATIVE = 'libergopti_archive_publication.so';
const RECEIPT = '.ergopti-owned-files';

const digestOf = (file) => createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const catalogue = new Map(
	fs
		.readFileSync(path.join(LINUX, '_generated', 'shell_messages', 'en.msg'), 'utf8')
		.split('\n')
		.filter((line) => /^[a-z]/.test(line))
		.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
);

/** One English sentence of the catalogue, its places filled. */
function text(name, ...values) {
	if (!catalogue.has(name)) throw new Error(`no message ${name}`);
	return catalogue.get(name).replace(/\{(\d)\}/g, (_, at) => values[at - 1]);
}
const title = (name, ...values) => `=== ${text(name, ...values)} ===`;

/** LuaJIT, answering for what the case holds. */
const LUAJIT = (have) =>
	[
		'code="$*"',
		'case "$code" in',
		'	*"ffi.load(\'"*) name="${code##*ffi.load(\\\'}"; name="${name%%\\\'*}" ;;',
		'	*appindicator*) name=tray ;;',
		'	*WebKit2*) name=webkit ;;',
		'	*"require(\'"*"\')"*) name="${code##*require(\\\'}"; name="${name%%\\\'*}" ;;',
		'	*runtime_probe.lua*) name=network ;;',
		'	*digest_probe.lua*) name=digest ;;',
		'	*compile_bytecode.lua*) name=bytecode ;;',
		'	*) name=unknown ;;',
		'esac',
		`echo "noise of $name"; echo "noise of $name" >&2`,
		`[ -e ${quote(have)}/"$name" ]`
	].join('\n');

/** The parts a driver tree carries in both layouts. */
function plantDriver(plant, driver, common) {
	plant(path.join(driver, 'install.sh'), fs.readFileSync(path.join(LINUX, 'install.sh'), 'utf8'));
	for (const name of REAL_HELPERS)
		plant(
			path.join(driver, 'install', name),
			fs.readFileSync(path.join(LINUX, 'install', name), 'utf8')
		);
	const folder = 'core/fs/engine/common_folder.sh';
	plant(path.join(driver, folder), fs.readFileSync(path.join(LINUX, folder), 'utf8'));
	const messages = '_generated/shell_messages/en.msg';
	plant(path.join(driver, messages), fs.readFileSync(path.join(LINUX, messages), 'utf8'));
	plant(path.join(driver, 'ergopti_hotstrings.lua'));
	plant(path.join(driver, `${SLUG}.service`), '[Service]\nExecStart=%h/x --tray\nRestart=no\n');
	plant(path.join(driver, 'deep', 'module.lua'));
	const hosts = 'core/text/data/identifiers.sh';
	plant(path.join(common, hosts), fs.readFileSync(path.join(COMMON, hosts), 'utf8'));
	plant(path.join(common, 'core', 'i18n', 'data', 'locales', 'en.json'), '{}\n');
	plant(path.join(common, 'hotstrings', 'data', 'catalogue', 'pack.toml'));
}

/** What a release bundle carries beside, and a checkout keeps in other folders. */
function plantBundleParts(plant, driver) {
	plant(path.join(driver, 'bin', NATIVE), 'released helper\n');
	plant(path.join(driver, REGISTRY, 'index.json'));
	for (const file of [
		...['key_sym.json', 'xkb_symbols.txt', 'xkb_types.txt'].map((n) => `xkb_generation/data/${n}`),
		...['user_layout_installer.py', 'layout_package.py', 'desktop_activation.py'].map(
			(name) => `xkb_installation/${name}`
		),
		...[
			...['install.sh', 'detect_installation_method.sh', 'xkb_files_installer_clean.py'],
			...['xkb_files_installer_legacy.py', 'layout_package.py', 'desktop_activation.py']
		].map((name) => `xkb_system/xkb_installation/${name}`)
	])
		plant(path.join(driver, file));
}

/** The folders and the tools a source checkout installs from. */
function plantCheckoutParts(plant, root, driver) {
	for (const name of ['archive_publication.c', 'archive_publication.h'])
		plant(path.join(driver, 'updater', 'native', name));
	plant(path.join(driver, 'install', 'build_native_luv.sh'), 'exec build_native_luv "$@"\n');
	plant(
		path.join(root, rel('tools.build'), 'build-linux-native-output.sh'),
		'exec build_native_output "$@"\n'
	);
	plant(
		path.join(root, rel('tools.build'), 'write_build_stamp.sh'),
		'exec write_build_stamp "$@"\n'
	);
	plant(path.join(root, REGISTRY, 'index.json'));
	plant(path.join(root, REGISTRY, 'deep/one.json'));
	const folders = { LINUX: 'l', LINUX_XKB_GENERATION: 'g', LINUX_XKB_INSTALLATION: 'i' };
	plant(
		path.join(root, rel('tools.lib', '_generated', 'paths.env')),
		Object.entries(folders)
			.map(([key, folder]) => `P_ERGOPTI_${key}=${folder}\n`)
			.join('')
	);
	for (const file of [
		...['g/data/key_sym.json', 'g/data/xkb_symbols.txt', 'g/data/xkb_types.txt'],
		...['install.sh', 'detect_installation_method.sh', 'xkb_files_installer_clean.py'].map(
			(name) => `i/${name}`
		),
		...['xkb_files_installer_legacy.py', 'layout_package.py', 'desktop_activation.py'].map(
			(name) => `i/${name}`
		),
		...['i/user_layout_installer.py', 'l/v1/a.xkb', 'l/v1/a.XCompose', 'l/v1/xkb_types.txt']
	])
		plant(path.join(root, file));
}

/** The stand-ins of the case: programs, helpers and the package manager. */
function plantPrograms(at, programs) {
	const have = path.join(at.base, 'have');
	const ready = path.join(at.base, 'ready');
	const packages = path.join(at.base, 'packages');
	for (const folder of [have, ready, packages]) fs.mkdirSync(folder);
	const PATH = `PATH=${quote(`${at.tools}:${programs}`)}`;
	at.stub('id', 'echo "${TEST_UID-1000}"');
	at.stub('sudo', `${PATH} exec "$@"`);
	at.stub('pkexec', `${PATH} exec "$@"`);
	at.stub('cc', 'exit 0');
	for (const name of [...COMMANDS, 'curl']) at.stub(name, 'exit 0');
	at.stub('sha256sum');
	at.stub('luajit', LUAJIT(have));
	at.stub('setup_permissions', 'exit 0');
	at.stub('compositor_focus', 'exit 0');
	at.stub('public_names', 'exit 0');
	at.stub('start_at_login', '[ "$1" != status ] || echo enabled');
	at.stub('build_native_output', `echo built helper > "$4/${NATIVE}"`);
	at.stub('build_native_luv', 'echo built luv > "$1/luv.so"');
	at.stub(
		'write_build_stamp',
		'case "$1" in path) echo "$2/build_stamp.txt" ;; *) echo "commit=x" > "$2/build_stamp.txt"; echo noise ;; esac'
	);
	for (const name of [...LIBRARIES, ...MODULES]) fs.writeFileSync(path.join(have, name), '');
	/** Takes capabilities away: commands leave the PATH, the others stop loading. */
	at.lacks = (...names) => {
		for (const name of names) {
			fs.rmSync(path.join(have, name), { force: true });
			fs.rmSync(path.join(programs, name), { force: true });
			const program = path.join(at.tools, name);
			if (fs.existsSync(program)) fs.renameSync(program, path.join(ready, name));
		}
	};
	/** Names what each package brings once it is installed. */
	at.packages = (provided) => {
		for (const [name, brings] of Object.entries(provided))
			fs.writeFileSync(path.join(packages, name), [brings].flat().join('\n'));
	};
	/** Puts one package manager on the PATH; a package nobody named does not exist. */
	at.manager = (name) =>
		at.stub(
			name,
			[
				'package="${@: -1}"',
				`list=${quote(packages)}/"$package"`,
				'echo "noise of the manager"',
				'[ -f "$list" ] || exit 100',
				'while IFS= read -r name || [ -n "$name" ]; do',
				`	: > ${quote(have)}/"$name"`,
				`	[ ! -e ${quote(ready)}/"$name" ] || mv ${quote(ready)}/"$name" ${quote(at.tools)}/`,
				'done < "$list"'
			].join('\n')
		);
}

/** Moves the folders of the system the installer looks in, where a case may fill them. */
function moveSystemFolders(at) {
	at.sbin = path.join(at.base, 'sbin');
	at.usrSbin = path.join(at.base, 'usr-sbin');
	at.shares = [path.join(at.base, 'local-share'), path.join(at.base, 'usr-share')];
	const moved = fs
		.readFileSync(at.script, 'utf8')
		.replace('"/sbin/$1"', () => `"${at.sbin}/$1"`)
		.replace('"/usr/sbin/$1"', () => `"${at.usrSbin}/$1"`)
		.replace(':-/usr/local/share:/usr/share}', () => `:-${at.shares.join(':')}}`);
	fs.writeFileSync(at.script, moved);
}

/**
 * Plants one source to install from.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{checkout?: boolean, name?: string}} [options] A source checkout instead of a bundle.
 */
function plantInstaller({ folder, plant }, { checkout = false, name = 'case with space' } = {}) {
	const base = folder(name);
	const standIns = openStandIns(base);
	const programs = path.join(base, 'programs');
	fs.mkdirSync(programs);
	for (const program of PROGRAMS)
		fs.symlinkSync(`/usr/bin/${program}`, path.join(programs, program));
	const source = path.join(base, 'source');
	const at = { ...standIns, base, programs, source, home: path.join(base, 'home') };
	at.driver = path.join(source, checkout ? rel('ergoptia.linux') : 'linux');
	at.common = path.join(at.driver, '..', checkout ? 'common' : '_shared');
	at.temporary = path.join(base, 'temporary');
	fs.mkdirSync(at.home);
	fs.mkdirSync(at.temporary);
	plantDriver(plant, at.driver, at.common);
	for (const [file, played] of Object.entries(PLAYED_HELPERS))
		plant(path.join(at.driver, file), `exec ${quote(path.join(at.tools, played))} "$@"\n`);
	if (checkout) plantCheckoutParts(plant, source, at.driver);
	else {
		plantBundleParts(plant, at.driver);
		fs.renameSync(path.join(at.driver, 'install.sh'), path.join(source, 'install.sh'));
	}
	plantPrograms(at, programs);
	at.script = path.join(checkout ? at.driver : source, 'install.sh');
	moveSystemFolders(at);
	at.prefix = path.join(at.home, '.local');
	at.config = path.join(at.home, '.config');
	at.library = path.join(at.prefix, 'lib', 'ergopti');
	at.receipt = path.join(at.library, RECEIPT);
	at.command = path.join(at.prefix, 'bin', SLUG);
	at.former = path.join(at.prefix, 'bin', 'ergopti-hotstrings');
	at.service = path.join(at.config, 'systemd', 'user', `${SLUG}.service`);
	at.formerUnit = path.join(at.config, 'systemd', 'user', 'ergopti-hotstrings.service');
	at.login = path.join(at.config, 'autostart', `${SLUG}-standalone.desktop`);
	at.env = {
		HOME: at.home,
		LANG: 'C',
		PATH: `${at.tools}:${programs}`,
		// A first-level bash whose input is a socket, as Node gives, reads /etc/bash.bashrc.
		SHLVL: '1',
		TMPDIR: at.temporary
	};
	at.run = (args = [], env = {}) => {
		const given = { ...at.env, ...env };
		for (const [key, value] of Object.entries(given)) if (value === undefined) delete given[key];
		// A new process alone may have another umask: this one plants the files.
		const masked = ['-c', `umask ${at.umask ?? '022'}; exec "$@"`, 'umask', bashExecutable()];
		const result = spawnSync(bashExecutable(), [...masked, at.script, ...args], {
			cwd: at.place ?? base,
			encoding: 'utf8',
			env: given,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	/** The rows of the receipt, by path. */
	at.rows = () =>
		Object.fromEntries(
			fs
				.readFileSync(at.receipt, 'utf8')
				.split('\n')
				.filter(Boolean)
				.map((row) => row.split('\t').reverse())
		);
	/** Every file and link below a folder, with its rights and what it holds. */
	at.files = (root = at.home) => filesBelow(root);
	return at;
}

/** The options of an installation that asks nothing of the system. */
const QUICK = ['--no-deps', '--no-service'];

/**
 * Plants an installer that already ran once.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {object} [options] What plantInstaller takes.
 */
function plantInstalled(cases, options) {
	const at = plantInstaller(cases, options);
	const run = at.run(QUICK);
	assert.equal(run.status, 0, run.stderr);
	return at;
}

/** The receipt lists every file of the library, once, with its digest. */
function assertReceipt(at) {
	const listed = fs
		.readFileSync(at.receipt, 'utf8')
		.trim()
		.split('\n')
		.map((row) => row.split('\t')[1]);
	assert.equal(new Set(listed).size, listed.length, 'each path once');
	const inside = listed.filter((name) => !name.startsWith('@')).sort();
	const files = Object.keys(at.files(at.library)).filter((name) => name !== '.ergopti-owned-files');
	assert.deepEqual(inside, files.sort());
	for (const name of inside)
		assert.equal(at.rows()[name], digestOf(path.join(at.library, name)), name);
}

module.exports = {
	REGISTRY,
	assertReceipt,
	QUICK,
	plantInstalled,
	COMMANDS,
	LIBRARIES,
	MANAGERS,
	NATIVE,
	digestOf,
	plantInstaller,
	text,
	title
};
