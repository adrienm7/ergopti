// packages/layout/generator/tests/common/unit/klc-model-dead-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Dead Key Tests
 * DESCRIPTION:
 * Checks the dead keys of the model windows-keyboard-layout.cjs builds:
 * 1. a dead character is the state's terminator, one UTF-16 unit, one state's;
 * 2. a dead key lists what it makes of each character a key types, a chained
 *    dead key included, once each and never two different results;
 * 3. a sequence of more than one unit is listed in `omitted`, once each;
 * 4. dead keys come in the order of their states, with their Windows names.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { buildModel } = require('../../../src/common/windows-keyboard-layout.cjs');
const { layoutFixture } = require('./lib/klc-model-fixtures.cjs');

// The acute and circumflex dead keys most tests use, and their two keys.
const ACUTE = 's1_acute';
const CIRCUMFLEX = 's2_circumflex';
const DEAD_ACTIONS = {
	dead_acute: { none: { next: ACUTE } },
	dead_circumflex: { none: { next: CIRCUMFLEX } }
};
const TERMINATORS = { [ACUTE]: '\u00b4', [CIRCUMFLEX]: '^' };
const ACUTE_KEY = { Quote: { base: { action: 'dead_acute' } } };
const DEAD_KEYS = { ...ACUTE_KEY, BracketLeft: { base: { action: 'dead_circumflex' } } };

/** The model of `rows` with the shared dead keys' actions and terminators. */
function modelOf(rows, actions = {}, terminators = {}) {
	const { canonical, keycodes } = layoutFixture(rows, {
		actions: { ...DEAD_ACTIONS, ...actions },
		terminators: { ...TERMINATORS, ...terminators }
	});
	return buildModel(canonical, keycodes, 'iso');
}

/** The entries of the acute dead key. */
function acuteEntries(rows, actions) {
	return modelOf(rows, actions).deadKeys.find((dead) => dead.state === ACUTE).entries;
}

test('a dead key has its state, its terminator, its name and its entries', () => {
	const model = modelOf(
		{ ...ACUTE_KEY, KeyA: { base: { action: 'a' }, shift: { action: 'A' } }, KeyS: { base: 's' } },
		{
			a: { none: { output: 'a' }, [ACUTE]: { output: 'á' } },
			A: { none: { output: 'A' }, [ACUTE]: { output: 'Á' } }
		}
	);
	assert.deepEqual(model.deadKeys, [
		{
			state: ACUTE,
			deadChar: 0xb4,
			name: 'ACUTE',
			entries: [
				{ base: 0x61, result: 0xe1, chained: false },
				{ base: 0x41, result: 0xc1, chained: false }
			]
		}
	]);
	assert.deepEqual(model.omitted, []);
	assert.deepEqual(model.keys.find((key) => key.code === 'Quote').cells.base, {
		kind: 'dead',
		state: ACUTE,
		action: 'dead_acute',
		deadChar: 0xb4
	});
});

test('a dead character is one UTF-16 unit', () => {
	const build = (terminators) => {
		const { canonical, keycodes } = layoutFixture(ACUTE_KEY, {
			actions: DEAD_ACTIONS,
			terminators
		});
		return buildModel(canonical, keycodes, 'iso').deadKeys[0].deadChar;
	};
	const refused = [
		[{}, 'undefined'],
		[{ [ACUTE]: '' }, '""'],
		[{ [ACUTE]: 'ab' }, '"ab"'],
		[{ [ACUTE]: '\u{1f600}' }, '"\u{1f600}"'],
		[{ [ACUTE]: ['x'] }, '["x"]']
	];
	for (const [terminators, shown] of refused)
		assert.throws(() => build(terminators), {
			message: `dead-key state 's1_acute' needs a one-unit terminator, has ${shown}`
		});
	assert.equal(build({ [ACUTE]: 'x' }), 0x78);
});

