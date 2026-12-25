// tools/test/editor-package/sourceio-driver-shadowed-shortcut.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Shadowed Shortcut Report Tests
 * DESCRIPTION:
 * A shortcut key on a level that types text is left out of the .keylayout, but
 * the emulation table installed beside it performs it: the driver rows do not
 * list it as omitted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();

const doc = IO.create('demo', 'Demo');
doc.layers = [
	{ id: 'base', required: [], optional: [], keys: { KeyX: { text: 'x' } } },
	{ id: 'shift', required: ['shift'], optional: ['meta'], keys: { KeyC: { text: 'T' } } }
];
doc.keys = { KeyX: { shortcut_key: 'KeyC' } };
assert.equal(IO.check(doc).ok, true, JSON.stringify(IO.check(doc)));

const rows = JSON.parse(JSON.stringify(IO.capabilities(doc)));
const row = (target) => rows.find((entry) => entry.target === target);
assert.ok(
	row('macos').omitted.some((e) => e.reason === 'shortcut_level_types_text_in_keylayout'),
	'the .keylayout itself leaves it out'
);
assert.deepEqual(row('driver_macos').omitted, []);
assert.equal(row('driver_macos').status, 'emulated');

console.log('editor-package sourceio-driver-shadowed-shortcut: OK');
