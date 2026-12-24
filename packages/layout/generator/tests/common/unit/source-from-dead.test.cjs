// packages/layout/generator/tests/common/unit/source-from-dead.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source to Dead Keys Tests
 * DESCRIPTION:
 * Checks the dead keys fromSource writes:
 * 1. the character of each: its terminator, or a private-use one (U+E000 up)
 *    when the terminator is not one free UTF-16 unit;
 * 2. the rules: one unit in, one unit or one dead key out, the first of an
 *    input kept, and what each omitted rule says;
 * 3. the rule Windows needs on a dead key that has none left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { layer, convert, assertRefused } = require('./lib/source-fixtures.cjs');

/** The dead keys and the omissions of a source holding only dead keys. */
function dead(deadKeys) {
	const { model, omitted } = convert({ dead_keys: deadKeys });
	return { deadKeys: model.dead_keys, omitted };
}
const RULES = [{ input: 'a', text: 'b' }];
const TABLE_RULES = [{ base: 0x61, result: 0x62 }];
const privateCharacter = (id) => ({
	path: `dead_keys.${id}.terminator`,
	reason: 'dead_key_private_character'
});

// =====================================
// ======= 1/ Dead characters ==========
// =====================================

test('a dead key is its terminator when that is one free unit, else a private character', () => {
	const cases = [
		['empty', '', 0xe001],
		['pair', '😀', 0xe003],
		['circumflex', '^', 0x5e],
		['again', '^', 0xe004],
		// Terminators declared after the private ones are still skipped by them.
		['first_private', '\ue000', 0xe000],
		['third_private', '\ue002', 0xe002],
		['two_letters', 'ab', 0xe005]
	];
	assert.deepEqual(dead(cases.map(([id, terminator]) => ({ id, terminator, rules: RULES }))), {
		deadKeys: cases.map(([, , unit]) => ({ dead: unit, rules: TABLE_RULES })),
		omitted: ['empty', 'pair', 'again', 'two_letters'].map(privateCharacter)
	});
});

test('a key and a chain name the private character of their dead key', () => {
	const { model } = convert({
		layers: [layer('base', [], { KeyA: { dead_key: 'chained' } })],
		dead_keys: [
			{ id: 'circumflex', terminator: '^', rules: [{ input: 'x', next: 'chained' }] },
			{ id: 'chained', name: 'CHAINED', terminator: '', rules: RULES }
		]
	});
	assert.deepEqual(model.keys, [{ vk: 0x41, attributes: 0, cells: [{ dead: 0xe000 }] }]);
	assert.deepEqual(model.dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x78, result: 0xe000, dead: true }] },
		{ dead: 0xe000, name: 'CHAINED', rules: TABLE_RULES }
	]);
});

test('the private characters end at U+F8FF', () => {
	// kbd.h reserves U+F000 to U+F002: terminators take them, so the private characters fill
	// every other place, and the model then refuses the reserved terminator itself.
	const reserved = ['\uf000', '\uf001', '\uf002'];
	const deadKeys = (count) => [
		...reserved.map((terminator, i) => ({ id: `reserved_${i}`, terminator, rules: RULES })),
		...Array.from({ length: count }, (_, i) => ({ id: `d${i}`, terminator: '', rules: RULES }))
	];
	const free = 0xf8ff - 0xe000 + 1 - reserved.length;
	assert.throws(() => dead(deadKeys(free)), {
		name: 'ModelError',
		code: 'kbd_unit_reserved',
		path: 'dead_keys[0].dead'
	});
	assertRefused(() => dead(deadKeys(free + 1)), 'source_dead_private_units', `dead_keys.d${free}`);
});

// =====================================
// ======= 2/ Rules ====================
// =====================================