test('two states may not share a dead character; two keys may share a state', () => {
	assert.throws(() => modelOf(DEAD_KEYS, {}, { [CIRCUMFLEX]: '\u00b4' }), {
		message: "dead-key states 's1_acute' and 's2_circumflex' share the dead character \u00b4"
	});
	const dead = { action: 'dead_acute' };
	const model = modelOf({ Quote: { base: dead, shift: dead }, KeyQ: { altgr: dead } });
	assert.deepEqual(
		model.deadKeys.map((item) => [item.state, item.deadChar]),
		[[ACUTE, 0xb4]]
	);
	assert.equal(model.keys[1].cells.altgr.deadChar, 0xb4);
});

test('a dead key pressed after a dead key is found by its dead character', () => {
	const again = { dead_acute: { none: { next: ACUTE }, [ACUTE]: { output: "'" } } };
	assert.deepEqual(acuteEntries(ACUTE_KEY, again), [{ base: 0xb4, result: 0x27, chained: false }]);
});

test('a dead key that leads to another one is a chained entry', () => {
	const chained = [{ base: 0x61, result: 0x5e, chained: true }];
	const rows = { ...DEAD_KEYS, KeyA: { base: { action: 'a' } } };
	// The next state wins over an output, even one no entry could hold.
	for (const when of [{ next: CIRCUMFLEX }, { next: CIRCUMFLEX, output: 'xy' }]) {
		const model = modelOf(rows, { a: { none: { output: 'a' }, [ACUTE]: when } });
		assert.deepEqual(model.deadKeys[0].entries, chained);
		assert.deepEqual(model.omitted, []);
	}
});

test('a chained state needs a dead key of its own', () => {
	const rows = { ...ACUTE_KEY, KeyA: { altgr: { action: 'a' } } };
	const actions = { a: { none: { output: 'a' }, [ACUTE]: { next: CIRCUMFLEX } } };
	assert.throws(() => modelOf(rows, actions), {
		message: "KeyA altgr: state 's2_circumflex' has no dead key"
	});
	assert.equal(modelOf({ ...rows, ...DEAD_KEYS }, actions).deadKeys.length, 2);
});

test('a state result that types nothing gives no entry', () => {
	const rows = { ...ACUTE_KEY, KeyA: { base: { action: 'a' } }, KeyS: { base: { action: 's' } } };
	const actions = {
		a: { none: { output: 'a' }, [ACUTE]: { output: '\u0007' } },
		s: { none: { output: 's' }, [ACUTE]: {} }
	};
	const model = modelOf(rows, actions);
	assert.deepEqual(model.deadKeys[0].entries, []);
	assert.deepEqual(model.omitted, []);
});

// Two keys type `a`: what the acute dead key gives through each of them.
const TWICE = { ...DEAD_KEYS, KeyA: { base: { action: 'a1' } }, KeyQ: { shift: { action: 'a2' } } };
const twiceActions = (first, second) => ({
	a1: { none: { output: 'a' }, [ACUTE]: first },
	a2: { none: { output: 'a' }, [ACUTE]: second }
});

test('two actions with one result give one entry', () => {
	assert.deepEqual(acuteEntries(TWICE, twiceActions({ output: 'á' }, { output: 'á' })), [
		{ base: 0x61, result: 0xe1, chained: false }
	]);
	assert.deepEqual(acuteEntries(TWICE, twiceActions({ next: CIRCUMFLEX }, { next: CIRCUMFLEX })), [
		{ base: 0x61, result: 0x5e, chained: true }
	]);
});

test('two actions with different results are refused', () => {
	const refusal = {
		message: 'KeyQ shift: two actions give s1_acute different results for U+0061'
	};
	const conflicts = [
		[{ output: 'á' }, { output: 'à' }],
		// The same unit, once as a character and once as the next dead character.
		[{ output: '^' }, { next: CIRCUMFLEX }],
		[{ next: CIRCUMFLEX }, { output: '^' }]
	];
	for (const [first, second] of conflicts)
		assert.throws(() => modelOf(TWICE, twiceActions(first, second)), refusal);
});

