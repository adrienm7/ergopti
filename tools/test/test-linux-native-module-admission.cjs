// tools/test/test-linux-native-module-admission.cjs

/**
 * ==============================================================================
 * MODULE: Linux Native Module Admission And Standalone Launcher
 * DESCRIPTION:
 * Runs the two scripts that decide which native modules and Lua paths the
 * installed daemon starts with: install/native_modules_env.sh, and the
 * standalone bundle's launcher that sources it. Each case plants a tree in a
 * temporary folder and reads back what the next process would inherit.
 *
 * FEATURES & RATIONALE:
 * 1. A published directory without a real module refuses the start, so a
 *    generic Lua binding of another ABI can never answer the require.
 * 2. A path holding ";" or "?" cannot be spelled in LUA_PATH or LUA_CPATH, so
 *    it travels literally instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

const INSTALL = appPath('linux', 'install');
const ADMISSION = path.join(INSTALL, 'native_modules_env.sh');
const LAUNCHER = path.join(INSTALL, 'standalone_launcher.sh');
const HANG_BOUND_MS = 30000;
// Windows forbids "?" in a file name and lets only some users make links.
const POSIX = process.platform !== 'win32';

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'native-admission-'));
let planted = 0;
const failures = [];

/**
 * Records one failed case without stopping the others.
 * @param {string} name What a developer sees when it fails.
 * @param {Function} fn The assertions.
 */
function check(name, fn) {
	try {
		fn();
	} catch (error) {
		failures.push(`${name}: ${error.message}`);
	}
}

/**
 * Writes one planted file with its folders.
 * @param {string} file Absolute path.
 * @param {string} body Content.
 */
function plant(file, body) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, body);
}

/**
 * Copies a driver's install helpers and their catalogues below a planted root.
 * @param {string} driver Planted driver root.
 */
function plantHelpers(driver) {
	fs.mkdirSync(path.join(driver, 'install'), { recursive: true });
	for (const name of ['messages.sh', 'native_modules_env.sh'])
		fs.copyFileSync(path.join(INSTALL, name), path.join(driver, 'install', name));
	fs.cpSync(
		appPath('linux', '_generated', 'shell_messages'),
		path.join(driver, '_generated', 'shell_messages'),
		{ recursive: true }
	);
}

/**
 * Makes one empty planted folder.
 * @param {string} name Folder name.
 * @returns {string} Its absolute path.
 */
function folder(name) {
	const made = path.join(scratch, String(planted++), name);
	fs.mkdirSync(made, { recursive: true });
	return made;
}

/**
 * Admits a driver root in a fresh shell and reports what a child inherits.
 * @param {string[]} args Arguments of ergopti_admit_native_modules.
 * @param {Object<string,string>} [env] Variables the caller already exports.
 * @returns {{status: number, stderr: string, cpath: ?string, literal: ?string}}
 */
