// tools/test/test-mutation-kbd-source-caps.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source -> kbd Model Caps Lock Behavior Test
 * DESCRIPTION:
 * Pins what kbd-dll/source.cjs fromSource makes of Caps Lock: the CAPLOK and
 * CAPLOKALTGR attributes of swapped columns, the SGCAPS row of every other
 * Caps Lock behavior, the key fields that ask for them and their refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { C, fromSource, doc, layer, pair, char, refused } = H;
const t = H.suite('layout source Caps Lock to kbd attributes and rows');

const { caplok, sgcaps, caplokaltgr } = C.ATTRIBUTES;
const caps = (id, required, keys) => layer(id, ['caps_lock', ...required], keys);
const altgrPair = (base = {}, shift = {}) => [
	layer('altgr', ['alt_right'], base),
	layer('shift_altgr', ['alt_right', 'shift'], shift)
];
/** The one key row a source types on KeyQ, and what it omitted. */
function keyQ(layers, extra) {
	const { model, omitted } = fromSource(doc(layers, extra));
	assert.equal(model.keys.length, 1);
	return { ...model.keys[0], omitted, columns: model.columns };
}
const q = (text) => ({ KeyQ: text });

t.check('without a Caps Lock layer the key has no attribute', () => {
	const key = keyQ(pair(q('a'), q('A')));
	assert.equal(key.attributes, 0);
	assert.equal(key.caps_cells, undefined);
});

t.check('a Caps Lock layer equal to its column changes nothing', () => {
	const key = keyQ([...pair(q('a'), q('A')), caps('caps', [], q('a'))]);
	assert.equal(key.attributes, 0);
});

t.check('Caps Lock typing the Shift column, both ways, is CAPLOK', () => {
	const layers = [...pair(q('a'), q('A')), caps('caps', [], q('A')), caps('cs', ['shift'], q('a'))];
	const key = keyQ(layers);
	assert.equal(key.attributes, caplok);
	assert.equal(key.caps_cells, undefined);
	assert.deepEqual(key.cells, [char('a'), char('A')]);
	assert.deepEqual(key.columns, [0, 1], 'Caps Lock is no column');
});

t.check('the AltGr pair swapped is CAPLOKALTGR', () => {
	const layers = [
		...pair(q('a'), q('A')),
		...altgrPair(q('æ'), q('Æ')),
		caps('c3', ['alt_right'], q('Æ')),
		caps('c4', ['alt_right', 'shift'], q('æ'))
	];
	assert.equal(keyQ(layers).attributes, caplokaltgr);
});

t.check('any other Caps Lock behavior is a row of its own', () => {
	const rows = [
		[[caps('c0', [], q('A'))], [char('A'), char('A')]],
		[[caps('c1', ['shift'], q('a'))], [char('a'), char('a')]],
		[
			[caps('c0', [], q('x')), caps('c1', ['shift'], q('a'))],
			[char('x'), char('a')]
		],
		[
			[caps('c0', [], q('A')), caps('c1', ['shift'], q('y'))],
			[char('A'), char('y')]
		]
	];
	for (const [extra, expected] of rows) {
		const key = keyQ([...pair(q('a'), q('A')), ...extra]);
		assert.equal(key.attributes, sgcaps);
		assert.deepEqual(key.caps_cells, expected);
		assert.deepEqual(key.cells, [char('a'), char('A')]);
	}
});

t.check('a swapped Control or Kana pair has no attribute: it is a row', () => {
	for (const [id, mask] of [
		['control', C.MOD_BITS.ctrl],
		['kana', C.MOD_BITS.kana]
	]) {
		const layers = [
			...pair(q('a'), q('A')),
			layer(id, [id], q('b')),
			layer(`shift_${id}`, [id, 'shift'], q('B')),
			caps('c2', [id], q('B')),
			caps('c3', [id, 'shift'], q('b'))
		];
		const key = keyQ(layers);
		assert.equal(key.attributes, sgcaps, id);
		assert.deepEqual(key.columns, [0, 1, mask, mask | 1]);
		assert.deepEqual(key.caps_cells, [char('a'), char('A'), char('B'), char('b')]);
	}
});

