// packages/layout/generator/tests/common/unit/reader-dead-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Dead Key Tests
 * DESCRIPTION:
 * Checks how the reader reads what a character cell or a key points to, from
 * hand-made images (lib/reader-fixtures.cjs): the dead keys and their chains,
 * the ligatures, and the names of keys. Each refusal stands beside the nearest
 * image that is accepted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	DEAD,
	FOLLOW,
	LIG,
	NONE,
	layoutOf,
	oneTable,
	read,
	refused,
	small,
	smallLayout
} = require('./lib/reader-fixtures.cjs');

// ===================================
// ===== 1/ Dead keys
// ===================================

const RULES = [[0x5e, 0x61, 0xe2, 0]];

test('a dead cell takes its dead key from the next row', () => {
	const fault = 'dead cell without its dead row';
	const key = [0xdd, 0, DEAD];
	refused(small({ dead: RULES, tables: oneTable(1, key) }), fault, 'vk 0xdd');
	refused(small({ dead: RULES, tables: oneTable(1, key, [0x41, 0, 0x5e]) }), fault, 'vk 0xdd');
	const { keys } = layoutOf({
		dead: RULES,
		tables: oneTable(1, key, [FOLLOW, 0, 0x5e], [0x41, 0, 0x61])
	});
	assert.deepEqual(keys, [
		{ vk: 0xdd, attributes: 0, cells: [{ dead: 0x5e }] },
		{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }] }
	]);
});

test('a dead row is empty under a live cell', () => {
	const pair = (under) => ({
		modNumber: [0, 1],
		dead: RULES,
		tables: oneTable(2, [0xdd, 0, 0x5b, DEAD], [FOLLOW, 0, under, 0x5e])
	});
	refused(small(pair(0x5b)), 'dead row holds a character under a live cell');
	assert.deepEqual(layoutOf(pair(NONE)).keys[0].cells, [{ char: 0x5b }, { dead: 0x5e }]);
});

test('a dead SGCAPS key has its dead row, then its Caps row', () => {
	const rows = [
		[0xdd, 2, DEAD],
		[FOLLOW, 0, 0x5e],
		[FOLLOW, 0, 0x7e]
	];
	assert.deepEqual(layoutOf({ dead: RULES, tables: oneTable(1, ...rows) }).keys, [
		{ vk: 0xdd, attributes: 2, cells: [{ dead: 0x5e }], caps_cells: [{ char: 0x7e }] }
	]);
	refused(
		small({ dead: RULES, tables: oneTable(1, ...rows.slice(0, 2)) }),
		'SGCAPS key without its Caps row'
	);
});

test('a Caps row holds no dead cell', () => {
	const fault = 'dead cell in a Caps row';
	const rows = (caps) => [
		[0x32, 2, 0x32],
		[FOLLOW, 0, caps]
	];
	const second = (caps) => [...smallLayout().tables, { columns: 1, rows: rows(caps) }];
	refused(small({ dead: RULES, tables: oneTable(1, ...rows(DEAD)) }), fault, 'vk 0x32');
	refused(small({ dead: RULES, tables: second(DEAD) }), fault, 'vk 0x32');
	// The accent itself, as a plain character, is accepted.
	const { keys } = layoutOf({ dead: RULES, tables: oneTable(1, ...rows(0x5e)) });
	assert.deepEqual(keys[0].caps_cells, [{ char: 0x5e }]);
});

test('a dead cell names a dead key that has rules', () => {
	const tables = (dead) => oneTable(1, [0xdd, 0, DEAD], [FOLLOW, 0, dead]);
	refused(small({ dead: RULES, tables: tables(0xa8) }), 'dead cell without rules');
	refused(small({ dead: null, tables: tables(0x5e) }), 'dead cell without rules');
	assert.deepEqual(layoutOf({ dead: RULES, tables: tables(0x5e) }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }] }
	]);
});

test('a dead cell of an extra table names a dead key that has rules', () => {
	const tables = (dead) => [
		...smallLayout().tables,
		{
			columns: 1,
			rows: [
				[0x60, 0, DEAD],
				[FOLLOW, 0, dead]
			]
		}
	];
	refused(small({ dead: RULES, tables: tables(0xa8) }), 'dead cell without rules');
	assert.deepEqual(layoutOf({ dead: RULES, tables: tables(0x5e) }).extra_keys, [
		{ vk: 0x60, attributes: 0, cells: [{ dead: 0x5e }] }
	]);
});

test('dead rules are grouped by accent, whatever its value', () => {
	const dead = [
		[0xe000, 0x61, 0xe2, 0],
		[0x5e, 0x62, 0x1e03, 0],
		[0xe000, 0xfffe, 0x65, 0]
	];
	assert.deepEqual(layoutOf({ dead }).dead_keys, [
		{
			dead: 0xe000,
			rules: [
				{ base: 0x61, result: 0xe2 },
				{ base: 0xfffe, result: 0x65 }
			]
		},
		{ dead: 0x5e, rules: [{ base: 0x62, result: 0x1e03 }] }
	]);
	assert.deepEqual(layoutOf({ dead: [] }).dead_keys, []);
});

test('the only dead-key flag is the chain to another dead key', () => {
	const flags = (value) => ({ dead: [[0x5e, 0x61, 0x5e, value]] });
	for (const value of [2, 3, 0x8000, 0x8001])
		refused(small(flags(value)), 'unknown dead-key flags');
	assert.deepEqual(layoutOf(flags(1)).dead_keys[0].rules, [
		{ base: 0x61, result: 0x5e, dead: true }
	]);
	assert.deepEqual(layoutOf(flags(0)).dead_keys[0].rules, [{ base: 0x61, result: 0x5e }]);
});