test('a rule pairs one unit with one unit or one dead key', () => {
	assert.deepEqual(
		dead([
			{
				id: 'circumflex',
				terminator: '^',
				rules: [
					{ input: 'a', text: 'â' },
					{ input: 'ab', text: 'x' },
					{ input: '', text: 'x' },
					{ input: 'é', text: 'xy' },
					{ input: 'è', text: '' },
					{ input: 'u', next: 'grave' },
					{ input_dead_key: 'grave', text: '\u1ea7' },
					{ input_dead_key: 'circumflex', next: 'grave' },
					{ input_dead_key: 'long', text: 'xy' }
				]
			},
			{ id: 'grave', terminator: '`', rules: RULES },
			{ id: 'long', terminator: '~', rules: RULES }
		]),
		{
			deadKeys: [
				{
					dead: 0x5e,
					rules: [
						{ base: 0x61, result: 0xe2 },
						{ base: 0x75, result: 0x60, dead: true },
						{ base: 0x60, result: 0x1ea7 },
						{ base: 0x5e, result: 0x60, dead: true }
					]
				},
				{ dead: 0x60, rules: TABLE_RULES },
				{ dead: 0x7e, rules: TABLE_RULES }
			],
			omitted: [
				{ path: 'dead_keys.circumflex.rules[ab]', reason: 'dead_input_not_one_unit' },
				{ path: 'dead_keys.circumflex.rules[]', reason: 'dead_input_not_one_unit' },
				{ path: 'dead_keys.circumflex.rules[é]', reason: 'dead_result_not_one_unit' },
				{ path: 'dead_keys.circumflex.rules[è]', reason: 'dead_result_not_one_unit' },
				{ path: 'dead_keys.circumflex.rules[@long]', reason: 'dead_result_not_one_unit' }
			]
		}
	);
});

test('the first rule of a character is kept, and another one said only when it differs', () => {
	assert.deepEqual(
		dead([
			{
				id: 'circumflex',
				terminator: '^',
				rules: [
					{ input: 'a', text: 'â' },
					{ input: 'a', text: 'â' },
					{ input: 'a', text: 'x' },
					{ input: '`', next: 'grave' },
					{ input_dead_key: 'grave', next: 'grave' },
					// The same character, typed instead of entering the dead key.
					{ input_dead_key: 'grave', text: '`' }
				]
			},
			{ id: 'grave', terminator: '`', rules: RULES }
		]),
		{
			deadKeys: [
				{
					dead: 0x5e,
					rules: [
						{ base: 0x61, result: 0xe2 },
						{ base: 0x60, result: 0x60, dead: true }
					]
				},
				{ dead: 0x60, rules: TABLE_RULES }
			],
			omitted: [
				{ path: 'dead_keys.circumflex.rules[a]', reason: 'dead_input_conflict' },
				{ path: 'dead_keys.circumflex.rules[@grave]', reason: 'dead_input_conflict' }
			]
		}
	);
});

// =====================================
// ======= 3/ Dead keys without a rule =
// =====================================

test('a dead key without a Windows rule types its terminator with Space', () => {
	assert.deepEqual(
		dead([
			{ id: 'circumflex', terminator: '^', rules: [] },
			{ id: 'letters', terminator: 'xy', rules: [{ input: 'ab', text: 'c' }] },
			{ id: 'empty', terminator: '', rules: [] }
		]),
		{
			deadKeys: [
				{ dead: 0x5e, rules: [{ base: 0x20, result: 0x5e }] },
				{ dead: 0xe000, rules: [{ base: 0x20, result: 0x78 }] },
				{ dead: 0xe001, rules: [{ base: 0x20, result: 0xe001 }] }
			],
			omitted: [
				privateCharacter('letters'),
				privateCharacter('empty'),
				{ path: 'dead_keys.circumflex', reason: 'dead_key_without_windows_rule' },
				{ path: 'dead_keys.letters.rules[ab]', reason: 'dead_input_not_one_unit' },
				{ path: 'dead_keys.letters', reason: 'dead_key_without_windows_rule' },
				{ path: 'dead_keys.empty', reason: 'dead_key_without_windows_rule' }
			]
		}
	);
});

test('a private dead character is never one of the three units kbd.h reserves', () => {
	// U+E000 to U+EFFF are taken, and U+F000 to U+F002 are WCH_NONE, WCH_DEAD, WCH_LGTR.
	const rules = [{ input: 'a', text: 'b' }];
	const taken = Array.from({ length: 0x1000 }, (_, i) => ({
		id: `taken_${i}`,
		terminator: String.fromCharCode(0xe000 + i),
		rules
	}));
	const { model } = convert({ dead_keys: [...taken, { id: 'chained', terminator: '', rules }] });
	assert.equal(model.dead_keys.at(-1).dead, 0xf003);
});
