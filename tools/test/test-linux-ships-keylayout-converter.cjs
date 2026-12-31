// tools/test/test-linux-ships-keylayout-converter.cjs

/**
 * ==============================================================================
 * MODULE: Linux Package Ships the .keylayout Converter
 * DESCRIPTION:
 * A registry layout reaches Linux as its macOS .keylayout only; the XKB files
 * are produced on the user's machine, in Lua, by layouts/engine/registry/registry.lua
 * (layouts/keylayout.lua and layouts/xkb_converter.lua) from the data files of
 * {ergopti.linux.xkb_generation}/data. This guard pins the places that must
 * agree for that to work in an installed package:
 *   1. the Linux build stages the conversion data into linux/xkb_generation/
 *      through install/xkb_helpers.sh, and its integrity check requires EVERY
 *      data file the Lua module reads (discovered from the Lua source, not
 *      listed by hand here); the Python converter is not shipped, nothing in
 *      the package runs it;
 *   2. the Lua module looks for the data at that packaged path first, and its
 *      source-checkout candidate resolves to the real data folder;
 *   3. the Lua pieces and shared data of the transaction ship as well;
 *   4. the user XKB installer ships with every local module it imports
 *      (discovered from its imports), where the Lua module looks for it;
 *   5. the registry folder ships where the Lua module looks for it, so the
 *      Ergopti layouts install offline;
 *   6. a checkout install.sh stages the same helpers below the installed
 *      driver and owns them: it used to copy only the driver tree, so every
 *      layout install failed with "the XKB conversion data is not shipped";
 *   7. the system XKB installer « Install for all users » runs through pkexec
 *      ships below xkb_system/ with every module it runs and the layout
 *      version folders it installs from offline (the ++ variant left behind), where
 *      layouts/engine/registry/system_install.lua looks for it.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const childProcess = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { appPath } = require('../lib/paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const read = (rel) => readSpelled(path.join(ROOT, rel));

const CONVERTER_DIR = repoPaths.rel('ergopti.linux.xkb_generation');
const BUILD = repoPaths.expand('{tools.build}/linux/build-linux-driver.sh');
const LUA_MODULE = repoPaths.rel('ergoptia.linux', 'layouts/engine/registry/registry.lua');
const PACKAGED_DIR = 'linux/xkb_generation';
const INSTALLER_DIR = repoPaths.rel('ergopti.linux.xkb_installation');
const INSTALLER = `${INSTALLER_DIR}/user_layout_installer.py`;
const PACKAGED_INSTALLER_DIR = 'linux/xkb_installation';
const LAYOUT_DEFAULTS = JSON.parse(
	read(repoPaths.expand('{ergoptia.shared}/layouts/data/defaults.json'))
);
const DRIVERS = repoPaths.abs('ergoptia', 'src');
const DRIVER = appPath('linux');
const HELPERS = path.join(DRIVER, 'install/xkb_helpers.sh');
const OWNERSHIP = path.join(DRIVER, 'install/ownership.sh');
const INSTALL_SH = repoPaths.expand('{ergoptia.linux}/install.sh');
const SYSTEM_MODULE = repoPaths.rel('ergoptia.linux', 'layouts/engine/registry/system_install.lua');
const SYSTEM_DIR = 'xkb_system';

/**
 * Where the Lua checkout_candidate(id, suffix) of the driver resolves a file of
 * one of the layout's Linux folders: back over the driver folder's depth, then
 * into that folder, both from the paths manifest.
 * @param {string} id Paths manifest id of the folder.
 * @param {string} suffix Path below that folder.
 * @returns {string} Absolute path.
 */
function checkoutCandidate(id, suffix) {
	const depth = repoPaths.rel('ergoptia.linux').split('/').length;
	const relative = `${Array(depth).fill('..').join('/')}/${repoPaths.rel(id)}/${suffix}`;
	return path.resolve(repoPaths.abs('ergoptia.linux'), relative);
}

/**
 * Reads a Lua candidate list: the packaged path literal, then the checkout one
 * through checkout_candidate().
 * @param {string} block The list's body.
 * @returns {{packaged: string, checkout: string}}
 */
function candidatesOf(block) {
	const entries = /^\s*"([^"]+)",\s*checkout_candidate\("([^"]+)", "([^"]+)"\),?\s*$/.exec(block);
	assert.ok(entries, `a packaged and a source-checkout candidate are expected: ${block.trim()}`);
	return { packaged: entries[1], checkout: checkoutCandidate(entries[2], entries[3]) };
}

