// tools/test/test-linux-xkb-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Linux XKB Helpers Staging
 * DESCRIPTION:
 * Runs install/xkb_helpers.sh on a planted checkout and on planted driver roots:
 * which tree counts as complete, what a checkout install stages, and that any
 * step that fails is reported to the installer.
 *
 * FEATURES & RATIONALE:
 * 1. The daemon installs no layout when one helper file is absent, so every
 *    single file is required.
 * 2. The installer may call these functions where errexit is off, so each step
 *    must return its own failure.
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
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

if (process.platform === 'win32') {
	reportNotExecuted('Linux XKB helpers staging', 'its stubs need POSIX modes and paths');
	process.exit(0);
}

const HELPERS = appPath('linux', 'install', 'xkb_helpers.sh');
const HANG_BOUND_MS = 30000;
// What a driver root holds once a layout can be installed from it.
const DATA = ['key_sym.json', 'xkb_symbols.txt', 'xkb_types.txt'];
const INSTALLER = ['user_layout_installer.py', 'layout_package.py', 'desktop_activation.py'];
const SYSTEM = [
	'install.sh',
	'detect_installation_method.sh',
	'xkb_files_installer_clean.py',
	'xkb_files_installer_legacy.py',
	'layout_package.py',
	'desktop_activation.py'
];
const SHIPPED = [
	...DATA.map((name) => `xkb_generation/data/${name}`),
	...INSTALLER.map((name) => `xkb_installation/${name}`),
	...SYSTEM.map((name) => `xkb_system/xkb_installation/${name}`)
];

const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'xkb-helpers-')));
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
 * @param {string} [body] Content.
 */
function plant(file, body = path.basename(file)) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, body);
}

/**
 * Plants a source checkout whose paths manifest names its three folders.
 * @returns {{root: string, drivers: string, driver: string, out: string}} The
 *   checkout root, the folder holding the drivers, an incomplete driver source
 *   and an absent destination.
 */
function checkout() {
	const root = path.join(scratch, String(planted++));
	const drivers = path.join(root, 'apps', 'product', 'src');
	const driver = path.join(drivers, 'linux');
	fs.mkdirSync(driver, { recursive: true });
	plant(
		path.join(root, 'tools', 'lib', '_generated', 'paths.env'),
		[
			"P_ERGOPTI_LINUX='layouts'",
			"P_ERGOPTI_LINUX_XKB_GENERATION='generation'",
			"P_ERGOPTI_LINUX_XKB_INSTALLATION='installation'",
			''
		].join('\n')
	);
	for (const name of DATA) plant(path.join(root, 'generation', 'data', name));
	plant(path.join(root, 'generation', 'converter.py'));
	for (const name of new Set([...INSTALLER, ...SYSTEM]))
		plant(path.join(root, 'installation', name));
	for (const version of ['v1', 'v2']) {
		for (const name of ['a.xkb', 'a.XCompose', 'a_plus_plus.xkb', 'xkb_types.txt', 'notes.md'])
			plant(path.join(root, 'layouts', version, name), `${version} ${name}`);
	}
	return { root, drivers, driver, out: path.join(root, 'out') };
}

/**
 * Plants a driver root that carries every helper.
 * @returns {string} The driver root.
 */
function packaged() {
	const root = path.join(scratch, String(planted++));
	for (const file of SHIPPED) plant(path.join(root, file));
	return root;
}

/**
 * Calls one function of the script, errexit off, as a guarded caller does.
 * @param {string} name Function name.
 * @param {string[]} args Its arguments.
 * @param {Object<string,string>} [env] Extra variables.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function call(name, args, env = {}) {
	const result = spawnSync(
		bashExecutable(),
		['-c', 'source "$1" || exit 90\nshift\n"$@"', 'call', bashPath(HELPERS), name, ...args],
		{
			encoding: 'utf8',
			env: { PATH: process.env.PATH, LANG: 'C', ...env },
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(result.error);
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}

/**
 * Every file below a folder with its mode, sorted.
 * @param {string} folder Folder.
 * @returns {string[]} "relative/path mode" lines; none when the folder is absent.
 */
function listing(folder) {
	if (!fs.existsSync(folder)) return [];
	return fs
		.readdirSync(folder, { recursive: true })
		.filter((name) => fs.statSync(path.join(folder, name)).isFile())
		.map((name) => `${name} ${(fs.statSync(path.join(folder, name)).mode & 0o777).toString(8)}`)
		.sort();
}

