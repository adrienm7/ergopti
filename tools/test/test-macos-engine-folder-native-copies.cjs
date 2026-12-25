// tools/test/test-macos-engine-folder-native-copies.cjs

/**
 * ==============================================================================
 * MODULE: macOS Engine Folder Native Copies
 * DESCRIPTION:
 * Two native sources type the folder of the embedded macOS engine, because
 * neither can read identifiers.json: the owned remap runtime's lineage proof
 * and the capture module the app embeds. This check holds both to
 * app.engine_bundle.
 *
 * WHY THIS EXISTS: the runtime is a separately signed release asset the user
 * installs once, while the app updates by itself. A runtime that does not know
 * the folder of the running app refuses its capture, so every tap-hold stops
 * with nothing in the app to blame.
 *
 * FEATURES & RATIONALE:
 * 1. The runtime admits both sides of the rename: exactly the current folder
 *    and the former one, so an app of either side works with it (an update, and
 *    a return to an earlier app).
 * 2. The list is closed and only names folders: each entry is still resolved by
 *    the fixed bundle identifier and compared with the live process.
 * 3. The pinned runtime, not only the source, admits the app's folder: users
 *    install the pin, and a runtime published before the rename knows the
 *    former folder only. The rename therefore waits for the new pin.
 * 4. The capture module ships inside the app whose folder it checks, so it
 *    accepts that app's folder only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { abs } = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');

const BUILD = path.join(path.dirname(__dirname), 'build');
const LINEAGE = path.join(BUILD, 'core_sdk/source/src/share/OwnedRuntimeMaintenanceLineage.hpp');
const MODULE = path.join(BUILD, 'owned-runtime-native/installed_physical_source.mm');
const IDENTIFIERS = JSON.parse(
	fs.readFileSync(abs('ergoptia.shared', 'core/text/data/identifiers.json'), 'utf8')
);
const ENGINE_FOLDER = IDENTIFIERS.app.engine_bundle;
// The folder of every app released before the engine took the application's name.
const RENAMED_FOLDER = `${products.name('app', 'file_stem')}Engine.app`;
const FORMER_FOLDER = 'Hammerspoon.app';
// The first runtime revision (RUNTIME_REVISION, remap_runtime_publish.py) that admits RENAMED_FOLDER.
const RENAMED_FOLDER_REVISION = 11;
const PINNED_VERSION = JSON.parse(
	fs.readFileSync(abs('ergoptia.macos', 'vendor/remap-runtime/manifest.json'), 'utf8')
).runtime.version;

/**
 * Lists the engine folders a published runtime admits.
 * @param {string} version Runtime version, `<upstream>-<app slug>.<revision>`.
 * @returns {string[]} The folders.
 */
function admittedFolders(version) {
	const revision = new RegExp(
		String.raw`^\d+\.\d+\.\d+-${products.name('app', 'slug')}\.(\d+)$`
	).exec(version);
	assert.ok(revision, `the pinned runtime version ${version} has no revision this check can read`);
	return Number(revision[1]) >= RENAMED_FOLDER_REVISION
		? [RENAMED_FOLDER, FORMER_FOLDER]
		: [FORMER_FOLDER];
}

const lineage = fs.readFileSync(LINEAGE, 'utf8');
const declared = /std::array<const char\*, (\d+)> engine_folders\{([^}]*)\};/.exec(lineage);
assert.ok(declared, 'the runtime no longer declares engine_folders the way this check reads it');
const folders = [...declared[2].matchAll(/"([^"]*)"/g)].map((match) => match[1]);
assert.equal(folders.length, Number(declared[1]), 'engine_folders holds a value this check misses');
assert.deepEqual(
	folders,
	[RENAMED_FOLDER, FORMER_FOLDER],
	'the runtime admits exactly the folders of the apps on both sides of the rename'
);
assert.ok(
	folders.includes(ENGINE_FOLDER),
	`the runtime would refuse the capture of this app, whose engine folder is ${ENGINE_FOLDER}`
);

assert.deepEqual(
	admittedFolders(`16.3.0-${products.name('app', 'slug')}.${RENAMED_FOLDER_REVISION - 1}`),
	[FORMER_FOLDER],
	'a runtime published before the rename admits the former folder only'
);
assert.ok(
	admittedFolders(PINNED_VERSION).includes(ENGINE_FOLDER),
	`the pinned runtime ${PINNED_VERSION} refuses the capture of an app whose engine folder is ${ENGINE_FOLDER}, ` +
		`so every tap-hold would stop: pin revision ${RENAMED_FOLDER_REVISION} or later first`
);

// Each folder goes through the identifier, the main executable and the live process path.
assert.match(
	lineage,
	new RegExp(
		String.raw`bundle_executable\(app \+ "/Contents/Frameworks/" \+ folder, "` +
			IDENTIFIERS.bundle_ids.hammerspoon.replaceAll('.', String.raw`\.`) +
			String.raw`"\);\s*if \(main && \*main == hs_path\) return true;`
	),
	'an engine folder is admitted without its identifier or its live executable'
);
assert.match(
	lineage,
	/\*normal_main != \*headless_path \|\| !embedded_engine_main\(app, \*hs_path\)\) return nullptr;/,
	'the lineage capture no longer requires the embedded engine'
);
assert.equal(
	lineage.split('/Contents/Frameworks/').length - 1,
	1,
	'the runtime names the engine folder outside its closed list'
);

const suffixes = [
	...fs.readFileSync(MODULE, 'utf8').matchAll(/@"\/Contents\/Frameworks\/([^"]*)"/g)
].map((match) => match[1]);
assert.deepEqual(
	suffixes,
	[ENGINE_FOLDER],
	'the capture module must accept the engine folder of the app that embeds it, and no other'
);

console.log(
	`[macos-engine-folder] The runtime admits ${folders.join(' and ')}; the app ships ${ENGINE_FOLDER}.`
);
