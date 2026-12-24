// packages/layout/generator/tests/common/unit/klc-model-virtual-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Virtual Key Tests
 * DESCRIPTION:
 * Checks the virtual key windows-keyboard-layout.cjs gives each key:
 * 1. the character a key types names it, in a fixed order of precedence;
 * 2. a key that names none keeps its QWERTY punctuation virtual key, then takes
 *    the first free one of the OEM pool, until none is left;
 * 3. a source's shortcut keys exchange virtual keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { buildModel } = require('../../../src/common/windows-keyboard-layout.cjs');
const { layoutFixture } = require('./lib/klc-model-fixtures.cjs');

// The nine letter keys used to empty the pool: no letter key keeps its own.
const NINE_LETTERS = ['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO'];

// A character that names no virtual key.
const UNNAMED = { base: 'é', shift: 'É' };

/** Code -> virtual key, for rows of code -> [base, shift] or a full row. */
function virtualKeys(rows, options, shortcutKeys) {
	const { canonical, keycodes } = layoutFixture(rows, options);
	const model = buildModel(canonical, keycodes, 'iso', undefined, shortcutKeys);
	return Object.fromEntries(model.keys.map((key) => [key.code, key.vk]));
}

// The virtual key of KeyQ (no fallback of its own) from its two characters.
const NAMED = [
	['a digit on base wins over a digit on Shift', '1', '2', '1'],
	['a digit on base wins over a letter on Shift', '0', 'A', '0'],
	['a digit on Shift names the key', '&', '9', '9'],
	['a digit on Shift wins over punctuation on base', '.', '5', '5'],
	['a capital on Shift names the key', 'a', 'A', 'A'],
	['a capital on Shift wins over punctuation on base', ',', 'Z', 'Z'],
	['a capital on Shift wins over a space on base', ' ', 'B', 'B'],
	['a space on base wins over punctuation on Shift', ' ', '.', 'SPACE'],
	['a comma on base wins over a period on Shift', ',', '.', 'OEM_COMMA'],
	['a period on base', '.', ':', 'OEM_PERIOD'],
	['a plus on base', '+', '*', 'OEM_PLUS'],
	['a minus on base', '-', '_', 'OEM_MINUS'],
	['a comma on Shift', ';', ',', 'OEM_COMMA'],
	['a period on Shift', ';', '.', 'OEM_PERIOD'],
	['a plus on Shift', '=', '+', 'OEM_PLUS'],
	['a minus on Shift', '=', '-', 'OEM_MINUS'],
	['a small letter alone names none', 'a', 'é', 'OEM_1'],
	['a capital on base names none', 'A', 'é', 'OEM_1'],
	['a small letter on Shift names none', 'é', 'a', 'OEM_1'],
	['a space on Shift names none', 'é', ' ', 'OEM_1'],
	['another character names none', 'é', 'É', 'OEM_1'],
	['two digits name none', '12', '34', 'OEM_1'],
	['two capitals name none', 'ab', 'AB', 'OEM_1']
];

for (const [name, base, shift, vk] of NAMED)
	test(`virtual key: ${name}`, () => {
		assert.deepEqual(virtualKeys({ KeyQ: { base, shift } }), { KeyQ: vk });
	});

test('a layer that types nothing leaves the other one to name the key', () => {
	assert.deepEqual(
		virtualKeys({
			KeyQ: { shift: 'A' },
			KeyW: { base: '1' },
			KeyE: { base: ',' },
			KeyR: { shift: '.' },
			KeyT: { altgr: 'x' }
		}),
		{ KeyQ: 'A', KeyW: '1', KeyE: 'OEM_COMMA', KeyR: 'OEM_PERIOD', KeyT: 'OEM_1' }
	);
});

test('a dead key names no virtual key', () => {
	const options = {
		actions: { dead: { none: { next: 's1_acute' } } },
		terminators: { s1_acute: '1' }
	};
	const dead = { action: 'dead' };
	assert.deepEqual(virtualKeys({ KeyQ: { base: dead, shift: dead } }, options), { KeyQ: 'OEM_1' });
});

test('the ISO key keeps OEM_102 whatever it types', () => {
	assert.deepEqual(
		virtualKeys({
			IntlBackslash: { base: 'w', shift: 'W' },
			KeyW: { base: 'w', shift: 'W' }
		}),
		{ IntlBackslash: 'OEM_102', KeyW: 'W' }
	);
});

test('the second key that names a virtual key falls back', () => {
	assert.deepEqual(
		virtualKeys({
			KeyA: { base: 'a', shift: 'A' },
			KeyQ: { base: 'a', shift: 'A' },
			Quote: { base: 'a', shift: 'A' }
		}),
		{ KeyA: 'A', KeyQ: 'OEM_1', Quote: 'OEM_7' }
	);
});