function admit(args, env = {}) {
	const script = [
		'source "$1" || exit 90',
		'shift',
		'ergopti_admit_native_modules "$@"',
		'status=$?',
		// A child reads the exports only; "-" stands for an absent variable.
		`env -0 | grep -z -e '^LUA_CPATH=' -e '^ERGOPTI_LITERAL_NATIVE_MODULES=' | tr '\\0' '\\n'`,
		'exit "$status"'
	].join('\n');
	const result = spawnSync(
		bashExecutable(),
		['-c', script, 'admit', bashPath(ADMISSION), ...args],
		{
			encoding: 'utf8',
			env: { PATH: process.env.PATH, ...env },
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(result.error);
	const value = (name) => {
		const line = result.stdout.split('\n').find((text) => text.startsWith(`${name}=`));
		return line === undefined ? null : line.slice(name.length + 1);
	};
	return {
		status: result.status,
		stderr: result.stderr,
		cpath: value('LUA_CPATH'),
		literal: value('ERGOPTI_LITERAL_NATIVE_MODULES')
	};
}

/**
 * Makes a driver root that publishes a module file.
 * @param {string} [name] Folder name of the driver root.
 * @returns {string} The driver root, spelled for bash.
 */
function published(name = 'driver') {
	const root = folder(name);
	plant(path.join(root, 'native_modules', 'luv.so'), 'module');
	return bashPath(root);
}

/** Every refusal of the admission: its status, its sentence and no export. */
function refusals() {
	const absent = bashPath(folder('absent'));
	const callRefused = /needs an absolute driver root and the required or optional mode/;
	const stale = { ERGOPTI_LITERAL_NATIVE_MODULES: '1' };
	const refused = (args, sentence) => {
		const run = admit(args);
		assert.equal(run.status, 1, `${JSON.stringify(args)} returned ${run.status}`);
		assert.match(run.stderr, sentence);
		assert.equal(run.cpath, null);
	};
	check('a call without both arguments is refused', () => {
		refused([published()], callRefused);
		refused([], callRefused);
		refused([published(), 'required', 'more'], callRefused);
	});
	check('a relative driver root is refused', () => refused(['driver', 'optional'], callRefused));
	check('an unknown mode is refused', () => refused([published(), 'sometimes'], callRefused));
	check('a required module that is absent refuses the start by its path', () => {
		refused([absent, 'required'], /native_modules\/luv\.so is not a published native module/);
		assert.equal(admit([absent, 'required'], stale).status, 1);
	});
	check('a published folder without its module refuses even an optional start', () => {
		const root = folder('empty');
		fs.mkdirSync(path.join(root, 'native_modules'));
		refused([bashPath(root), 'optional'], /is not a published native module/);
	});
	check('a module that is a folder refuses the start', () => {
		const root = folder('folded');
		fs.mkdirSync(path.join(root, 'native_modules', 'luv.so'), { recursive: true });
		refused([bashPath(root), 'optional'], /is not a published native module/);
	});
	check('a file where the folder belongs refuses the start', () => {
		const root = folder('filed');
		plant(path.join(root, 'native_modules'), 'not a folder');
		refused([bashPath(root), 'optional'], /is not a published native module/);
	});
	if (POSIX) linkRefusals(refused);
}

/**
 * The refusals of symbolic links, which only a POSIX host can plant freely.
 * @param {Function} refused Asserts one refusal.
 */
function linkRefusals(refused) {
	const unpublished = /is not a published native module/;
	check('a linked module refuses the start', () => {
		const root = folder('linked-module');
		plant(path.join(root, 'elsewhere.so'), 'module');
		fs.mkdirSync(path.join(root, 'native_modules'));
		fs.symlinkSync('../elsewhere.so', path.join(root, 'native_modules', 'luv.so'));
		refused([root, 'required'], unpublished);
	});
	check('a linked module folder refuses the start', () => {
		const root = folder('linked-folder');
		plant(path.join(root, 'other', 'luv.so'), 'module');
		fs.symlinkSync('other', path.join(root, 'native_modules'));
		refused([root, 'optional'], unpublished);
	});
	check('a dangling module folder is not read as an unpublished one', () => {
		const root = folder('dangling');
		fs.symlinkSync('nowhere', path.join(root, 'native_modules'));
		refused([root, 'optional'], unpublished);
	});
}

/** What an admitted start hands to the daemon. */
function admissions() {
	const stale = { ERGOPTI_LITERAL_NATIVE_MODULES: '1' };
	check('an optional module that was never published changes nothing', () => {
		const run = admit([bashPath(folder('bare')), 'optional'], {
			...stale,
			LUA_CPATH: '/kept/?.so'
		});
		assert.deepEqual([run.status, run.cpath, run.literal, run.stderr], [0, '/kept/?.so', null, '']);
	});
	check('a published module comes first in LUA_CPATH, before the defaults', () => {
		const root = published();
		const run = admit([root, 'required'], stale);
		assert.deepEqual(
			[run.status, run.cpath, run.literal],
			[0, `${root}/native_modules/?.so;;;`, null]
		);
		assert.equal(
			admit([root, 'optional'], { LUA_CPATH: '/kept/?.so' }).cpath,
			`${root}/native_modules/?.so;/kept/?.so`
		);
	});
	for (const mark of POSIX ? [';', '?'] : [';']) {
		check(`a driver root holding ${mark} travels literally`, () => {
			const root = published(`at${mark}home`);
			const fresh = admit([root, 'required']);
			assert.deepEqual([fresh.status, fresh.cpath, fresh.literal], [0, ';;', '1']);
			assert.equal(admit([root, 'required'], { LUA_CPATH: '/kept/?.so' }).cpath, '/kept/?.so');
		});
	}
}

// What the planted service launcher records of the environment it was given.
const SERVICE = [
	'#!/usr/bin/env bash',
	`printf 'ARGS=%s\\n' "$*"`,
	`env -0 | tr '\\0' '\\n' | grep -E '^(LUA_PATH|LUA_CPATH|ERGOPTI_[A-Z_]+)=' || true`
].join('\n');

/**
 * Plants a standalone bundle around the real launcher.
 * @param {string} name Folder name of the install root.
 * @returns {{root: string, driver: string, launcher: string}} Native paths.
 */
function bundle(name = 'install') {
	const root = fs.realpathSync(folder(name));
	const driver = path.join(root, 'linux');
	const launcher = path.join(root, 'bin', 'launcher');
	plantHelpers(driver);
	plant(path.join(driver, 'install', 'launch.sh'), SERVICE);
	fs.mkdirSync(path.join(root, 'bin'));
	fs.copyFileSync(LAUNCHER, launcher);
	return { root, driver, launcher };
}

/**
 * Starts a planted bundle and reports what its service launcher received.
 * @param {string} launcher Launcher path.
 * @param {string[]} [args] Launcher arguments.
 * @param {Object<string,string>} [env] Inherited variables.
 * @returns {{status: number, stderr: string, seen: Object<string,string>}}
 */
function start(launcher, args = [], env = {}) {
	const result = spawnSync(bashExecutable(), [bashPath(launcher), ...args], {
		encoding: 'utf8',
		env: { PATH: process.env.PATH, ...env },
		timeout: HANG_BOUND_MS
	});
	assert.ifError(result.error);
	const seen = {};
	for (const line of result.stdout.split('\n').filter(Boolean)) {
		const at = line.indexOf('=');
		seen[line.slice(0, at)] = line.slice(at + 1);
	}
	return { status: result.status, stderr: result.stderr, seen };
}

/**
 * The LUA_PATH of a bundle: the driver, then the shared tree, then extras.
 * @param {string} root Install root spelled for bash.
 * @param {string} [runtime] Runtime prefix whose Lua packages follow.
 * @returns {string} Expected value.
 */
function luaPath(root, runtime) {
	const roots = [`${root}/linux`, `${root}/_shared`];
	if (runtime) roots.push(`${runtime}/share/lua/5.1`);
	return `${roots.map((at) => `${at}/?.lua;${at}/?/init.lua`).join(';')};;`;
}

// Inherited literal roots would outrank the paths of this very install.
const INHERITED = {
	ERGOPTI_LITERAL_DRIVER_ROOT: '/stale',
	ERGOPTI_LITERAL_SHARED_ROOT: '/stale',
	ERGOPTI_LITERAL_DIRECT: '1',
	ERGOPTI_LITERAL_DAEMON: '1',
	ERGOPTI_LITERAL_NATIVE_MODULES: '1'
};

/** A checkout bundle: no private runtime. */
function checkoutStarts() {
	check('a checkout bundle starts the service with its own Lua paths', () => {
		const { root, launcher } = bundle();
		const run = start(launcher, ['--flag', 'two words'], INHERITED);
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(run.seen, {
			ARGS: '--service --flag two words',
			LUA_PATH: luaPath(bashPath(root))
		});
	});
	check('a checkout bundle admits the module its installer compiled', () => {
		const { root, driver, launcher } = bundle();
		plant(path.join(driver, 'native_modules', 'luv.so'), 'module');
		assert.equal(start(launcher).seen.LUA_CPATH, `${bashPath(root)}/linux/native_modules/?.so;;;`);
	});
	check('a broken publication stops the launcher before the service', () => {
		const { driver, launcher } = bundle();
		fs.mkdirSync(path.join(driver, 'native_modules'));
		const run = start(launcher);
		assert.notEqual(run.status, 0);
		assert.deepEqual(run.seen, {});
	});
	if (!POSIX) return;
	check('a launcher reached through a linked folder names the real install', () => {
		const { root, launcher } = bundle();
		const alias = path.join(folder('alias'), 'bin');
		fs.symlinkSync(path.dirname(launcher), alias);
		assert.equal(start(path.join(alias, 'launcher')).seen.LUA_PATH, luaPath(root));
	});
}

/** A release bundle: the private runtime owns the environment. */
function releaseStarts() {
	const environment = 'export ERGOPTI_RUNTIME_PREFIX="$1"\nexport ERGOPTI_GIVEN="$1|$2"\n';
	const release = (name, body = environment) => {
		const made = bundle(name);
		plant(path.join(made.driver, 'network-runtime-env.sh'), body);
		fs.mkdirSync(path.join(made.driver, 'runtime'));
		return made;
	};
	check('a release bundle sources its runtime and lists its Lua packages', () => {
		const { root, launcher } = release();
		const at = bashPath(root);
		const run = start(launcher, [], INHERITED);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.seen.ERGOPTI_GIVEN, `${at}/linux/runtime|${at}/linux`);
		assert.equal(run.seen.LUA_PATH, luaPath(at, `${at}/linux/runtime`));
		assert.equal(run.seen.LUA_CPATH, undefined);
	});
	check('a runtime environment that refuses stops the launcher', () => {
		const { launcher } = release('refusing', `${environment}false\n`);
		const run = start(launcher);
		assert.notEqual(run.status, 0);
		assert.deepEqual(run.seen, {});
	});
	check('a runtime environment with a failing pipeline stops the launcher', () => {
		const { launcher } = release('piped', `${environment}false | true\n`);
		const run = start(launcher);
		assert.notEqual(run.status, 0);
		assert.deepEqual(run.seen, {});
	});
	check('a runtime environment that names no prefix stops the launcher', () => {
		const run = start(release('nameless', ':\n').launcher);
		assert.notEqual(run.status, 0);
		assert.deepEqual(run.seen, {});
	});
	if (!POSIX) return;
	check('a dangling runtime link is a release install, never a checkout one', () => {
		const { driver, launcher } = bundle();
		plant(path.join(driver, 'network-runtime-env.sh'), 'exit 9\n');
		fs.symlinkSync('nowhere', path.join(driver, 'runtime'));
		assert.equal(start(launcher).status, 9);
	});
}

/** A path LUA_PATH cannot spell travels in the literal variables. */
function literalStarts() {
	for (const mark of POSIX ? [';', '?'] : [';']) {
		check(`an install root holding ${mark} travels literally`, () => {
			const { root, launcher } = bundle(`my${mark}apps`);
			const at = bashPath(root);
			const run = start(launcher);
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.seen.LUA_PATH, ';;');
			assert.equal(run.seen.ERGOPTI_LITERAL_DRIVER_ROOT, `${at}/linux`);
			assert.equal(run.seen.ERGOPTI_LITERAL_SHARED_ROOT, `${at}/_shared`);
		});
	}
	check('a runtime prefix LUA_PATH cannot spell travels literally too', () => {
		const made = bundle();
		plant(
			path.join(made.driver, 'network-runtime-env.sh'),
			'export ERGOPTI_RUNTIME_PREFIX="/opt/a;b"\n'
		);
		fs.mkdirSync(path.join(made.driver, 'runtime'));
		assert.equal(start(made.launcher).seen.LUA_PATH, ';;');
	});
}

try {
	refusals();
	admissions();
	checkoutStarts();
	releaseStarts();
	literalStarts();
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures.length) {
	console.error(`linux native module admission: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exitCode = 1;
} else {
	console.log('linux native module admission: ok');
}
