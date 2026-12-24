// tools/test/test-editor-mutation-emulation-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Refusal Tests
 * DESCRIPTION:
 * Holds source_emulation.js to refusing every malformed table with the place
 * that is wrong.
 *
 * FEATURES & RATIONALE:
 * 1. Small tables, one rule each: a wrong decision names the rule it breaks,
 *    which the shared corpus vectors (one large table) cannot do.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Engine,
	test,
	NONE,
	text,
	key,
	hold,
	took,
	left,
	table,
	layer,
	start,
	press,
	refused,
	MAGIC,
	report
} = require('./lib/editor-mutation-emulation.cjs');

// ===========================
// ======= 1/ Refusals =======
// ===========================

test('a table of another format or version, or none, is refused', () => {
	const message = 'The layout emulation table is not an ergopti-layout-emulation version 1 table.';
	for (const value of [undefined, null, {}, table({ version: 2 }), table({ format: 'other' })])
		assert.throws(() => Engine.compile(value), { name: 'Error', message });
});

test('a table without records compiles, keeps its layout and leaves every key alone', () => {
	const model = Engine.compile(table({ layout: 'mine' }));
	assert.equal(model.layout, 'mine');
	assert.deepEqual([model.layers, model.shortcuts], [[], []]);
	assert.deepEqual(press(Engine.newSession(model), 'KeyA'), left());
});

test('a session needs a compiled table', () => {
	const message = 'A session needs a compiled table.';
	for (const value of [undefined, null, {}, { layers: {} }])
		assert.throws(() => Engine.newSession(value), { name: 'Error', message });
});

test('a malformed mapping is refused where it stands', () => {
	const at = (mapping) => ({ ...MAGIC, layers: [layer('base', [], { KeyA: mapping })] });
	for (const mapping of [
		null,
		undefined,
		'a',
		{},
		{ repeat: 3 },
		{ repeat: 1, text: '' },
		{ repeat: 1, text: 5 },
		{ repeat: 2, text: null },
		{ magic: 'unknown' },
		{ magic: 5 },
		{ magic: 'star', text: '' },
		{ magic: 'star', text: 5 },
		{ text: 5 },
		{ text: 'a', compose: 5 },
		{ key: 5 },
		{ disabled: false },
		{ disabled: 'yes' },
		{ dead_key: 'unknown' }
	])
		refused(at(mapping), 'The emulation table holds a malformed mapping at layers.base.KeyA.');
});

test('a layer answers dead keys with texts and dead keys only', () => {
	const at = (mapping) => ({
		layers: [layer('base', [], {}, { compose_keys: { KeyA: mapping } })]
	});
	for (const mapping of [null, 5, { key: 'KeyB' }, { disabled: true }, { dead_key: 5 }])
		refused(
			at(mapping),
			'The emulation table holds a malformed mapping at layers.base.compose_keys.KeyA.'
		);
});

test('malformed magic tables are refused', () => {
	const magic = (value, longest = 3) => ({ magic: value, magic_types_max: longest });
	const malformed = 'The emulation table holds malformed magic keys.';
	for (const value of [null, 5, []]) refused(magic(value), malformed);
	const missing = 'The emulation table holds magic keys without magic_types_max.';
	const one = { m: { rules: [], fallback: '' } };
	for (const longest of [undefined, null, 0, -1, 1.5, '3'])
		refused({ magic: one, magic_types_max: longest }, missing);
	assert.doesNotThrow(() => Engine.compile(table({ magic: {} })), 'no magic key needs no bound');
	assert.doesNotThrow(() => Engine.compile(table(magic(one, 1))));
	for (const entry of [null, {}, { rules: {}, fallback: '' }, { rules: [] }])
		refused(magic({ m: entry }), 'The emulation table holds a malformed magic key at magic.m.');
	refused(
		magic({ m: { rules: [], fallback: 'four' } }),
		'The emulation table holds a fallback longer than 3 characters at magic.m.'
	);
	const ok = { after: 'a', types: '😀😀😀' };
	assert.doesNotThrow(() =>
		Engine.compile(table(magic({ m: { rules: [ok], fallback: '😀😀😀' } })))
	);
	for (const rule of [
		null,
		{ types: 'b' },
		{ after: 5, types: 'b' },
		{ after: '', types: 'b' },
		{ after: 'a' },
		{ after: 'a', types: 5 },
		{ after: 'a', types: ['b'] },
		{ after: 'a', types: '' },
		{ after: 'a', types: 'four' }
	])
		refused(
			magic({ m: { rules: [ok, rule], fallback: '' } }),
			'The emulation table holds a malformed rule at magic.m.rules[1].'
		);
});

test('malformed dead keys are refused', () => {
	for (const value of [null, 5, []])
		refused({ dead_keys: value }, 'The emulation table holds malformed dead keys.');
	const dead = (value) => ({ dead_keys: { acute: value } });
	for (const value of [null, undefined, 5, {}, { terminator: 5, inputs: {}, dead_inputs: {} }])
		refused(dead(value), 'The emulation table holds a malformed dead key at dead_keys.acute.');
	for (const [field, other] of [
		['inputs', 'dead_inputs'],
		['dead_inputs', 'inputs']
	]) {
		for (const rules of [null, undefined, 5, []])
			refused(
				dead({ terminator: '', [other]: {}, [field]: rules }),
				`The emulation table holds a malformed dead key at dead_keys.acute.${field}.`
			);
		for (const rule of [
			null,
			undefined,
			5,
			{},
			{ text: 5 },
			{ text: 5, next: 'acute' },
			{ next: 'unknown' },
			{ text: 'x', next: 'unknown' }
		])
			refused(
				dead({ terminator: '', [other]: {}, [field]: { a: rule } }),
				`The emulation table holds a malformed dead key at dead_keys.acute.${field}.a.`
			);
	}
});