test('a punctuation, ABNT or JIS key that names none keeps its own virtual key', () => {
	// kbd.h's type-4 table (T0C to T7E), and VK_OEM_AX for the JIS yen key.
	const own = {
		Minus: 'OEM_MINUS',
		Equal: 'OEM_PLUS',
		BracketLeft: 'OEM_4',
		BracketRight: 'OEM_6',
		Semicolon: 'OEM_1',
		Quote: 'OEM_7',
		Backquote: 'OEM_3',
		Backslash: 'OEM_5',
		Comma: 'OEM_COMMA',
		Period: 'OEM_PERIOD',
		Slash: 'OEM_2',
		IntlBackslash: 'OEM_102',
		IntlRo: 'ABNT_C1',
		NumpadComma: 'ABNT_C2',
		IntlYen: 'OEM_AX'
	};
	const rows = Object.fromEntries(Object.keys(own).map((code) => [code, UNNAMED]));
	assert.deepEqual(virtualKeys(rows), own);
	// Alone, a key that lost its own would take the pool's first instead.
	for (const [code, vk] of Object.entries(own))
		assert.deepEqual(virtualKeys({ [code]: UNNAMED }), { [code]: vk });
});

test('a letter, digit or space key that names none takes a pool key, not its own', () => {
	assert.deepEqual(virtualKeys({ Digit1: UNNAMED, KeyQ: UNNAMED, Space: UNNAMED }), {
		Digit1: 'OEM_1',
		KeyQ: 'OEM_2',
		Space: 'OEM_3'
	});
});

test('every punctuation key keeps its own before the pool hands one out', () => {
	assert.deepEqual(virtualKeys({ KeyQ: UNNAMED, KeyW: UNNAMED, Semicolon: UNNAMED }), {
		KeyQ: 'OEM_2',
		KeyW: 'OEM_3',
		Semicolon: 'OEM_1'
	});
});

test('a punctuation key whose own virtual key is named elsewhere takes a pool key', () => {
	assert.deepEqual(virtualKeys({ Comma: UNNAMED, KeyM: { base: ',', shift: '?' } }), {
		Comma: 'OEM_1',
		KeyM: 'OEM_COMMA'
	});
});

test('the pool is handed out in order and its end is refused', () => {
	const rows = Object.fromEntries(NINE_LETTERS.map((code) => [code, UNNAMED]));
	assert.deepEqual(Object.values(virtualKeys(rows)), [
		'OEM_1',
		'OEM_2',
		'OEM_3',
		'OEM_4',
		'OEM_5',
		'OEM_6',
		'OEM_7',
		'OEM_8',
		'OEM_102'
	]);
	assert.throws(() => virtualKeys({ ...rows, KeyP: UNNAMED }), {
		message: 'no virtual key is left for KeyP'
	});
	assert.equal(virtualKeys({ ...rows, KeyP: { base: 'p', shift: 'P' } }).KeyP, 'P');
});

test('a text that spells an object property names no virtual key', () => {
	const rows = Object.fromEntries(NINE_LETTERS.map((code) => [code, UNNAMED]));
	assert.throws(() => virtualKeys({ ...rows, KeyP: { base: 'toString' } }), {
		message: 'no virtual key is left for KeyP'
	});
});

const AZERTY_ROWS = {
	KeyQ: { base: 'q', shift: 'Q', altgr: 'qu' },
	KeyA: { base: 'a', shift: 'A' },
	KeyS: { base: 's', shift: 'S' }
};

test('two keys that name each other exchange their virtual keys', () => {
	const { canonical, keycodes } = layoutFixture(AZERTY_ROWS);
	const model = buildModel(canonical, keycodes, 'iso', undefined, [
		{ key: 'KeyQ', shortcut_key: 'KeyA' },
		{ key: 'KeyA', shortcut_key: 'KeyQ' }
	]);
	assert.deepEqual(
		model.keys.map((key) => [key.code, key.vk]),
		[
			['KeyQ', 'A'],
			['KeyA', 'Q'],
			['KeyS', 'S']
		]
	);
	assert.deepEqual(model.shortcutKeys, {
		carried: [
			{ key: 'KeyQ', shortcut_key: 'KeyA', vk: 'A' },
			{ key: 'KeyA', shortcut_key: 'KeyQ', vk: 'Q' }
		],
		displaced: [],
		refused: []
	});
	// The ligature table is keyed by the virtual key the key now sends.
	assert.deepEqual(model.ligatures, [{ vk: 'A', column: 4, units: [0x71, 0x75] }]);
});

test('a named key that names none is displaced, and an impossible pair is refused', () => {
	const { canonical, keycodes } = layoutFixture(AZERTY_ROWS);
	const model = buildModel(canonical, keycodes, 'iso', undefined, [
		{ key: 'KeyQ', shortcut_key: 'KeyA' },
		{ key: 'KeyS', shortcut_key: 'KeyA' },
		{ key: 'KeyS', shortcut_key: 'Enter' }
	]);
	assert.deepEqual(
		model.keys.map((key) => [key.code, key.vk]),
		[
			['KeyQ', 'A'],
			['KeyA', 'Q'],
			['KeyS', 'S']
		]
	);
	assert.deepEqual(model.shortcutKeys, {
		carried: [{ key: 'KeyQ', shortcut_key: 'KeyA', vk: 'A' }],
		displaced: [{ key: 'KeyA', vk: 'Q', by: 'KeyQ' }],
		refused: [
			{ key: 'KeyS', shortcut_key: 'KeyA', reason: 'shortcut_key_virtual_key_taken' },
			{ key: 'KeyS', shortcut_key: 'Enter', reason: 'shortcut_key_not_a_character_key' }
		]
	});
});
