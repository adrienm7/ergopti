// packages/layout/keyviz/tests/common/unit/mutation_keylayout_model.test.js

/**
 * The view model built from small canonical forms: which layer each modifier
 * combination names, how a base chain is followed, what each kind of rule draws
 * in the neutral state and in a dead state, the order the model lists things in
 * and the refusal of a canonical form whose references are broken.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	KeylayoutError,
	buildLayoutModel,
	parseKeylayout,
	selectIndex
} from '../../../src/common/index.js';

// ==========================
// ======= 1/ Helpers =======
// ==========================

const select = (index, required, optional = []) => ({ index, modifiers: [{ required, optional }] });

/** A canonical form with one set `s`; `maps` gives the keyMaps by index. */
const canonical = (maps, rest = {}) => ({
	schema: 1,
	name: 'K',
	map_set: 's',
	default_index: 0,
	selects: [],
	key_map_sets: [
		{ id: 's', key_maps: Object.entries(maps).map(([index, map]) => ({ index: +index, ...map })) }
	],
	actions: [],
	terminators: [],
	...rest
});

/** Asserts that a form is refused with exactly this code and message. */
const refuses = (form, code, detail) =>
	assert.throws(
		() => buildLayoutModel(form),
		(error) => {
			assert.ok(error instanceof KeylayoutError, `${error}`);
			assert.equal(error.code, code);
			assert.equal(error.message, detail === undefined ? code : `${code}: ${detail}`);
			return true;
		}
	);

// =========================
// ======= 2/ Layers =======
// =========================

test('a keyMap is selected when exactly its modifiers are down', () => {
	const form = canonical(
		{},
		{
			default_index: 7,
			selects: [
				select(1, ['shift'], ['caps']),
				select(2, ['caps', 'option']),
				{
					index: 3,
					modifiers: [
						{ required: ['command'], optional: [] },
						{ required: ['control'], optional: [] }
					]
				},
				select(4, ['shift'])
			]
		}
	);
	assert.equal(selectIndex(form, ['shift']), 1, 'the first selection that matches');
	assert.equal(selectIndex(form, ['caps', 'shift']), 1, 'an optional modifier may be down');
	assert.equal(selectIndex(form, ['option', 'caps']), 2, 'in any order');
	assert.equal(selectIndex(form, ['control']), 3, 'any modifier entry of a selection');
	assert.equal(selectIndex(form, ['caps']), 7, 'a missing required modifier');
	assert.equal(selectIndex(form, ['shift', 'control']), 7, 'a modifier no entry mentions');
	assert.equal(selectIndex(form, []), 7);
});

test('ten keyMaps give ten layers, named and ordered simplest first', () => {
	const combinations = [
		['base', []],
		['shift', ['shift']],
		['option', ['option']],
		['shift_option', ['shift', 'option']],
		['caps', ['caps']],
		['caps_shift', ['caps', 'shift']],
		['caps_option', ['caps', 'option']],
		['caps_shift_option', ['caps', 'shift', 'option']],
		['command', ['command']],
		['control', ['control']]
	];
	const selects = combinations.map(([, modifiers], index) => select(index + 20, modifiers));
	const model = buildLayoutModel(canonical({}, { selects: selects.reverse() }));
	assert.deepEqual(
		model.layers,
		combinations.map(([id, modifiers], index) => ({ id, index: index + 20, modifiers }))
	);
	assert.deepEqual(model.combinations, Object.fromEntries(combinations.map(([id]) => [id, id])));
});

test('a combination that shares a keyMap points at the simplest layer of it', () => {
	const model = buildLayoutModel(
		canonical({}, { selects: [select(1, ['shift'], ['option']), select(2, ['caps'], ['shift'])] })
	);
	assert.deepEqual(
		model.layers.map((layer) => layer.id),
		['base', 'shift', 'caps']
	);
	assert.deepEqual(model.combinations, {
		base: 'base',
		shift: 'shift',
		option: 'base',
		shift_option: 'shift',
		caps: 'caps',
		caps_shift: 'caps',
		caps_option: 'base',
		caps_shift_option: 'base',
		command: 'base',
		control: 'base'
	});
});

test('a keyMap no usual combination reaches keeps one layer of its own', () => {
	const model = buildLayoutModel(
		canonical(
			{ 0: { keys: [] }, 5: { keys: [{ code: 0, output: 'x' }] } },
			{
				selects: [
					select(5, ['command', 'control'], ['caps']),
					select(5, ['command', 'option']),
					{ index: 6, modifiers: [] }
				]
			}
		)
	);
	assert.deepEqual(model.layers, [
		{ id: 'base', index: 0, modifiers: [] },
		{ id: 'keymap_5', index: 5, modifiers: ['command', 'control'] },
		{ id: 'keymap_6', index: 6, modifiers: [] }
	]);
	assert.deepEqual(model.keys, { KeyA: { keymap_5: { kind: 'text', text: 'x' } } });
});

// ========================
// ======= 3/ Cells =======
// ========================

test('a base chain is followed through other sets, the nearest key winning', () => {
	const form = canonical({
		0: { base: { set: 't', index: 4 }, keys: [{ code: 0, output: 'near' }] },
		// Not reachable from the default layer: its keys must not show up.
		1: { keys: [{ code: 3, output: 'unused' }] }
	});
	form.key_map_sets.push({
		id: 't',
		key_maps: [
			{
				index: 4,
				base: { set: 't', index: 5 },
				keys: [
					{ code: 0, output: 'far' },
					{ code: 1, output: 'middle' }
				]
			},
			{ index: 5, keys: [{ code: 2, output: 'end' }] }
		]
	});
	assert.deepEqual(buildLayoutModel(form).keys, {
		KeyA: { base: { kind: 'text', text: 'near' } },
		KeyS: { base: { kind: 'text', text: 'middle' } },
		KeyD: { base: { kind: 'text', text: 'end' } }
	});
});