/** Quotes one value for Bash. */
function shellQuote(value) {
	return `'${String(value).replaceAll("'", `'"'"'`)}'`;
}

/** Runs Bash lines and returns the child result. */
function bash(lines) {
	return childProcess.spawnSync(bashExecutable(), ['-c', lines.join('\n')], {
		cwd: ROOT,
		encoding: 'utf8'
	});
}

/** Every file below a folder, relative to it, sorted. */
function listFiles(dir) {
	const out = [];
	const walk = (rel) => {
		for (const name of fs.readdirSync(path.join(dir, rel))) {
			const child = rel ? `${rel}/${name}` : name;
			if (fs.statSync(path.join(dir, child)).isDirectory()) walk(child);
			else out.push(child);
		}
	};
	walk('');
	return out.sort();
}

/** Runs the helpers' stage_xkb_helpers into a fresh folder and lists what it wrote. */
function stagedHelpers(scratch) {
	const destination = path.join(scratch, 'staged');
	const result = bash([
		'set -euo pipefail',
		`source ${shellQuote(bashPath(HELPERS))}`,
		`stage_xkb_helpers ${shellQuote(bashPath(ROOT))} ${shellQuote(bashPath(destination))}`
	]);
	assert.strictEqual(result.status, 0, `stage_xkb_helpers failed: ${result.stderr}`);
	return listFiles(destination);
}

let failures = 0;
function check(name, fn) {
	try {
		fn();
		console.log(`  ok   ${name}`);
	} catch (err) {
		failures += 1;
		console.error(`  FAIL ${name}\n       ${err.message}`);
	}
}

/** The REQUIRED_FILES array of the build script. */
function requiredFiles(build) {
	const block = /REQUIRED_FILES=\(([\s\S]*?)\n\)/.exec(build);
	assert.ok(block, 'the build script has no REQUIRED_FILES array');
	return [...block[1].matchAll(/^\s*"([^"]+)"/gm)].map((m) => m[1]);
}

/** Data files the Lua manager reads from the conversion data folder. */
function conversionDataFiles() {
	const names = [...read(LUA_MODULE).matchAll(/data_dir\s*\.\.\s*"\/([^"]+)"/g)].map((m) => m[1]);
	return [...new Set(names)];
}

console.log('Linux package ships the .keylayout conversion');

const build = read(BUILD);
const required = requiredFiles(build);

check(
	'the build stages the conversion data into the driver and leaves the Python converter behind',
	() => {
		assert.ok(
			build.includes(
				'source "${LINUX_SRC}/install/xkb_helpers.sh"\nstage_xkb_helpers "${REPO_ROOT}" "${BUILD_DIR}/linux"'
			),
			`${BUILD} must stage the XKB helpers with install/xkb_helpers.sh`
		);
		const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-xkb-helpers-'));
		try {
			const expected = [
				...conversionDataFiles().map((name) => `xkb_generation/data/${name}`),
				...installerModules().map((name) => `xkb_installation/${name}.py`),
				...systemInstallerFiles().map((name) => `${SYSTEM_DIR}/xkb_installation/${name}`),
				...systemLayoutFiles().map((name) => `${SYSTEM_DIR}/${name}`)
			].sort();
			assert.deepStrictEqual(
				stagedHelpers(scratch),
				expected,
				'the staged helpers are exactly the files the daemon reads or runs, without the Python converter'
			);
		} finally {
			fs.rmSync(scratch, { recursive: true, force: true });
		}
	}
);

check('the integrity check requires every data file the Lua manager reads', () => {
	const data = conversionDataFiles();
	assert.ok(data.length >= 3, `found only ${data.length} data file(s) in the Lua manager`);
	for (const name of data) {
		assert.ok(
			fs.existsSync(path.join(ROOT, CONVERTER_DIR, 'data', name)),
			`data/${name} is not in the repository`
		);
	}
	const missing = data
		.map((name) => `${PACKAGED_DIR}/data/${name}`)
		.filter((file) => !required.includes(file));
	assert.deepStrictEqual(missing, [], 'REQUIRED_FILES lacks these conversion data files');
	assert.ok(
		!required.includes(`${PACKAGED_DIR}/keylayout_to_xkb.py`),
		'REQUIRED_FILES must not require the Python converter the package does not ship'
	);
});

