// tools/test/test-shortcut-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Layouts Gate
 * DESCRIPTION:
 * Pins the shortcuts of QWERTY and AZERTY an emulated layout can send
 * (common/layouts/data/shortcut_layouts.json) to the reference keyboards the
 * layout editor starts from, so a key never sends another letter in the menu's
 * choice than on the keyboard it names.
 *
 * FEATURES & RATIONALE:
 * 1. Same characters: each cell is the reference layout's base text, and a dead
 *    key there is the empty cell.
 * 2. Same keys: exactly the three letter rows, on every layout, all known to
 *    the shared key table the drivers map them with.
 * 3. Same choices: the setting's values are "own" and the layouts of the file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const TOML = require('smol-toml');
const { shared } = require('../lib/paths.cjs');
const { abs } = require('../lib/repo-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const LETTER_ROWS =
	/^(?:Key[A-Z]|BracketLeft|BracketRight|Semicolon|Quote|Backslash|IntlBackslash|Comma|Period|Slash)$/;

const sandbox = vm.createContext({});
vm.runInContext(
	fs.readFileSync(
		path.join(abs('editor'), 'src', 'common', 'layout_composer', 'reference_layouts.js'),
		'utf8'
	),
	sandbox
);
const reference = sandbox.LAYOUT_COMPOSER_REFERENCE;
const { layouts } = JSON.parse(
	fs.readFileSync(shared('layouts/data/shortcut_layouts.json'), 'utf8')
);
const known = new Set(
	JSON.parse(fs.readFileSync(shared('layouts/data/mac_keycodes.json'), 'utf8')).keys.map(
		(key) => key.code
	)
);

assert.deepEqual(Object.keys(layouts).sort(), ['azerty', 'qwerty']);
for (const [id, cells] of Object.entries(layouts)) {
	const rows = Object.entries(reference[id].rows).filter(([code]) => LETTER_ROWS.test(code));
	assert.deepEqual(
		cells,
		Object.fromEntries(rows.map(([code, [base]]) => [code, typeof base === 'string' ? base : ''])),
		`${id}: the cells are the reference keyboard's base level`
	);
	for (const code of Object.keys(cells))
		assert.ok(known.has(code), `${id}: ${code} is in the key table`);
	for (const letter of 'abcdefghijklmnopqrstuvwxyz')
		assert.equal(
			Object.values(cells).filter((text) => text === letter).length,
			1,
			`${id}: one key sends ${letter}`
		);
}

const manifest = TOML.parse(
	fs.readFileSync(repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml'), 'utf8')
);
const setting = manifest.features.layout.find((entry) => entry.id === 'shortcut_layout');
assert.deepEqual([...setting.enum_values].sort(), ['own', ...Object.keys(layouts)].sort());
assert.equal(setting.default, 'own', "a new installation keeps the emulated layout's shortcuts");

console.log(
	`[OK] shortcut layouts: ${Object.keys(layouts).length} layouts match the reference keyboards.`
);
