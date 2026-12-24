// packages/layout/generator/tests/common/unit/source-from-caps.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source to Caps Lock Attributes Tests
 * DESCRIPTION:
 * Checks how fromSource holds Caps Lock, an attribute of each key in kbd.h:
 * 1. the fields a source sets on a key;
 * 2. a Caps Lock layer equal to its column or exchanged with Shift (CAPLOK 1
 *    for the base pair, CAPLOKALTGR 4 for the AltGr pair);
 * 3. any other Caps Lock layer, held by a Caps Lock row (SGCAPS 2);
 * 4. the dead keys and ligatures such a row refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { layer, texts, convert, assertRefused } = require('./lib/source-fixtures.cjs');

const DEAD_KEYS = [
	{ id: 'circumflex', terminator: '^', rules: [{ input: 'a', text: 'â' }] },
	{ id: 'grave', terminator: '`', rules: [{ input: 'a', text: 'à' }] }
];

/** The layer of a selector; a string mapping is a text, an object is itself. */
const mapped = (id, required, keys) =>
	layer(
		id,
		required,
		Object.fromEntries(
			Object.entries(keys).map(([code, m]) => [code, typeof m === 'string' ? { text: m } : m])
		)
	);
const base = (keys) => mapped('base', [], keys);
const shift = (keys) => mapped('shift', ['shift'], keys);
const caps = (keys) => mapped('caps', ['caps_lock'], keys);
const capsShift = (keys) => mapped('caps_shift', ['caps_lock', 'shift'], keys);

/** The rows of these layers, once nothing is omitted. */
function rows(layers, rest = {}) {
	const { model, omitted } = convert({ layers, dead_keys: DEAD_KEYS, ...rest });
	assert.deepEqual(omitted, []);
	return model.keys;
}
const char = (text) => ({ char: text.charCodeAt(0) });

// =====================================
// ======= 1/ Key fields ===============
// =====================================

test('the Caps Lock fields of a key set its attributes, one by one', () => {
	const attributesOf = (fields) =>
		rows([base({ KeyA: 'a' }), shift({ KeyA: 'A' })], { keys: { KeyA: fields } })[0].attributes;
	assert.equal(attributesOf({}), 0);
	assert.equal(attributesOf({ caps_lock: 'unaffected', caps_altgr: false }), 0);
	assert.equal(attributesOf({ caps_lock: 'shift' }), 1);
	assert.equal(attributesOf({ caps_altgr: true }), 4);
	assert.equal(attributesOf({ caps_lock: 'shift', caps_altgr: true }), 5);
	assertRefused(
		() => attributesOf({ caps_lock: 'separate' }),
		'source_sgcaps_unsupported',
		'keys.KeyA'
	);
});

// =====================================
// ======= 2/ Same or exchanged ========
// =====================================

test('Caps Lock layers exchanged with Shift are CAPLOK, unchanged ones nothing', () => {
	assert.deepEqual(
		rows([
			base({ KeyA: 'a', KeyS: '1', KeyD: 'd', KeyQ: { dead_key: 'circumflex' } }),
			shift({ KeyA: 'A', KeyS: '!', KeyQ: 'Q' }),
			caps({ KeyA: 'A', KeyS: '1', KeyQ: 'Q' }),
			capsShift({ KeyA: 'a', KeyS: '!', KeyD: 'd', KeyQ: { dead_key: 'circumflex' } })
		]),
		[
			{ vk: 0x51, attributes: 1, cells: [{ dead: 0x5e }, char('Q')] },
			{ vk: 0x41, attributes: 1, cells: [char('a'), char('A')] },
			{ vk: 0x53, attributes: 0, cells: [char('1'), char('!')] },
			{ vk: 0x44, attributes: 1, cells: [char('d'), null] }
		]
	);
});

test('the AltGr pair exchanged is CAPLOKALTGR, alone or with the base pair', () => {
	const layers = [
		base({ KeyA: 'a', KeyS: 's' }),
		shift({ KeyA: 'A', KeyS: 'S' }),
		mapped('altgr', ['alt_right'], { KeyA: 'æ', KeyS: 'ß' }),
		mapped('shift_altgr', ['alt_right', 'shift'], { KeyA: 'Æ', KeyS: '§' }),
		caps({ KeyA: 'a', KeyS: 'S' }),
		capsShift({ KeyA: 'A', KeyS: 's' }),
		mapped('caps_altgr', ['caps_lock', 'alt_right'], { KeyA: 'Æ', KeyS: '§' }),
		mapped('caps_shift_altgr', ['caps_lock', 'alt_right', 'shift'], { KeyA: 'æ', KeyS: 'ß' })
	];
	assert.deepEqual(rows(layers), [
		{ vk: 0x41, attributes: 4, cells: [char('a'), char('A'), char('æ'), char('Æ')] },
		{ vk: 0x53, attributes: 5, cells: [char('s'), char('S'), char('ß'), char('§')] }
	]);
});

test('a Caps Lock layer of a column the layout has not is compared with an empty one', () => {
	assert.deepEqual(rows([base({ KeyA: 'a' }), caps({ KeyA: 'a' }), capsShift({ KeyS: 'x' })])[0], {
		vk: 0x41,
		attributes: 0,
		cells: [char('a')]
	});
});

// =====================================
// ======= 3/ Caps Lock rows ===========
// =====================================

