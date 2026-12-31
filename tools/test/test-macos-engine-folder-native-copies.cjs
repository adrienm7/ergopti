// tools/test/test-macos-engine-folder-native-copies.cjs

/**
 * ==============================================================================
 * MODULE: macOS Engine Folder Native Copies
 * DESCRIPTION:
 * Two native sources type the folder of the embedded macOS engine, because
 * neither can read identifiers.json: the lineage proof of the remap runtime's
 * SDK source profile and the capture module the app embeds. This check holds
 * both to app.engine_bundle, and proves the reader of the built runtime.
 *
 * WHY THIS EXISTS: the runtime is a separately signed file the user installs
 * once, while the app updates by itself. One that refused the folder of the
 * running app would stop every tap-hold with nothing in the app to blame.
 *
 * FEATURES & RATIONALE:
 * 1. The SDK profile admits both sides of the rename, in a closed list whose
 *    entries are still resolved by bundle identifier and live process.
 * 2. That source says nothing of the runtime users have: the published build
 *    compiles another profile. This check once deduced from it that .9 refused
 *    a renamed engine, which its programs disprove (2026-12-25). Only
 *    remap_runtime_engine_folders.py, over the built programs, may answer: it
 *    runs on each new artifact and, before a release, on the pinned one.
 * 3. The capture module ships inside the app whose folder it checks, so it
 *    accepts that app's folder only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { abs } = require('../lib/repo-paths.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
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

// The reader of the built programs, over artifacts made here.
const READER = path.join(BUILD, 'remap-runtime/artifact/remap_runtime_engine_folders.py');
const STEM = products.name('app', 'file_stem');
const PROGRAMS = [
	`${STEM}-Remap-Core`,
	`${STEM}-Remap-Console`,
	`${products.name('app', 'slug')}_remap_cli`
];
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-engine-folder-'));
try {
	const read = (contents) => {
		const tree = path.join(work, 'runtime');
		fs.rmSync(tree, { recursive: true, force: true });
		fs.mkdirSync(tree);
		for (const [name, text] of Object.entries(contents))
			fs.writeFileSync(path.join(tree, name), text);
		const archive = path.join(work, 'runtime.tar.gz');
		const made = spawnSync(
			pythonExecutable(),
			[
				'-c',
				'import sys, tarfile\nwith tarfile.open(sys.argv[1], "w:gz") as made: made.add(sys.argv[2], "r")',
				archive,
				tree
			],
			{ encoding: 'utf8' }
		);
		assert.equal(made.status, 0, made.stderr);
		return spawnSync(pythonExecutable(), [READER, archive], { encoding: 'utf8' });
	};
	const plain = Object.fromEntries(PROGRAMS.map((name) => [name, 'program']));
	const core = PROGRAMS[0];
	assert.equal(read(plain).status, 0, 'a runtime that checks no folder accepts every engine');
	const proof = `_proc_pidpath\0`;
	assert.equal(read({ ...plain, [core]: proof + ENGINE_FOLDER }).status, 0);
	const refused = read({ ...plain, [core]: `${proof}Another.app` });
	assert.equal(refused.status, 1, 'a runtime that checks another folder was accepted');
	assert.match(refused.stdout, new RegExp(`::error::${core} checks the engine folder`));
	const { [core]: _, ...partial } = plain;
	assert.notEqual(read(partial).status, 0, 'an artifact without its Core was accepted');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}

// Each built artifact goes through it, and so does the pinned one before a release.
for (const [workflow, call] of [
	[
		'remap-runtime-build.yml',
		/remap_runtime_engine_folders\.py "\$RUNNER_TEMP"\/runtime-artifact\//
	],
	['macos-update-proof.yml', /remap_runtime_engine_folders\.py --pinned/]
])
	assert.match(
		fs.readFileSync(abs('github.workflows', workflow), 'utf8'),
		call,
		`${workflow} no longer reads the built runtime`
	);

console.log(
	`[macos-engine-folder] The SDK profile admits ${folders.join(' and ')}; the app ships ${ENGINE_FOLDER}.`
);