test('a chain leads to a dead key that has rules', () => {
	const to = (result, flags) => ({ dead: [...RULES, [0x5e, 0x5e, result, flags]] });
	refused(small(to(0xa8, 1)), 'a dead chain to no dead key');
	assert.equal(layoutOf(to(0xa8, 0)).dead_keys[0].rules[1].result, 0xa8);
	assert.equal(layoutOf(to(0x5e, 1)).dead_keys[0].rules[1].dead, true);
});

test('a dead name belongs to a dead key', () => {
	const fault = 'a dead name without its dead key';
	refused(small({ dead: RULES, namesDead: ['^HAT', '\u00a8UMLAUT'] }), fault);
	refused(small({ namesDead: ['^HAT'] }), fault);
	assert.deepEqual(layoutOf({ dead: RULES, namesDead: ['^HAT'] }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }], name: 'HAT' }
	]);
	// A name is optional: a dead key without one has no name at all.
	assert.deepEqual(layoutOf({ dead: RULES, namesDead: [] }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }] }
	]);
});

// ===================================
// ===== 2/ Ligatures
// ===================================

const ligated = (entries, max = 2, unit = LIG) => ({
	modNumber: [0, 1],
	tables: oneTable(2, [0x4f, 0, 0x6f, unit]),
	ligatures: { max, entries }
});

test('a ligature cell takes the entry of its key and column', () => {
	const found = layoutOf(
		ligated(
			[
				[0x4f, 0, 1, 2, 3],
				[0x50, 1, 4, 5, 6],
				[0x4f, 1, 0x6f, 0x65, NONE]
			],
			3
		)
	);
	assert.deepEqual(found.keys[0].cells, [{ char: 0x6f }, { ligature: [0x6f, 0x65] }]);
});

test('a ligature cell needs an entry for both its key and its column', () => {
	const fault = 'ligature cell without its entry';
	refused(small(ligated([[0x50, 1, 1, 2]])), fault, 'vk 0x4f');
	refused(small(ligated([[0x4f, 0, 1, 2]])), fault, 'vk 0x4f');
	refused(small(ligated([])), fault, 'vk 0x4f');
	refused(small({ ...ligated([]), ligatures: null }), fault, 'vk 0x4f');
	// The same table is accepted when no cell asks for the missing entry.
	assert.deepEqual(layoutOf(ligated([], 2, 0x4f)).keys[0].cells[1], { char: 0x4f });
});

test('a ligature may also sit in a Caps row', () => {
	const { keys } = layoutOf({
		modNumber: [0, 1],
		tables: oneTable(2, [0x4f, 2, 0x6f, 0x4f], [FOLLOW, 0, 0x4f, LIG]),
		ligatures: { max: 2, entries: [[0x4f, 1, 0x4f, 0x45]] }
	});
	assert.deepEqual(keys[0].caps_cells, [{ char: 0x4f }, { ligature: [0x4f, 0x45] }]);
});

test('cbLgEntry is four bytes and nLgMax units', () => {
	const fault = 'cbLgEntry does not match nLgMax';
	const image = () => small(ligated([[0x4f, 1, 1, 2]]));
	for (const size of [0, 6, 7, 9, 10]) refused(image().poke('nLgMax', 1, 1, size), fault);
	refused(image().poke('nLgMax', 0, 1, 3), fault);
	assert.deepEqual(read(image()).layout.keys[0].cells[1], { ligature: [1, 2] });
});

test('ligature sizes come with a ligature table', () => {
	const fault = 'ligature sizes without a ligature table';
	refused(small().poke('nLgMax', 0, 1, 2), fault);
	refused(small().poke('nLgMax', 1, 1, 8), fault);
});

// ===================================
// ===== 3/ Names
// ===================================

test('a key name list ends on a zero scan code without text', () => {
	const names = [
		[0, 'None'],
		[0x1d, 'Ctrl']
	];
	for (const [name, key] of [
		['names', 'key_names'],
		['namesExt', 'key_names_ext']
	])
		for (const arch of ['x86', 'x64'])
			assert.deepEqual(read(small({ [name]: names }, {}, arch)).layout[key], [
				{ sc: 0, name: 'None' },
				{ sc: 0x1d, name: 'Ctrl' }
			]);
});

test('a key name has its text', () => {
	const fault = 'key name without text';
	refused(small({ names: [] }).poke('pKeyNames[0]', 0, 1, 0x1d), fault, 'pKeyNames');
	refused(small({ namesExt: [] }).poke('pKeyNamesExt[0]', 0, 1, 1), fault, 'pKeyNamesExt');
	assert.deepEqual(layoutOf({ names: [] }).key_names, []);
});

test('a text has at most 4096 characters', () => {
	const longest = 'x'.repeat(4096);
	const fault = 'unterminated string';
	assert.equal(layoutOf({ names: [[1, longest]] }).key_names[0].name, longest);
	refused(small({ names: [[1, `${longest}x`]] }), fault, 'pKeyNames');
	refused(small({ namesExt: [[1, `${longest}x`]] }), fault, 'pKeyNamesExt');
	refused(small({ dead: RULES, namesDead: [`^${longest}`] }), fault, 'pKeyNamesDead');
	assert.deepEqual(layoutOf({ names: [[1, '']] }).key_names, [{ sc: 1, name: '' }]);
});