test('Caps Lock changing one column of the pair needs a Caps Lock row', () => {
	const both = [base({ KeyA: 'a' }), shift({ KeyA: 'A' })];
	const cells = [char('a'), char('A')];
	const cases = [
		// Without a Shift + Caps Lock layer the Shift column stays.
		['base only', [caps({ KeyA: 'A' })], [char('A'), char('A')]],
		['Shift only', [caps({ KeyA: 'a' }), capsShift({ KeyA: 'x' })], [char('a'), char('x')]],
		[
			'Shift exchanged, base not',
			[caps({ KeyA: 'x' }), capsShift({ KeyA: 'a' })],
			[char('x'), char('a')]
		],
		['nothing typed', [caps({})], [null, char('A')]]
	];
	for (const [name, layers, capsCells] of cases)
		assert.deepEqual(
			rows([...both, ...layers]),
			[{ vk: 0x41, attributes: 2, cells, caps_cells: capsCells }],
			name
		);
});

test('an exchanged Kana or Ctrl pair needs a Caps Lock row, which holds every column', () => {
	for (const [modifier, id] of [
		['kana', 'kana'],
		['control', 'control']
	]) {
		const layers = [
			base({ KeyA: 'a' }),
			shift({ KeyA: 'A' }),
			mapped('altgr', ['alt_right'], {}),
			mapped(id, [modifier], { KeyA: 'k' }),
			mapped(`shift_${id}`, [modifier, 'shift'], { KeyA: 'K' }),
			caps({ KeyA: 'A' }),
			capsShift({ KeyA: 'a' }),
			mapped(`caps_${id}`, ['caps_lock', modifier], { KeyA: 'K' }),
			mapped(`caps_shift_${id}`, ['caps_lock', modifier, 'shift'], { KeyA: 'k' })
		];
		assert.deepEqual(
			rows(layers),
			[
				{
					vk: 0x41,
					attributes: 2,
					cells: [char('a'), char('A'), null, char('k'), char('K')],
					caps_cells: [char('A'), char('a'), null, char('K'), char('k')]
				}
			],
			modifier
		);
	}
});

// =====================================
// ======= 4/ Refused rows =============
// =====================================

test('a Caps Lock row holds no dead key and no ligature, in any column', () => {
	const code = 'source_caps_lock_row_dead_or_ligature';
	const both = [base({ KeyA: 'a' }), shift({ KeyA: 'A' })];
	for (const mapping of [{ dead_key: 'grave' }, 'ab'])
		for (const layers of [
			[caps({ KeyA: mapping })],
			[caps({ KeyA: 'x' }), capsShift({ KeyA: mapping })]
		])
			assertRefused(() => rows([...both, ...layers]), code, 'keys.KeyA', JSON.stringify(mapping));
	assert.deepEqual(rows([...both, caps({ KeyA: 'x' })])[0].caps_cells, [char('x'), char('A')]);
});

test('a Caps Lock row sits beside no dead key, but beside a ligature', () => {
	const capsLayers = [caps({ KeyA: 'x' }), capsShift({ KeyA: 'y' })];
	const dead = { KeyA: { dead_key: 'circumflex' } };
	for (const layers of [
		[base(dead), shift({ KeyA: 'A' })],
		[base({ KeyA: 'a' }), shift(dead)],
		[base({}), shift(dead)]
	])
		assertRefused(
			() => rows([...layers, ...capsLayers]),
			'source_caps_lock_row_beside_dead_key',
			'keys.KeyA'
		);
	assert.deepEqual(rows([base({ KeyA: 'ab' }), shift({}), ...capsLayers]), [
		{
			vk: 0x41,
			attributes: 2,
			cells: [{ ligature: [0x61, 0x62] }, null],
			caps_cells: [char('x'), char('y')]
		}
	]);
});

test('a Caps Lock mapping that types no character is listed once', () => {
	const { omitted } = convert({
		layers: [
			base({ KeyA: 'a' }),
			shift({ KeyA: 'A' }),
			caps({ KeyA: { action: 'copy' } }),
			capsShift({ KeyA: 'a' })
		]
	});
	assert.deepEqual(omitted, [{ path: 'layers.caps.keys.KeyA', reason: 'not_a_character' }]);
});

test('two Caps Lock layers of one column are refused, as two plain layers are', () => {
	// Option is AltGr on Windows, whichever side the source names.
	const layers = [
		base({ KeyA: 'a' }),
		mapped('altgr', ['alt_right'], { KeyA: 'æ' }),
		mapped('caps_altgr', ['caps_lock', 'alt_right'], { KeyA: 'æ' })
	];
	assert.equal(rows(layers).length, 1);
	assertRefused(
		() => rows([...layers, mapped('caps_alt', ['caps_lock', 'alt'], { KeyA: 'x' })]),
		'source_column_duplicate',
		'layers.caps_alt'
	);
});

test('an alternative of a Caps Lock layer Windows has no column for is listed', () => {
	const alternatives = [
		{ required: ['caps_lock'], optional: ['shift'] },
		{ required: ['caps_lock', 'command'], optional: [] },
		{ required: ['caps_lock', 'shift'], optional: [] },
		// Without Caps Lock it selects a plain column, not this layer's.
		{ required: [], optional: [] }
	];
	const { omitted } = convert({
		layers: [base({ KeyA: 'a' }), { ...caps({ KeyA: 'a' }), alternatives }]
	});
	assert.deepEqual(
		omitted,
		[1, 2, 3].map((i) => ({
			path: `layers.caps.alternatives[${i}]`,
			reason: 'alternative_selector_not_on_windows'
		}))
	);
});