test('control characters and an empty output are told apart from text', () => {
	const kind = (output) =>
		buildLayoutModel(canonical({ 0: { keys: [{ code: 0, output }] } })).keys.KeyA.base;
	for (const text of ['', '\u0000', '\u0008', '\u001F', '\u007F', '\u0085', '\u009F', 'a\r'])
		assert.deepEqual(kind(text), { kind: 'control', text }, JSON.stringify(text));
	for (const text of [' ', '~', '\u00A0', 'é', 'ab', '\u202F'])
		assert.deepEqual(kind(text), { kind: 'text', text }, JSON.stringify(text));
});

test('each rule of an action draws text, a dead key or nothing', () => {
	const rules = {
		text: { output: 'x' },
		dead: { next: 'd' },
		deadWithOutput: { next: 'd', output: 'x' },
		deadWithoutTerminator: { next: 'e' },
		backToNeutral: { next: 'none', output: 'y' },
		emptyNext: { next: '', output: 'z' },
		nothing: {}
	};
	const ids = Object.keys(rules);
	const model = buildLayoutModel(
		canonical(
			{ 0: { keys: ids.map((action, code) => ({ code, action })) } },
			{
				actions: ids.map((id) => ({ id, whens: [{ state: 'none', ...rules[id] }] })),
				terminators: [{ state: 'd', output: '^' }]
			}
		)
	);
	// Codes 0 to 6 are A S D F H G Z on every Apple board.
	assert.deepEqual(model.keys, {
		KeyA: { base: { kind: 'text', text: 'x' } },
		KeyS: { base: { kind: 'dead', state: 'd', terminator: '^' } },
		KeyD: { base: { kind: 'dead', state: 'd', terminator: '^' } },
		KeyF: { base: { kind: 'dead', state: 'e', terminator: '' } },
		KeyH: { base: { kind: 'text', text: 'y' } },
		KeyG: { base: { kind: 'text', text: 'z' } }
	});
});

test('dead states come from the rules and from the terminators, sorted', () => {
	const model = buildLayoutModel(
		canonical(
			{
				0: {
					keys: [
						{ code: 0, action: 'a' },
						{ code: 1, output: 's' }
					]
				}
			},
			{
				actions: [
					{
						id: 'a',
						whens: [
							{ state: 'z', output: 'ẑ' },
							{ state: 'none', output: 'a' },
							{ state: 'b', output: 'ḃ' }
						]
					}
				],
				terminators: [
					{ state: 'm', output: '´' },
					{ state: 'b', output: '˙' }
				]
			}
		)
	);
	assert.deepEqual(Object.keys(model.deadKeys), ['b', 'm', 'z']);
	assert.deepEqual(model.deadKeys, {
		b: { state: 'b', terminator: '˙', keys: { KeyA: { base: { kind: 'text', text: 'ḃ' } } } },
		m: { state: 'm', terminator: '´', keys: {} },
		z: { state: 'z', terminator: '', keys: { KeyA: { base: { kind: 'text', text: 'ẑ' } } } }
	});
});

test('keys are listed by key code, and the codes no board draws apart', () => {
	const codes = [122, 49, 36, 7, 0, 200, 18, 5];
	const model = buildLayoutModel(
		canonical({ 0: { keys: codes.map((code) => ({ code, output: 'x' })) } })
	);
	assert.deepEqual(Object.keys(model.keys), ['KeyA', 'KeyG', 'KeyX', 'Digit1', 'Space']);
	assert.deepEqual(model.unmappedCodes, [36, 122, 200]);
	assert.equal(model.name, 'K');
	assert.equal(model.convention, 'ansi');
});

test('parsing a text reads it, then builds its model with the same options', () => {
	const text =
		'<keyboard name="T"><layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"/><keyMapSet id="s"><keyMap index="0"><key code="10" output="@"/></keyMap></keyMapSet></keyboard>';
	const cell = { base: { kind: 'text', text: '@' } };
	assert.deepEqual(parseKeylayout(text).keys, { IntlBackslash: cell });
	assert.deepEqual(parseKeylayout(text, { convention: 'iso' }).keys, { Backquote: cell });
});

// ===========================
// ======= 4/ Refusals =======
// ===========================

test('a form of another schema is refused', () => {
	refuses(undefined, 'keylayout_schema', 'undefined');
	refuses(null, 'keylayout_schema', 'null');
	refuses({ ...canonical({}), schema: 2 }, 'keylayout_schema', '2');
});

test('a base that leads nowhere or back to itself is refused', () => {
	const based = (set, index) => ({ base: { set, index }, keys: [] });
	refuses(canonical({ 0: based('ghost', 0) }), 'keylayout_undefined_base', 'ghost/0');
	refuses(canonical({ 0: based('s', 9) }), 'keylayout_undefined_base', 's/9');
	refuses(canonical({ 0: based('s', 1), 1: based('s', 9) }), 'keylayout_undefined_base', 's/9');
	refuses(canonical({ 0: based('s', 0) }), 'keylayout_base_cycle');
	refuses(
		canonical({ 0: { keys: [] }, 1: based('s', 2), 2: based('s', 1) }),
		'keylayout_base_cycle'
	);
});

test('a key whose action is not defined is refused, in any keyMap', () => {
	const ghost = {
		keys: [
			{ code: 0, output: 'x' },
			{ code: 1, action: 'ghost' }
		]
	};
	refuses(canonical({ 0: { keys: [] }, 9: ghost }), 'keylayout_undefined_action', 'ghost');
});
