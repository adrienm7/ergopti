// tools/test/test-pinned-source-read.cjs

/**
 * ==============================================================================
 * MODULE: Pinned Source-Read Definition
 * DESCRIPTION:
 * What counts as « a test reads a driver source by a hardcoded path », on
 * planted files. The ratchets and the fixer share this one definition.
 *
 * ROOT CAUSE ENCODED:
 * The ratchet and the fixer once carried their own pattern each and counted 56
 * and 12 pins of the same tree; arms of the pattern stayed dead for months.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { findPinnedPaths, collectLuaTests } = require('../lint/pinned-source-read.cjs');

// Every source folder of a driver whose files a test could name.
const FOLDERS = [
	'modules',
	'infra',
	'lib',
	'ui',
	'adapters',
	'core',
	'platform',
	'settings',
	'menu',
	'tray',
	'ai',
	'apps',
	'clipboard',
	'diagnostics',
	'gestures',
	'hotstrings',
	'onboarding',
	'keyboard',
	'layouts',
	'metrics',
	'shortcuts',
	'tap_hold',
	'updater'
];

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pinned-read-'));
/** Writes a planted file below the temporary root. */
const plant = (file) => {
	fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
	fs.writeFileSync(path.join(root, file), '');
};
/** What the definition finds in a test's text. */
const found = (text) => findPinnedPaths(text, root);

try {
	for (const folder of FOLDERS)
		assert.deepEqual(
			found(`read("${folder}/a.lua")`).map((hit) => hit.rel),
			[`${folder}/a.lua`],
			folder
		);

	plant('ui/menu/init.lua');
	plant('init.lua');
	const text = [
		'local a = driver_root() .. "/ui/menu/init.lua"',
		"dofile('.\\\\ui\\\\gone.lua') .. read('../init.lua')",
		'require("ui.menu") -- "elsewhere/a.lua", "ui/a.txt", "ui/a.lua.bak"',
		'local broken = "ui/',
		'a.lua"'
	].join('\n');
	assert.deepEqual(found(text), [
		{ literal: '"/ui/menu/init.lua"', rel: 'ui/menu/init.lua', line: 1, resolves: true },
		{ literal: "'.\\\\ui\\\\gone.lua'", rel: 'ui\\\\gone.lua', line: 2, resolves: false },
		{ literal: "'../init.lua'", rel: 'init.lua', line: 2, resolves: true }
	]);
	assert.deepEqual(found('nothing here'), []);
	assert.equal(found('\n"ui/a.lua"')[0].line, 2);

	plant('tests/test_a.lua');
	plant('tests/deep/er/test_b.lua');
	plant('tests/deep/helpers.lua');
	plant('tests/deep/test_c.lua.orig');
	plant('tests/deep/my_test_d.lua');
	const tests = path.join(root, 'tests');
	assert.deepEqual(
		collectLuaTests(tests, []).sort(),
		['deep/er/test_b.lua', 'test_a.lua'].map((file) => path.join(tests, file))
	);
	assert.deepEqual(collectLuaTests(path.join(root, 'absent'), ['kept']), ['kept']);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('pinned source-read definition: ok');
