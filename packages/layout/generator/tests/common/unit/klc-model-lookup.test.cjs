// packages/layout/generator/tests/common/unit/klc-model-lookup.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Canonical Lookup Tests
 * DESCRIPTION:
 * Checks how windows-keyboard-layout.cjs reads the canonical keylayout:
 * 1. a list is an array or the {} the Lua encoder writes for an empty table;
 * 2. the first select that matches the held modifiers gives the keyMap;
 * 3. a key follows its keyMap's base chain, to a fixed depth;
 * 4. a cell is text, a dead key or nothing (control characters type nothing).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	buildModel,
	indexLayout,
	keyMapIndex,
	resolveCell
} = require('../../../src/common/windows-keyboard-layout.cjs');
const { keycodeTable, layoutFixture, select } = require('./lib/klc-model-fixtures.cjs');

// The macOS code of KeyA, the key every lookup below reads.
const KEY_A = 0;

/** A canonical keylayout whose parts a test replaces. */
function canonicalWith(parts) {
	return {
		schema: 1,
		map_set: 'main',
		default_index: 0,
		selects: [],
		key_map_sets: [{ id: 'main', key_maps: [{ index: 0, keys: [] }] }],
		actions: [],
		terminators: [],
		...parts
	};
}

/** What KeyA types in keyMap 0 of `key`, with the given actions. */
function cellOf(key, actions = []) {
	const keys = [{ code: KEY_A, ...key }];
	const canonical = canonicalWith({
		key_map_sets: [{ id: 'main', key_maps: [{ index: 0, keys }] }],
		actions
	});
	return resolveCell(indexLayout(canonical), 0, KEY_A);
}

/** keyMaps 0 to `links`, each based on the next, where only the last one has KeyA. */
function chain(links) {
	const maps = [];
	for (let index = 0; index < links; index++)
		maps.push({ index, base: { set: 'main', index: index + 1 }, keys: {} });
	maps.push({ index: links, keys: [{ code: KEY_A, output: 'z' }] });
	return indexLayout(canonicalWith({ key_map_sets: [{ id: 'main', key_maps: maps }] }));
}

/** The keyMap chosen with `pressed` held, for these selects and default 7. */
function chosen(selects, pressed) {
	return keyMapIndex(indexLayout(canonicalWith({ selects, default_index: 7 })), pressed);
}

test('only a schema 1 canonical form is read', () => {
	for (const canonical of [undefined, null, {}, canonicalWith({ schema: 2 })])
		assert.throws(() => indexLayout(canonical), {
			message: 'canonical keylayout must be schema 1'
		});
	assert.equal(keyMapIndex(indexLayout(canonicalWith({ default_index: 3 })), []), 3);
});

// Each list field: how a canonical form holds `value` there.
const LIST_FIELDS = [
	['key_map_sets', (value) => ({ key_map_sets: value })],
	['key_maps', (value) => ({ key_map_sets: [{ id: 'main', key_maps: value }] })],
	['keys', (value) => ({ key_map_sets: [{ id: 'main', key_maps: [{ index: 0, keys: value }] }] })],
	['actions', (value) => ({ actions: value })],
	['whens', (value) => ({ actions: [{ id: 'a', whens: value }] })],
	['terminators', (value) => ({ terminators: value })],
	['selects', (value) => ({ selects: value })],
	['modifiers', (value) => ({ selects: [{ index: 1, modifiers: value }] })],
	[
		'required',
		(value) => ({ selects: [{ index: 1, modifiers: [{ required: value, optional: [] }] }] })
	],
	[
		'optional',
		(value) => ({ selects: [{ index: 1, modifiers: [{ required: [], optional: value }] }] })
	]
];

for (const [field, partsWith] of LIST_FIELDS)
	test(`${field} is a list or an empty Lua table`, () => {
		for (const refused of [undefined, null, '', 'text', 5, true, { a: 1 }])
			assert.throws(() => indexLayout(canonicalWith(partsWith(refused))), {
				message: `canonical keylayout: ${field} must be a list`
			});
		// Everything the lookups read, without the canonical form kept beside it.
		const table = { ...indexLayout(canonicalWith(partsWith({}))), canonical: null };
		const array = { ...indexLayout(canonicalWith(partsWith([]))), canonical: null };
		assert.deepEqual(table, array);
	});

test('an empty Lua table is a list of nothing', () => {
	const layout = indexLayout(
		canonicalWith({ selects: {}, actions: {}, terminators: {}, key_map_sets: {} })
	);
	assert.deepEqual(layout.selects, []);
	assert.equal(layout.actions.size, 0);
	assert.equal(layout.terminators.size, 0);
	assert.equal(layout.sets.size, 0);
});

test('the keycode table lists follow the same rule', () => {
	const { canonical } = layoutFixture({ KeyA: { base: 'a', shift: 'A' } });
	const codesOf = (parts) =>
		buildModel(canonical, { ...keycodeTable(['KeyA']), ...parts }, 'iso').keys.map((k) => k.code);
	for (const field of ['conventions', 'keys', 'extra_keys'])
		assert.throws(() => codesOf({ [field]: { a: 1 } }), {
			message: `canonical keylayout: ${field} must be a list`
		});
	assert.deepEqual(codesOf({ extra_keys: {} }), ['KeyA']);
	assert.deepEqual(codesOf({ keys: {} }), []);
});

test('the first matching select wins, then the default keyMap', () => {
	const selects = [select(1, ['shift']), select(2, ['shift']), select(3, ['option'])];
	assert.equal(chosen(selects, ['shift']), 1);
	assert.equal(chosen(selects, ['option']), 3);
	assert.equal(chosen(selects, []), 7);
	assert.equal(chosen(selects, ['caps']), 7);
});

