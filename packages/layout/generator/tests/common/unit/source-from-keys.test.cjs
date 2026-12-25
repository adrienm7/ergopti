// packages/layout/generator/tests/common/unit/source-from-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source to Virtual Keys Tests
 * DESCRIPTION:
 * Checks the virtual key fromSource gives each character key:
 * 1. the standard one, the keypad under Num Lock, the E0 and the JIS keys;
 * 2. the one a source names, and the keys it cannot be named on;
 * 3. two physical keys of one virtual key, which share one row;
 * 4. shortcut keys: carried, refused and displaced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { layer, texts, convert, assertRefused } = require('./lib/source-fixtures.cjs');

/** Converts a base layer typing one character per key; gives what virtual keys decide. */
function place(characters, keys) {
	const { model, omitted } = convert({ layers: [layer('base', [], texts(characters))], keys });
	return {
		vks: Object.fromEntries(
			model.keys.map((key) => [String.fromCharCode(key.cells[0].char), key.vk])
		),
		scancodes: model.scancodes,
		omitted
	};
}

// =====================================
// ======= 1/ Standard virtual keys ====
// =====================================

test('a keypad key types through the virtual key Num Lock gives it, with no move', () => {
	const digits = Object.fromEntries(
		Array.from({ length: 10 }, (_, digit) => [`Numpad${digit}`, String(digit)])
	);
	assert.deepEqual(place({ ...digits, NumpadDecimal: '.', NumpadAdd: '+' }), {
		vks: {
			0: 0x60,
			1: 0x61,
			2: 0x62,
			3: 0x63,
			4: 0x64,
			5: 0x65,
			6: 0x66,
			7: 0x67,
			8: 0x68,
			9: 0x69,
			'.': 0x6e,
			'+': 0x6b
		},
		scancodes: [],
		omitted: []
	});
});

test('an E0 key keeps its standard virtual key, with no move', () => {
	assert.deepEqual(place({ NumpadEnter: '\r', NumpadDivide: '/' }), {
		vks: { '\r': 0x0d, '/': 0x6f },
		scancodes: [],
		omitted: []
	});
});

test('a JIS key takes the virtual key Windows gives its character, whatever the keyboard', () => {
	assert.deepEqual(
		place({ KanaMode: 'k', Convert: 'c', NonConvert: 'n', IntlYen: '¥', IntlRo: 'r' }),
		{
			vks: { r: 0xc1, k: 0xf2, c: 0x1c, n: 0x1d, '¥': 0xe1 },
			scancodes: [
				{ sc: 0x70, vk: 0xf2 },
				{ sc: 0x79, vk: 0x1c },
				{ sc: 0x7b, vk: 0x1d },
				{ sc: 0x7d, vk: 0xe1 }
			],
			omitted: []
		}
	);
});

test('a key without a virtual key is refused until the source names one', () => {
	assertRefused(() => place({ NoVirtualKey: 'x' }), 'source_key_without_vk', 'NoVirtualKey');
	assertRefused(
		() => place({ KeyA: 'a' }, { KeyA: { virtual_key: 0 } }),
		'source_key_without_vk',
		'KeyA'
	);
	assert.deepEqual(place({ NoVirtualKey: 'x' }, { NoVirtualKey: { virtual_key: 0xe3 } }), {
		vks: { x: 0xe3 },
		scancodes: [{ sc: 0x55, vk: 0xe3 }],
		omitted: []
	});
});

// =====================================
// ======= 2/ Named virtual keys =======
// =====================================

test('a named virtual key moves the scan code only when it is not the standard one', () => {
	assert.deepEqual(
		place({ KeyA: 'a', KeyS: 's' }, { KeyA: { virtual_key: 0x51 }, KeyS: { virtual_key: 0x53 } }),
		{ vks: { a: 0x51, s: 0x53 }, scancodes: [{ sc: 0x1e, vk: 0x51 }], omitted: [] }
	);
});

test('an E0 key cannot be named a virtual key, nor type without a standard one', () => {
	const extended = 'source_extended_character_key';
	assertRefused(() => place({ UnknownE0: 'x' }), extended, 'UnknownE0');
	assertRefused(() => place({ LowestE0: 'x' }), extended, 'LowestE0');
	assertRefused(
		() => place({ NumpadDivide: '/' }, { NumpadDivide: { virtual_key: 0x6f } }),
		extended,
		'NumpadDivide'
	);
	assert.deepEqual(place({ NumpadDivide: '/' }, { NumpadDivide: { caps_altgr: false } }).vks, {
		'/': 0x6f
	});
});

test('a keypad key cannot move to another virtual key', () => {
	assertRefused(
		() => place({ Numpad7: '7' }, { Numpad7: { virtual_key: 0x24 } }),
		'source_keypad_virtual_key',
		'keys.Numpad7'
	);
	assert.deepEqual(place({ Numpad7: '7' }, { Numpad7: { virtual_key: 0x67 } }), {
		vks: { 7: 0x67 },
		scancodes: [],
		omitted: []
	});
});

