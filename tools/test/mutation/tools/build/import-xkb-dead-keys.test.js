// tools/test/mutation/tools/build/import-xkb-dead-keys.test.js

/**
 * ==============================================================================
 * MODULE: XKB Dead Key Encoding Tests
 * DESCRIPTION:
 * The dead keys' rules encode() makes of Compose trees of the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { encode, DE, ALTGR, context, LAYOUT, section } from './lib/xkb-encoding.cjs';

// ============================
// ======= 1/ Dead keys =======
// ============================

/** The dead-key rules of a four-level layout. */
const rulesOf = (keys, compose) =>
	encode(LAYOUT, context({ [DE]: section(`${keys}\n${ALTGR}`) }, compose)).dead_rules;

test('a rule reads what the layout types, by its keysym', () => {
	const keys = `
		key <AD01> { [ dead_ogonek, x ] };
		key <AD02> { [ a, U0259, plus, eacute ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_ogonek a', 'ą'],
			['dead_ogonek x', ''],
			['dead_ogonek schwa', '1'],
			['dead_ogonek U00E9', '2'],
			['dead_ogonek KP_Add', '3'],
			['dead_ogonek b', 'not typed'],
			['dead_ogonek nosuch', 'unknown'],
			['dead_ogonek Return', 'types nothing'],
			['dead_ogonek dead_acute', 'no such dead key'],
			['dead_ogonek dead_ogonek', '˛'],
			['dead_horn a', 'no such dead key'],
			['a', 'no dead key']
		]),
		{ ogonek: { a: 'ą', ə: '1', 'dead:ogonek': '˛' } }
	);
	assert.deepEqual(rulesOf(keys, [['dead_ogonek', 'x']]), {}, 'a dead key alone has no rule');
	assert.deepEqual(rulesOf(keys, []), {});
});

test('a character another key of the same code replaced has no rule', () => {
	const keys = `
		key <AD01> { [ dead_ogonek ] };
		key <AC12> { [ a, e ] };
		key <BKSL> { [ b ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_ogonek a', '1'],
			['dead_ogonek b', '2']
		]),
		{ ogonek: { b: '2' } }
	);
});

test('of two keysyms of one character, the one on the lower level decides', () => {
	const both = [
		['dead_ogonek plus', 'plus'],
		['dead_ogonek KP_Add', 'keypad']
	];
	const swapped = both.toReversed();
	const rule = (keys, compose) =>
		rulesOf(`key <AD01> { [ dead_ogonek ] };\n${keys}`, compose).ogonek['+'];
	const low = 'key <AD02> { [ plus, a, KP_Add ] };';
	const high = 'key <AD02> { [ KP_Add, a, plus ] };';
	assert.deepEqual([rule(low, both), rule(low, swapped)], ['plus', 'plus']);
	assert.deepEqual([rule(high, both), rule(high, swapped)], ['keypad', 'keypad']);
	const level = 'key <AD02> { [ plus ] };\nkey <AD03> { [ KP_Add ] };';
	assert.deepEqual([rule(level, both), rule(level, swapped)], ['plus', 'keypad'], 'the first');
	// The lowest level counts, whichever key comes first.
	for (const keys of [
		'key <AD02> { [ a, b, plus ] };\nkey <AD03> { [ plus, KP_Add ] };',
		'key <AD03> { [ plus, KP_Add ] };\nkey <AD07> { [ a, b, plus ] };'
	])
		assert.deepEqual([rule(keys, both), rule(keys, swapped)], ['plus', 'plus']);
});

test('a longer sequence enters a state of its own, when it leads somewhere', () => {
	const rules = rulesOf('key <AD01> { [ dead_ogonek, dead_acute, a, e ] };', [
		['dead_ogonek a e', '1'],
		['dead_ogonek dead_acute a', '2'],
		['dead_ogonek dead_acute e a', '3'],
		['dead_ogonek e b', 'not typed']
	]);
	assert.deepEqual(rules, {
		'ogonek>a': { e: '1' },
		'ogonek>acute>e': { a: '3' },
		'ogonek>acute': { a: '2', e: { dead: 'ogonek>acute>e' } },
		ogonek: { a: { dead: 'ogonek>a' }, 'dead:acute': { dead: 'ogonek>acute' } }
	});
	assert.deepEqual(Object.keys(rules), ['ogonek>a', 'ogonek>acute>e', 'ogonek>acute', 'ogonek']);
	assert.deepEqual(
		rulesOf('key <AD01> { [ dead_ogonek, e ] };', [['dead_ogonek e b', 'not typed']]),
		{}
	);
});

test('dead keys are listed by name', () => {
	const compose = [
		['dead_ogonek a', '1'],
		['dead_horn a', '2']
	];
	assert.deepEqual(Object.keys(rulesOf('key <AD01> { [ dead_ogonek, dead_horn, a ] };', compose)), [
		'horn',
		'ogonek'
	]);
});

test('what Unicode composes for a standard accent is left out', () => {
	const keys = `
		key <AD01> { [ dead_acute, dead_grave, space, a ] };
		key <AD02> { [ e, x, U00B4 ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_acute a', 'á'],
			['dead_acute e', 'ę'],
			['dead_acute x', 'x\u0301'],
			['dead_acute space', '´'],
			['dead_acute U00B4', '´'],
			['dead_acute dead_acute', '´'],
			['dead_acute dead_grave a', 'á'],
			['dead_acute dead_grave e', 'è'],
			['dead_grave space', "'"],
			['dead_grave a', 'à']
		]),
		{
			'acute>grave': { a: 'á', e: 'è' },
			acute: {
				e: 'ę',
				x: 'x\u0301',
				'´': '´',
				'dead:acute': '´',
				'dead:grave': { dead: 'acute>grave' }
			},
			grave: { ' ': "'" }
		}
	);
	assert.deepEqual(
		rulesOf(keys, [
			['dead_acute a', 'á'],
			['dead_acute space', '´']
		]),
		{},
		'an accent left with no rule is not stated'
	);
	// Of an accent the readers do not know, every rule is kept.
	assert.deepEqual(rulesOf('key <AD01> { [ dead_horn, o ] };', [['dead_horn o', 'ơ']]), {
		horn: { o: 'ơ' }
	});
});