check('the Lua pieces and shared data of the conversion ship', () => {
	const expected = [
		'linux/layouts/engine/registry/registry.lua',
		'linux/core/process/adapters/runner.lua',
		'_shared/layouts/engine/registry/registry_core.lua',
		'_shared/layouts/engine/composer/catalogue.lua',
		'_shared/layouts/engine/composer/keylayout.lua',
		'_shared/layouts/engine/composer/xkb_converter.lua',
		'_shared/layouts/data/defaults.json',
		'_shared/layouts/data/mac_keycodes.json'
	];
	const missing = expected.filter((file) => !required.includes(file));
	assert.deepStrictEqual(missing, [], 'REQUIRED_FILES lacks these files');
});

check('the Lua module looks where the package and the source tree put the conversion data', () => {
	const source = read(LUA_MODULE);
	const block = /CONVERTER_DATA_CANDIDATES\s*=\s*\{([\s\S]*?)\}/.exec(source);
	assert.ok(block, `${LUA_MODULE} declares no CONVERTER_DATA_CANDIDATES`);
	const candidates = candidatesOf(block[1]);
	assert.strictEqual(
		`linux/${candidates.packaged}`,
		`${PACKAGED_DIR}/data`,
		'the first candidate must be where the build puts the data'
	);
	assert.strictEqual(
		candidates.checkout,
		path.join(ROOT, CONVERTER_DIR, 'data'),
		'the source candidate must resolve to the real data folder'
	);
});

/** The installer and every module of its folder it imports, transitively. */
function installerModules() {
	const seen = new Set();
	const queue = ['user_layout_installer'];
	while (queue.length > 0) {
		const name = queue.shift();
		if (seen.has(name)) continue;
		seen.add(name);
		const source = read(`${INSTALLER_DIR}/${name}.py`);
		for (const match of source.matchAll(/^from\s+([a-z_]+)\s+import/gm)) {
			if (fs.existsSync(path.join(ROOT, INSTALLER_DIR, `${match[1]}.py`))) queue.push(match[1]);
		}
	}
	return [...seen].sort();
}

/** install.sh, its method detection and every Python installer it runs, with their imports. */
function systemInstallerFiles() {
	const script = read(`${INSTALLER_DIR}/install.sh`);
	const scripts = [...script.matchAll(/^SCRIPT_NAME_(?:CLEAN|LEGACY)="([a-z_]+)\.py"$/gm)].map(
		(m) => m[1]
	);
	assert.strictEqual(scripts.length, 2, 'install.sh names its clean and legacy installers');
	const seen = new Set();
	const queue = [...scripts];
	while (queue.length > 0) {
		const name = queue.shift();
		if (seen.has(name)) continue;
		seen.add(name);
		const source = read(`${INSTALLER_DIR}/${name}.py`);
		for (const match of source.matchAll(/^from\s+([a-z_]+)\s+import/gm)) {
			if (fs.existsSync(path.join(ROOT, INSTALLER_DIR, `${match[1]}.py`))) queue.push(match[1]);
		}
	}
	return ['install.sh', 'detect_installation_method.sh', ...[...seen].map((n) => `${n}.py`)].sort();
}

/** The layout files of every version folder install.sh installs from, without the ++ variant. */
function systemLayoutFiles() {
	const linux = repoPaths.abs('ergopti.linux');
	const out = [];
	for (const version of fs.readdirSync(linux).filter((name) => /^v\d/.test(name))) {
		for (const name of fs.readdirSync(path.join(linux, version))) {
			if (/_plus_plus/.test(name)) continue;
			if (/\.(xkb|XCompose)$/.test(name) || name === 'xkb_types.txt')
				out.push(`${version}/${name}`);
		}
	}
	return out.sort();
}