t.check('a row beside a swapped pair sets SGCAPS alone', () => {
	const layers = [
		...pair(q('a'), q('A')),
		...altgrPair(q('æ'), q('Æ')),
		caps('c0', [], q('A')),
		caps('c1', ['shift'], q('a')),
		caps('c3', ['alt_right'], q('z'))
	];
	assert.equal(keyQ(layers).attributes, sgcaps);
});

t.check('a Caps Lock layer of a column that does not exist is compared with nothing', () => {
	const key = keyQ([layer('base', [], q('a')), caps('c1', ['shift'], q('A'))]);
	assert.equal(key.attributes, sgcaps);
	assert.deepEqual(key.caps_cells, [char('a')]);
});

t.check('a column that does not exist types nothing, as a disabled key does', () => {
	const layers = [
		layer('base', [], q('a')),
		caps('c0', [], { KeyQ: { disabled: true } }),
		caps('c1', ['shift'], q('a'))
	];
	assert.equal(keyQ(layers).attributes, caplok);
});

t.check('Caps Lock over a selector Windows has not is an unknown column', () => {
	const { omitted } = fromSource(doc([...pair(q('a')), caps('odd', ['meta'], q('A'))]));
	assert.deepEqual(omitted, [{ path: 'layers.odd', reason: 'no_windows_column' }]);
});

t.check('a Caps Lock layer lists only the alternatives of another column', () => {
	const extra = caps('c0', [], q('a'));
	extra.alternatives = [
		{ required: ['caps_lock'] },
		{ required: ['caps_lock', 'shift'] },
		{ required: [] }
	];
	const { omitted } = fromSource(doc([...pair(q('a')), extra]));
	const reason = 'alternative_selector_not_on_windows';
	assert.deepEqual(omitted, [
		{ path: 'layers.c0.alternatives[1]', reason },
		{ path: 'layers.c0.alternatives[2]', reason }
	]);
});

t.check('two Caps Lock layers of one column are refused', () => {
	const layers = [...pair(), caps('c0', [], {}), caps('again', [], {})];
	refused(() => fromSource(doc(layers)), 'source_column_duplicate', 'layers.again');
});

t.check('a key only a Caps Lock layer types is still a key', () => {
	const key = keyQ([...pair(), caps('c0', [], q('A'))]);
	assert.deepEqual(key.caps_cells, [char('A'), null]);
});

t.check('a Caps Lock mapping that types no character is said once', () => {
	const layers = [...pair(q('a'), q('A')), caps('c0', [], { KeyQ: { output: 'x' } })];
	assert.deepEqual(keyQ(layers).omitted, [
		{ path: 'layers.c0.keys.KeyQ', reason: 'not_a_character' }
	]);
});

t.check('a Caps Lock row holds no dead key or ligature, nor sits beside one', () => {
	const dead = [{ id: 'd', terminator: '^', rules: [{ input: 'a', text: 'â' }] }];
	for (const value of [{ dead_key: 'd' }, { text: 'ab' }]) {
		const layers = [...pair(q('a'), q('A')), caps('c0', [], { KeyQ: value })];
		refused(
			() => fromSource(doc(layers, { dead_keys: dead })),
			'source_caps_lock_row_dead_or_ligature',
			'keys.KeyQ'
		);
	}
	const layers = [
		...pair(q('a'), { KeyQ: { dead_key: 'd' } }),
		caps('c0', [], q('z')),
		caps('c1', ['shift'], q('z'))
	];
	refused(
		() => fromSource(doc(layers, { dead_keys: dead })),
		'source_caps_lock_row_beside_dead_key',
		'keys.KeyQ'
	);
});

t.check('key fields ask for the attributes too', () => {
	const fields = (value) => ({ keys: { KeyQ: value } });
	assert.equal(keyQ(pair(q('a')), fields({ caps_lock: 'shift' })).attributes, caplok);
	assert.equal(keyQ(pair(q('a')), fields({ caps_altgr: true })).attributes, caplokaltgr);
	assert.equal(keyQ(pair(q('a')), fields({ caps_lock: 'none', caps_altgr: false })).attributes, 0);
	refused(
		() => fromSource(doc(pair(q('a')), fields({ caps_lock: 'separate' }))),
		'source_sgcaps_unsupported',
		'keys.KeyQ'
	);
});

t.done();