// =====================================
// ======= 3/ Shared virtual keys ======
// =====================================

test('two keys of one virtual key share the first row, said when their characters differ', () => {
	assert.deepEqual(place({ Enter: '\r', NumpadEnter: '\r', KeyA: 'a' }), {
		vks: { '\r': 0x0d, a: 0x41 },
		scancodes: [],
		omitted: []
	});
	assert.deepEqual(place({ Enter: '\r', NumpadEnter: '=', KeyA: 'a' }), {
		vks: { '\r': 0x0d, a: 0x41 },
		scancodes: [],
		omitted: [{ path: 'keys.NumpadEnter', reason: 'shares_a_virtual_key' }]
	});
});

test('a second key moved to a virtual key keeps its move and takes the first key row', () => {
	assert.deepEqual(place({ KeyA: 'a', KeyS: 's' }, { KeyS: { virtual_key: 0x41 } }), {
		vks: { a: 0x41 },
		scancodes: [{ sc: 0x1f, vk: 0x41 }],
		omitted: [{ path: 'keys.KeyS', reason: 'shares_a_virtual_key' }]
	});
});

// =====================================
// ======= 4/ Shortcut keys ============
// =====================================

test('two keys naming each other exchange their virtual keys exactly', () => {
	assert.deepEqual(
		place(
			{ KeyA: 'a', KeyQ: 'q', KeyS: 's' },
			{ KeyA: { shortcut_key: 'KeyQ' }, KeyQ: { shortcut_key: 'KeyA' } }
		),
		{
			vks: { q: 0x41, a: 0x51, s: 0x53 },
			scancodes: [
				{ sc: 0x10, vk: 0x41 },
				{ sc: 0x1e, vk: 0x51 }
			],
			omitted: []
		}
	);
});

test('a named key that names none back is displaced, and a second claim is refused', () => {
	assert.deepEqual(
		place(
			{ KeyA: 'a', KeyQ: 'q', KeyS: 's' },
			{ KeyA: { shortcut_key: 'KeyQ' }, KeyS: { shortcut_key: 'KeyQ' } }
		),
		{
			vks: { q: 0x41, a: 0x51, s: 0x53 },
			scancodes: [
				{ sc: 0x10, vk: 0x41 },
				{ sc: 0x1e, vk: 0x51 }
			],
			omitted: [
				{ path: 'keys.KeyS.shortcut_key', reason: 'shortcut_key_virtual_key_taken' },
				{ path: 'keys.KeyA.shortcut_key', reason: 'shortcut_key_displaces_virtual_key' }
			]
		}
	);
});

test('a shortcut key on or to a key without a row of its own to move is refused', () => {
	const reason = 'shortcut_key_not_a_character_key';
	const cases = [
		['a keypad key', { Numpad7: { shortcut_key: 'KeyA' } }],
		['an E0 key', { NumpadDivide: { shortcut_key: 'KeyA' } }],
		['a key that types nothing', { KeyZ: { shortcut_key: 'KeyA' } }],
		['a named keypad key', { KeyA: { shortcut_key: 'Numpad7' } }],
		['a named E0 key', { KeyA: { shortcut_key: 'NumpadDivide' } }]
	];
	for (const [name, keys] of cases)
		assert.deepEqual(
			place({ KeyA: 'a', Numpad7: '7', NumpadDivide: '/' }, keys),
			{
				vks: { a: 0x41, 7: 0x67, '/': 0x6f },
				scancodes: [],
				omitted: [{ path: `keys.${Object.keys(keys)[0]}.shortcut_key`, reason }]
			},
			name
		);
});

test('of two keys sharing a virtual key, only the first can take a shortcut key', () => {
	const characters = { Tab: '\t', SecondTab: '\t', KeyA: 'a' };
	assert.deepEqual(place(characters, { SecondTab: { shortcut_key: 'KeyA' } }), {
		vks: { '\t': 0x09, a: 0x41 },
		scancodes: [],
		omitted: [{ path: 'keys.SecondTab.shortcut_key', reason: 'shortcut_key_not_a_character_key' }]
	});
	// Tab leaves VK_TAB to KeyA, whose row the second Tab key then shares.
	assert.deepEqual(place(characters, { Tab: { shortcut_key: 'KeyA' } }), {
		vks: { '\t': 0x41, a: 0x09 },
		scancodes: [
			{ sc: 0x0f, vk: 0x41 },
			{ sc: 0x1e, vk: 0x09 }
		],
		omitted: [
			{ path: 'keys.Tab.shortcut_key', reason: 'shortcut_key_displaces_virtual_key' },
			{ path: 'keys.SecondTab', reason: 'shares_a_virtual_key' }
		]
	});
});