check('the build requires the system XKB installer where the Lua module looks for it', () => {
	const missing = systemInstallerFiles()
		.map((name) => `linux/${SYSTEM_DIR}/xkb_installation/${name}`)
		.filter((file) => !required.includes(file));
	assert.deepStrictEqual(missing, [], 'REQUIRED_FILES lacks these system installer files');
	const module = read(SYSTEM_MODULE);
	const block = /SCRIPT_CANDIDATES\s*=\s*\{([\s\S]*?)\}/.exec(module);
	assert.ok(block, `${SYSTEM_MODULE} declares no SCRIPT_CANDIDATES`);
	assert.deepStrictEqual(
		block[1].trim().split(/,\s*/).filter(Boolean),
		[`"${SYSTEM_DIR}/xkb_installation/install.sh"`, 'checkout_candidate()'],
		'the packaged installer first, then the checkout one'
	);
	// checkout_candidate(): back over the driver folder's depth, then into the
	// installer's folder, both from the paths manifest.
	assert.ok(
		module.includes(
			`"${repoPaths.rel('ergoptia.linux')}", "${repoPaths.rel('ergopti.linux.xkb_installation')}"`
		)
	);
	const driver = repoPaths.rel('ergoptia.linux');
	const checkout = `${Array(driver.split('/').length).fill('..').join('/')}/${repoPaths.rel('ergopti.linux.xkb_installation')}/install.sh`;
	assert.strictEqual(
		path.resolve(repoPaths.abs('ergoptia.linux'), checkout),
		path.join(ROOT, INSTALLER_DIR, 'install.sh'),
		'the source candidate must resolve to the real system installer'
	);
	// The version is named once, in identifiers.json, and the module reads it.
	assert.ok(
		read(SYSTEM_MODULE).includes(
			'M.VERSION = require("core.text._generated.identifiers").linux_desktop.xkb_system_version'
		),
		`${SYSTEM_MODULE} installs the version identifiers.json names`
	);
	const version = JSON.parse(
		read(repoPaths.rel('ergoptia.shared', 'core/text/data/identifiers.json'))
	).linux_desktop?.xkb_system_version;
	assert.match(String(version), /^v[0-9_]+$/, 'identifiers.json names the system XKB version');
	assert.ok(
		systemLayoutFiles().some((file) => file.startsWith(`${version}/`)),
		`the version the Lua module installs (${version}) ships`
	);
});

check('the build requires the user XKB installer with every module it imports', () => {
	const modules = installerModules();
	assert.ok(modules.length >= 3, `found only ${modules.length} installer module(s)`);
	const missing = modules
		.map((name) => `${PACKAGED_INSTALLER_DIR}/${name}.py`)
		.filter((f) => !required.includes(f));
	assert.deepStrictEqual(missing, [], 'REQUIRED_FILES lacks these installer files');
});

check('the Lua module looks where the package and the source tree put the installer', () => {
	const source = read(LUA_MODULE);
	const block = /INSTALLER_CANDIDATES\s*=\s*\{([\s\S]*?)\}/.exec(source);
	assert.ok(block, `${LUA_MODULE} declares no INSTALLER_CANDIDATES`);
	const candidates = candidatesOf(block[1]);
	assert.strictEqual(
		`linux/${candidates.packaged}`,
		`${PACKAGED_INSTALLER_DIR}/user_layout_installer.py`
	);
	assert.strictEqual(
		candidates.checkout,
		path.join(ROOT, INSTALLER),
		'the source candidate must resolve to the real installer'
	);
});

check('the build ships the registry folder where the Lua module looks for it', () => {
	const folder = repoPaths.rel(LAYOUT_DEFAULTS.registry.folder_id);
	assert.ok(
		new RegExp(
			`copy_tree\\s+"\\$\\{REPO_ROOT\\}/${folder}/"\\s+"\\$\\{BUILD_DIR\\}/linux/${folder}/"`
		).test(build),
		`${BUILD} must copy ${folder}/ into \${BUILD_DIR}/linux/${folder}/`
	);
	assert.ok(
		required.includes(`linux/${folder}/${LAYOUT_DEFAULTS.registry.index_file}`),
		'REQUIRED_FILES must require the shipped registry index'
	);
	const source = read(LUA_MODULE);
	assert.ok(
		source.includes('driver_root .. "/" .. settings.folder'),
		'the packaged candidate is <driver>/<folder>'
	);
	assert.ok(
		source.includes(
			'driver_root .. "/" .. require("core.text.engine.repo_root").from_tree(settings.folder)'
		),
		'the checkout candidate is the repository folder'
	);
});

