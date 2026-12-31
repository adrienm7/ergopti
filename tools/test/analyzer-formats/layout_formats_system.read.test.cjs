// tools/test/analyzer-formats/layout_formats_system.read.test.cjs

/**
 * ==============================================================================
 * MODULE: Layouts Of Other Keyboard Programs
 * DESCRIPTION:
 * Reads a sample of an Android key map and of the Portable Keyboard Layout, key
 * by key, with what each of them leaves aside.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { losses, readers } = require('./own_samples.cjs');

const { F, read } = readers('readers/layout_formats_system.js');
const scancodes = { 10: 'KeyQ', 11: 'KeyW', 12: 'KeyE', '1a': 'BracketLeft', 39: 'Space' };

/** An Android key map: the keys it renames, its accents. */
function android() {
	const { layout, unmapped, format } = read('sample.kcm');
	assert.equal(format, 'android_kcm');
	const { rows, dead } = layout;
	assert.deepStrictEqual(rows.KeyQ, ['a', 'A', 'æ', 'Æ'], 'the key numbered 16 is named A');
	assert.deepStrictEqual(rows.KeyA, ['q', 'Q', null, null]);
	assert.deepStrictEqual(rows.KeyW, ['w', 'W', null, null], 'a key it leaves alone');
	assert.deepStrictEqual(rows.Quote, ["'", '\\', null, null]);
	assert.deepStrictEqual(rows.IntlBackslash, ['<', '>', null, null]);
	assert.deepStrictEqual(rows.BracketLeft.slice(0, 2), [
		{ dead: 'dead_circumflex' },
		{ dead: 'dead_diaeresis' }
	]);
	assert.deepStrictEqual([dead.dead_circumflex.e, dead.dead_circumflex[' ']], ['ê', '^']);
	assert.deepStrictEqual(losses({ unmapped }), ['key 999 F1', 'key BUTTON_A']);
}

/** The Portable Keyboard Layout: columns by shift state, dead keys by number. */
function portable() {
	const { layout, unmapped, format } = read('sample.ini', { scancodes });
	assert.equal(format, 'pkl');
	assert.equal(layout.name, 'Sample of PKL');
	const { rows, dead } = layout;
	assert.deepStrictEqual(rows.KeyQ, ['b', 'B', '|', '¦']);
	assert.deepStrictEqual(rows.KeyW, ['é', 'É', { dead: 'pkl_5' }, null]);
	assert.deepStrictEqual(rows.KeyE, ['ch', 'Ch', null, '$']);
	assert.deepStrictEqual(rows.Space, [' ', ' ', null, null]);
	assert.deepStrictEqual(dead.pkl_1, { ' ': '^', a: 'â' });
	assert.deepStrictEqual(losses({ unmapped }), [
		'special *{Left}',
		'key SC099',
		'dead_key_rules 5'
	]);
}

module.exports = async () => {
	android();
	portable();
	assert.throws(() => F.add({ id: 'pkl', extensions: [] }), { code: 'format_name_taken' });
};