test('a sequence of more than one unit is omitted with its output text', () => {
	const rows = {
		...DEAD_KEYS,
		KeyA: { base: { action: 'a' } },
		KeyQ: { base: { action: 'qu' } },
		KeyW: { base: { action: 'emoji' } }
	};
	const model = modelOf(rows, {
		a: { none: { output: 'a' }, [ACUTE]: { output: 'a\u0301' }, [CIRCUMFLEX]: { output: 'â' } },
		qu: { none: { output: 'qu' }, [ACUTE]: { output: 'q' }, [CIRCUMFLEX]: { next: ACUTE } },
		emoji: { none: { output: '\u{1f600}' }, [ACUTE]: { output: '\u{1f601}' } }
	});
	assert.deepEqual(model.omitted, [
		{ state: ACUTE, typed: 'a', output: 'a\u0301' },
		{ state: ACUTE, typed: 'qu', output: 'q' },
		{ state: CIRCUMFLEX, typed: 'qu', output: '(s1_acute)', next: ACUTE },
		{ state: ACUTE, typed: '\u{1f600}', output: '\u{1f601}' }
	]);
	assert.deepEqual(
		model.deadKeys.map((dead) => dead.entries),
		[[], [{ base: 0x61, result: 0xe2, chained: false }]]
	);
});

test('an omitted sequence is listed once per state and typed text', () => {
	const both = (text) => ({
		none: { output: text },
		[ACUTE]: { output: `${text}1` },
		[CIRCUMFLEX]: { output: `${text}2` }
	});
	const rows = {
		...DEAD_KEYS,
		KeyA: { base: { action: 'a' }, altgr: { action: 'a' } },
		KeyE: { base: { action: 'e' } },
		KeyQ: { shift: { action: 'a' } }
	};
	assert.deepEqual(modelOf(rows, { a: both('a'), e: both('e') }).omitted, [
		{ state: ACUTE, typed: 'a', output: 'a1' },
		{ state: CIRCUMFLEX, typed: 'a', output: 'a2' },
		{ state: ACUTE, typed: 'e', output: 'e1' },
		{ state: CIRCUMFLEX, typed: 'e', output: 'e2' }
	]);
});

test('dead keys come in state order, whatever the key order', () => {
	const dead = (state) => ({ none: { next: state } });
	const model = modelOf(
		{
			KeyQ: { base: { action: 'c' } },
			KeyW: { base: { action: 'a' } },
			KeyE: { base: { action: 'b' } }
		},
		{ a: dead('s1_a'), b: dead('s2_b'), c: dead('s3_c') },
		{ s1_a: '1', s2_b: '2', s3_c: '3' }
	);
	assert.deepEqual(
		model.deadKeys.map((item) => item.state),
		['s1_a', 's2_b', 's3_c']
	);
});

// The Windows name of a state: its s<number>_ prefix dropped, ASCII words in capitals.
const NAMES = [
	['s1_circumflex', 'CIRCUMFLEX'],
	['s12_grave', 'GRAVE'],
	['acute', 'ACUTE'],
	['s1', 'S1'],
	['s_acute', 'S ACUTE'],
	['sa_acute', 'SA ACUTE'],
	['abs1_grave', 'ABS1 GRAVE'],
	['s1_double--acute', 'DOUBLE ACUTE'],
	['s1__dot_9_', 'DOT 9'],
	['s1_é_e', 'E']
];

/** The name of the only dead key, whose state is `state`. */
function nameOf(state) {
	const { canonical, keycodes } = layoutFixture(
		{ Quote: { base: { action: 'dead' } } },
		{ actions: { dead: { none: { next: state } } }, terminators: { [state]: '^' } }
	);
	return buildModel(canonical, keycodes, 'iso').deadKeys[0].name;
}

for (const [state, name] of NAMES)
	test(`the dead-key state ${state} is named ${name}`, () => {
		assert.equal(nameOf(state), name);
	});

test('a state with no ASCII letter or digit in its name is refused', () => {
	for (const state of ['s1_', 's1_é', '--'])
		assert.throws(() => nameOf(state), {
			message: `dead-key state '${state}' has no usable name`
		});
});