test('malformed custom modifiers are refused', () => {
	const malformed = 'The emulation table holds a malformed custom modifier.';
	for (const modifier of [{ id: 5, mode: 'held' }, { id: 'nav', mode: 'sticky' }, { id: 'nav' }])
		refused({ modifiers: [modifier] }, malformed);
	refused(
		{
			modifiers: [
				{ id: 'nav', mode: 'held', keys: ['KeyN', 'KeyM'] },
				{ id: 'num', mode: 'locked', keys: ['KeyM'] }
			]
		},
		'Two custom modifiers share the key KeyM.'
	);
	// A modifier no key holds is still one a tap-hold can hold.
	const session = start({
		modifiers: [
			{ id: 'nav', mode: 'held' },
			{ id: 'num', mode: 'held' }
		],
		layers: [layer('nav', ['nav'], { KeyA: { text: 'n' } })],
		tap_holds: [{ key: 'Space', tap: { text: ' ' }, hold_modifier: 'nav', threshold_ms: 1 }]
	});
	press(session, 'Space');
	assert.deepEqual(press(session, 'KeyA', NONE, 1), took(text('n')));
});

test('malformed layers are refused', () => {
	const malformed = 'The emulation table holds a malformed layer.';
	for (const value of [
		{ id: 5, selectors: [], keys: {} },
		{ id: 'a', selectors: {}, keys: {} },
		{ id: 'a', selectors: [] }
	])
		refused({ layers: [value] }, malformed);
	const good = layer('good', [], {});
	const bad = (selector) => ({
		layers: [good, { ...good, id: 'bad', selectors: [good.selectors[0], selector] }]
	});
	for (const selector of [{ required: [] }, { optional: [] }])
		refused(bad(selector), 'The emulation table holds no modifier list at layers[1].selectors[1].');
	for (const [selector, id] of [
		[{ required: ['nav'], optional: [] }, 'nav'],
		[{ required: [], optional: ['num_lock'] }, 'num_lock'],
		[{ required: ['shift_middle'], optional: [] }, 'shift_middle'],
		[{ required: ['shift_left_x'], optional: [] }, 'shift_left_x'],
		[{ required: ['x\nshift_left'], optional: [] }, 'x\nshift_left'],
		[{ required: ['shift', 5], optional: [] }, '5'],
		[{ required: [['shift_left']], optional: [] }, 'shift_left']
	])
		refused(
			bad(selector),
			`The emulation table names the unknown modifier '${id}' at layers[1].selectors[1].`
		);
});

test('every modifier a source can name is known', () => {
	for (const id of ['kana', 'caps_lock', 'alt_right', 'alt_left', 'control_right', 'meta', 'mine'])
		assert.doesNotThrow(() =>
			Engine.compile(
				table({
					modifiers: [{ id: 'mine', mode: 'held', keys: [] }],
					layers: [layer('one', [id], {})]
				})
			)
		);
});

test('malformed shortcuts are refused', () => {
	const good = { key: 'KeyA', modifiers: [], send_key: 'KeyB', send_modifiers: [] };
	const at = (change) => ({ shortcuts: [good, { ...good, ...change }] });
	for (const change of [{ key: 5 }, { send_key: undefined }])
		refused(at(change), 'The emulation table holds a malformed shortcut at shortcuts[1].');
	for (const field of ['modifiers', 'send_modifiers']) {
		refused(
			at({ [field]: undefined }),
			'The emulation table holds no modifier list at shortcuts[1].'
		);
		refused(
			at({ [field]: ['nav'] }),
			"The emulation table names the unknown modifier 'nav' at shortcuts[1]."
		);
	}
});

test('malformed tap-holds are refused', () => {
	const good = { key: 'Space', tap: { text: ' ' }, hold_modifier: 'shift', threshold_ms: 1 };
	const at = (change) => ({
		...MAGIC,
		modifiers: [{ id: 'nav', mode: 'held', keys: ['KeyN'] }],
		tap_holds: [good, { ...good, key: 'Enter', ...change }]
	});
	for (const change of [
		{ key: 5 },
		{ threshold_ms: 0 },
		{ threshold_ms: -1 },
		{ threshold_ms: 1.5 },
		{ threshold_ms: '200' },
		{ threshold_ms: undefined }
	])
		refused(at(change), 'The emulation table holds a malformed tap-hold at tap_holds[1].');
	for (const change of [{ hold_modifier: undefined }, { hold_layer: 'nav' }])
		refused(at(change), 'A tap-hold of the emulation table needs one hold at tap_holds[1].');
	refused(
		at({ hold_modifier: undefined, hold_layer: 'nowhere' }),
		"A tap-hold holds the unknown layer 'nowhere'."
	);
	refused(at({ hold_modifier: 'nowhere' }), "A tap-hold holds the unknown modifier 'nowhere'.");
	refused(at({ key: 'Space' }), 'The key Space has two roles in the emulation table.');
	refused(at({ key: 'KeyN' }), 'The key KeyN has two roles in the emulation table.');
	for (const tap of [undefined, {}, { repeat: 1 }, { repeat: 1, text: 'r' }, { magic: 'star' }])
		refused(at({ tap }), 'The emulation table holds a malformed mapping at tap_holds[1].tap.');
});

test('malformed remaps are refused', () => {
	for (const remap of [{ key: 5, to: 'End' }, { key: 'Home' }])
		refused({ remaps: [remap] }, 'The emulation table holds a malformed remap.');
});

report('refusals');