test('a select needs every required modifier and no other one', () => {
	const selects = [select(1, ['option', 'shift'])];
	assert.equal(chosen(selects, ['option', 'shift']), 1);
	assert.equal(chosen(selects, ['shift', 'option']), 1);
	assert.equal(chosen(selects, ['option']), 7);
	assert.equal(chosen(selects, ['shift']), 7);
	assert.equal(chosen(selects, ['option', 'shift', 'caps']), 7);
});

test('an optional modifier may be held or not', () => {
	const selects = [select(1, ['shift'], ['caps'])];
	assert.equal(chosen(selects, ['shift']), 1);
	assert.equal(chosen(selects, ['shift', 'caps']), 1);
	assert.equal(chosen(selects, ['caps']), 7);
	assert.equal(chosen(selects, ['shift', 'option']), 7);
	assert.equal(chosen([select(2, [], ['caps'])], []), 2);
});

test('any modifier combination of a select chooses its keyMap', () => {
	const selects = [
		{
			index: 4,
			modifiers: [
				{ required: ['shift'], optional: {} },
				{ required: ['caps'], optional: {} }
			]
		}
	];
	assert.equal(chosen(selects, ['shift']), 4);
	assert.equal(chosen(selects, ['caps']), 4);
	assert.equal(chosen(selects, ['caps', 'shift']), 7);
});

test('a key missing from a keyMap comes from its base, in any set', () => {
	const sets = [
		{
			id: 'main',
			key_maps: [
				{ index: 0, base: { set: 'latin', index: 2 }, keys: [{ code: 1, output: 's' }] },
				{ index: 1, base: { set: 'latin', index: 9 }, keys: [] }
			]
		},
		{
			id: 'latin',
			key_maps: [
				{
					index: 2,
					keys: [
						{ code: KEY_A, output: 'a' },
						{ code: 1, output: 'x' }
					]
				}
			]
		}
	];
	const layout = indexLayout(canonicalWith({ key_map_sets: sets }));
	assert.deepEqual(resolveCell(layout, 0, KEY_A), { kind: 'text', text: 'a' });
	assert.deepEqual(resolveCell(layout, 0, 1), { kind: 'text', text: 's' });
	assert.deepEqual(resolveCell(layout, 0, 2), { kind: 'none' });
	assert.deepEqual(resolveCell(layout, 1, KEY_A), { kind: 'none' });
	assert.deepEqual(resolveCell(layout, 8, KEY_A), { kind: 'none' });
});

test('a base chain is followed over eight links and refused at the ninth', () => {
	assert.deepEqual(resolveCell(chain(8), 0, KEY_A), { kind: 'text', text: 'z' });
	assert.throws(() => resolveCell(chain(9), 0, KEY_A), {
		message: 'keyMap base chain is too deep (cycle?)'
	});
});

test('an undefined keyMapSet is refused by name', () => {
	const missingRoot = indexLayout(canonicalWith({ map_set: 'other' }));
	assert.throws(() => resolveCell(missingRoot, 0, KEY_A), {
		message: "keyMapSet 'other' is not defined"
	});
	const key_maps = [{ index: 0, base: { set: 'gone', index: 0 }, keys: [] }];
	const missingBase = indexLayout(canonicalWith({ key_map_sets: [{ id: 'main', key_maps }] }));
	assert.throws(() => resolveCell(missingBase, 0, KEY_A), {
		message: "keyMapSet 'gone' is not defined"
	});
});

// The C0 controls, DEL and the C1 controls type nothing; their neighbours do.
const PRINTABLE_LIMITS = [
	['\u0000', false],
	['\u001f', false],
	['\u0020', true],
	['\u007e', true],
	['\u007f', false],
	['\u0080', false],
	['\u009f', false],
	['\u00a0', true],
	['', false],
	['a\u001f', false],
	['\u007fa', false],
	['ab', true],
	['\u{1f600}', true]
];

for (const [text, printable] of PRINTABLE_LIMITS) {
	const name = JSON.stringify(text).replace(/[\u007f-\u00a0]/g, (char) => {
		return `\\u${char.charCodeAt(0).toString(16).padStart(4, '0')}`;
	});
	test(`the output ${name} types ${printable ? 'text' : 'nothing'}`, () => {
		const action = { id: 'act', whens: [{ state: 'none', output: text }] };
		assert.deepEqual(
			cellOf({ output: text }),
			printable ? { kind: 'text', text } : { kind: 'none' }
		);
		assert.deepEqual(
			cellOf({ action: 'act' }, [action]),
			printable ? { kind: 'text', text, action: 'act' } : { kind: 'none' }
		);
	});
}

test('an action that enters a state from none is a dead key, whatever it outputs', () => {
	const dead = { kind: 'dead', state: 's1', action: 'act' };
	for (const when of [{ next: 's1' }, { next: 's1', output: 'x' }])
		assert.deepEqual(
			cellOf({ action: 'act' }, [{ id: 'act', whens: [{ state: 'none', ...when }] }]),
			dead
		);
});

test('an action that does nothing from none types nothing', () => {
	for (const whens of [{}, [{ state: 's1', output: 'x' }], [{ state: 'none' }]])
		assert.deepEqual(cellOf({ action: 'act' }, [{ id: 'act', whens }]), { kind: 'none' });
});

test('an undefined action is refused with its key', () => {
	assert.throws(() => cellOf({ action: 'gone' }, [{ id: 'act', whens: [] }]), {
		message: "key 0 uses undefined action 'gone'"
	});
});