/** A driver root is complete only with every file it reads or runs. */
function completeness() {
	check('a root with every helper is complete', () => {
		assert.equal(call('xkb_helpers_complete', [packaged()]).status, 0);
	});
	check('one absent helper makes a root incomplete', () => {
		for (const file of SHIPPED) {
			const root = packaged();
			fs.rmSync(path.join(root, file));
			assert.equal(call('xkb_helpers_complete', [root]).status, 1, `complete without ${file}`);
		}
	});
}

/** Where a checkout install copies the helpers from. */
function sources() {
	check('a source that already carries the helpers names no checkout', () => {
		const run = call('xkb_helpers_source', [packaged(), checkout().drivers]);
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
	});
	check('a checkout source names the checkout root', () => {
		const made = checkout();
		const run = call('xkb_helpers_source', [made.driver, made.drivers]);
		assert.deepEqual([run.status, run.stdout], [0, `${made.root}\n`], run.stderr);
	});
	check('a checkout that lacks its data or its installer is refused by name', () => {
		for (const file of ['generation/data/key_sym.json', 'installation/user_layout_installer.py']) {
			const made = checkout();
			fs.rmSync(path.join(made.root, file));
			const run = call('xkb_helpers_source', [made.driver, made.drivers]);
			assert.deepEqual([run.status, run.stdout], [1, ''], file);
			assert.ok(run.stderr.includes(made.driver), run.stderr);
		}
	});
	check('a checkout without its paths file answers nothing and says nothing', () => {
		const made = checkout();
		fs.rmSync(path.join(made.root, 'tools'), { recursive: true });
		const run = call('xkb_helpers_checkout_folders', [made.root]);
		assert.deepEqual([run.status, run.stdout, run.stderr], [1, '', '']);
	});
}

/** What a checkout install puts below the installed driver. */
function staging() {
	check('a checkout stages exactly the helpers and each layout version', () => {
		const made = checkout();
		const run = call('stage_xkb_helpers', [made.root, made.out]);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		const versions = ['v1', 'v2'].flatMap((version) =>
			['a.XCompose', 'a.xkb', 'xkb_types.txt'].map((name) => `xkb_system/${version}/${name}`)
		);
		assert.deepEqual(listing(made.out), [...SHIPPED, ...versions].map((at) => `${at} 644`).sort());
	});
	check('a checkout without its paths file stages nothing', () => {
		const made = checkout();
		fs.rmSync(path.join(made.root, 'tools'), { recursive: true });
		assert.equal(call('stage_xkb_helpers', [made.root, made.out]).status, 1);
		assert.ok(!fs.existsSync(made.out));
	});
	check('a layout version without its key types stops the staging', () => {
		const made = checkout();
		fs.rmSync(path.join(made.root, 'layouts', 'v1', 'xkb_types.txt'));
		assert.equal(call('stage_xkb_helpers', [made.root, made.out]).status, 1);
		assert.ok(!fs.existsSync(path.join(made.out, 'xkb_system', 'v1')));
	});
}

// Every copy or folder the staging makes, by the end of the failing command.
const STEPS = [
	'/out/xkb_installation',
	'/out/xkb_generation/data/key_sym.json',
	'/out/xkb_installation/user_layout_installer.py',
	'/out/xkb_system/xkb_installation',
	'/out/xkb_system/xkb_installation/install.sh',
	'/out/xkb_system/v1',
	'/out/xkb_system/v1/'
];

/** A copy that fails is the installer's to report, at once. */
function failedCopies() {
	for (const step of STEPS) {
		check(`a failed ${step.trim()} stops the staging`, () => {
			const made = checkout();
			const bin = path.join(made.root, 'bin');
			const log = path.join(made.root, 'calls');
			plant(
				path.join(bin, 'install'),
				[
					'#!/bin/bash',
					'printf "%s\\n" "$*" >> "$CALLS"',
					'case "$*" in *"$FAIL_ON"|*"$FAIL_ON"/*) exit 1 ;; esac',
					'exec /usr/bin/install "$@"',
					''
				].join('\n')
			);
			fs.chmodSync(path.join(bin, 'install'), 0o755);
			const run = call('stage_xkb_helpers', [made.root, made.out], {
				PATH: `${bin}:${process.env.PATH}`,
				CALLS: log,
				FAIL_ON: step
			});
			assert.equal(run.status, 1, run.stderr);
			const calls = fs.readFileSync(log, 'utf8').trim().split('\n');
			const hit = calls.findIndex((line) => line.includes(step));
			assert.equal(hit, calls.length - 1, `went on after the failure: ${calls.at(-1)}`);
		});
	}
}

try {
	completeness();
	sources();
	staging();
	failedCopies();
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures.length) {
	console.error(`linux XKB helpers: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exitCode = 1;
} else {
	console.log('linux XKB helpers: ok');
}