check('a checkout install.sh ships and owns the XKB helpers below the installed driver', () => {
	const installer = read(INSTALL_SH);
	const resolved = installer.indexOf(
		'SRC_XKB_HELPERS="$(xkb_helpers_source "${SRC_DRIVER}" "${DRIVERS_ROOT}")"'
	);
	assert.ok(resolved >= 0, 'install.sh must resolve the XKB helpers');
	assert.ok(
		resolved < installer.indexOf('install -d "${LIB_DIR}/linux"'),
		'install.sh resolves the helpers before it touches the installation'
	);
	assert.ok(
		installer.includes('stage_xkb_helpers "${SRC_XKB_HELPERS}" "${XKB_HELPERS_STAGE}"'),
		'install.sh must stage the helpers it copies'
	);
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-xkb-checkout-'));
	try {
		const lib = path.join(scratch, 'lib/ergopti');
		const stage = path.join(scratch, 'stage');
		fs.mkdirSync(path.join(lib, 'linux'), { recursive: true });
		// The replay covers the helper resolution, staging and receipt; the
		// driver tree copy itself is test-linux-install-layout-registry.cjs's.
		const replay = bash([
			'set -euo pipefail',
			'sha256sum() { command sha256sum --binary "$@"; }',
			'export -f sha256sum',
			`source ${shellQuote(bashPath(HELPERS))}`,
			`SRC="$(xkb_helpers_source ${shellQuote(bashPath(DRIVER))} ${shellQuote(bashPath(DRIVERS))})"`,
			'[ -n "$SRC" ]',
			`stage_xkb_helpers "$SRC" ${shellQuote(bashPath(stage))}`,
			`cp -r ${shellQuote(bashPath(stage))}/. ${shellQuote(bashPath(path.join(lib, 'linux')))}/`,
			`bash ${shellQuote(bashPath(OWNERSHIP))} ${shellQuote(bashPath(DRIVER))} ` +
				`${shellQuote(bashPath(appPath('common')))} ${shellQuote(bashPath(lib))} ` +
				`${shellQuote(bashPath(path.join(stage, 'xkb_generation/data')))} linux/xkb_generation/data ` +
				`${shellQuote(bashPath(path.join(stage, 'xkb_installation')))} linux/xkb_installation ` +
				`${shellQuote(bashPath(path.join(stage, SYSTEM_DIR)))} linux/${SYSTEM_DIR}`
		]);
		assert.strictEqual(replay.status, 0, `the checkout replay failed: ${replay.stderr}`);
		const source = read(LUA_MODULE);
		const dataCandidate = /CONVERTER_DATA_CANDIDATES\s*=\s*\{\s*"([^"]+)"/.exec(source)[1];
		const installerCandidate = /INSTALLER_CANDIDATES\s*=\s*\{\s*"([^"]+)"/.exec(source)[1];
		assert.ok(
			fs.existsSync(path.join(lib, 'linux', dataCandidate, 'key_sym.json')),
			'the installed driver finds its conversion data'
		);
		assert.ok(
			fs.existsSync(path.join(lib, 'linux', installerCandidate)),
			'the installed driver finds its user XKB installer'
		);
		const systemCandidate = /SCRIPT_CANDIDATES\s*=\s*\{\s*"([^"]+)"/.exec(read(SYSTEM_MODULE))[1];
		assert.ok(
			fs.existsSync(path.join(lib, 'linux', systemCandidate)),
			'the installed driver finds its system XKB installer'
		);
		assert.ok(
			installer.includes(
				'"${XKB_HELPERS_STAGE}/${XKB_SYSTEM_FOLDER}" "linux/${XKB_SYSTEM_FOLDER}"'
			),
			'install.sh owns the system XKB installer it copies'
		);
		const receipt = new Map(
			fs
				.readFileSync(path.join(lib, '.ergopti-owned-files'), 'utf8')
				.split('\n')
				.filter(Boolean)
				.map((line) => line.split('\t').reverse())
		);
		for (const relative of listFiles(stage)) {
			const digest = crypto
				.createHash('sha256')
				.update(fs.readFileSync(path.join(lib, 'linux', relative)))
				.digest('hex');
			assert.strictEqual(
				receipt.get(`linux/${relative}`),
				digest,
				`the receipt owns linux/${relative}`
			);
		}
		// A driver that already carries them (the tarball's) needs no copy.
		const tarball = bash([
			'set -euo pipefail',
			`source ${shellQuote(bashPath(HELPERS))}`,
			`xkb_helpers_source ${shellQuote(bashPath(path.join(lib, 'linux')))} ${shellQuote(bashPath(scratch))}`
		]);
		assert.strictEqual(tarball.status, 0, tarball.stderr);
		assert.strictEqual(tarball.stdout, '', 'a driver that carries the helpers needs no copy');
		// Neither layout: refused with the reason, before anything is copied.
		const bare = path.join(scratch, 'bare/ergopti_plus/linux');
		fs.mkdirSync(bare, { recursive: true });
		const refused = bash([
			'set -euo pipefail',
			'export LANG=C LC_ALL=',
			`source ${shellQuote(bashPath(HELPERS))}`,
			`xkb_helpers_source ${shellQuote(bashPath(bare))} ${shellQuote(bashPath(path.dirname(bare)))}`
		]);
		assert.notStrictEqual(refused.status, 0, 'a source without the helpers is refused');
		assert.match(refused.stderr, /no keyboard layout can be installed/);
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
});

if (failures > 0) process.exit(1);
console.log('All converter packaging checks passed.');
