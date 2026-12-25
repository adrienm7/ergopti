// packages/layout/layouts/tests/web/unit/mutation_model.test.js

/**
 * ==============================================================================
 * MODULE: Web Keylayout Model Tests
 * DESCRIPTION:
 * Compiles small canonical .keylayout forms and checks what the model answers
 * against Apple's rules (TN2056) and the Lua twin
 * (_shared/layouts/engine/composer/keylayout_emulation.lua): which keyMap a
 * modifier set selects, what a key types through its base keyMaps, how a dead
 * key ends, which actions complete a pending dead key, and every refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { emulation } from '../../../src/web/index.js';

const { comboKey, compile, keyMapIndex, macCodes, printable, resolve, step } = emulation;

// Three keys are enough: A and E type, D is the dead key.
const A = 0;
const D = 2;
const E = 14;
// A key code the layout may define but no physical key of the table reaches.
const KEYPAD = 83;
const KEYCODES = {
	conventions: ['iso', 'ansi'],
	keys: [
		{ code: 'KeyA', mac: A },
		{ code: 'KeyD', mac: D },
		{ code: 'KeyE', mac: E }
	]
};

const only = (index, required = [], optional = []) => ({
	index,
	modifiers: [{ required, optional }]
});

/** The <key> elements of a keyMap: "@id" is an action, anything else an output. */
const mapKeys = (cells) =>
	Object.entries(cells).map(([code, value]) =>
		value.startsWith('@')
			? { code: Number(code), action: value.slice(1) }
			: { code: Number(code), output: value }
	);

/** A canonical layout of one keyMapSet, `maps` being its keyMaps in order. */
function canonical({ maps = [{}], actions = {}, terminators = {}, ...fields }) {
	return {
		schema: 1,
		name: 'Test',
		map_set: 'main',
		default_index: 0,
		selects: [only(0)],
		key_map_sets: [
			{ id: 'main', key_maps: maps.map((cells, index) => ({ index, keys: mapKeys(cells) })) }
		],
		actions: Object.entries(actions).map(([id, whens]) => ({ id, whens })),
		terminators: Object.entries(terminators).map(([state, output]) => ({ state, output })),
		...fields
	};
}
const model = (layout, options) => compile(canonical(layout), KEYCODES, 'iso', options);

// ==================================
// ======= 1/ Text and Levels =======
// ==================================

test('each modifier combination has its own level key', () => {
	assert.deepEqual(
		[false, true].flatMap((shift) =>
			[false, true].flatMap((caps) => [false, true].map((option) => comboKey(shift, caps, option)))
		),
		['', 'o', 'c', 'co', 's', 'so', 'sc', 'sco']
	);
});

test('a text with a C0 or C1 control character is not printable', () => {
	for (const text of ['é', ' !', ' ', '~', '\u00a0', '😀'])
		assert.equal(printable(text), true, text);
	for (const text of ['', '\u0000', '\u0010', '\u001f', '\u007f', '\u0080', '\u009f', 'a\u0010b'])
		assert.equal(printable(text), false, JSON.stringify(text));
	for (const value of [undefined, null, 5, ['a']]) assert.equal(printable(value), false);
});

test('the first keyMap accepting exactly the held modifiers is selected', () => {
	const compiled = model({
		default_index: 9,
		selects: [
			only(1, ['shift'], ['caps']),
			{
				index: 2,
				modifiers: [
					{ required: ['option', 'command'], optional: [] },
					{ required: ['control'], optional: [] }
				]
			},
			only(3, ['caps']),
			only(4, ['shift', 'caps'])
		]
	});
	const index = (...held) =>
		keyMapIndex(compiled, Object.fromEntries(held.map((name) => [name, true])));
	assert.equal(index('shift'), 1);
	assert.equal(index('shift', 'caps'), 1, 'an optional modifier may be held; the first match wins');
	assert.equal(index('option', 'command'), 2);
	assert.equal(index('option'), 9, 'a required modifier is missing');
	assert.equal(index('control'), 2, 'any combination of a select picks it');
	assert.equal(index('caps'), 3);
	assert.equal(index('caps', 'option'), 9, 'a modifier the select does not name refuses it');
	assert.equal(index(), 9, 'no select takes the bare keys, so the default does');
	assert.equal(keyMapIndex(compiled, { shift: true, option: false }), 1, 'false is not held');
});

test('the composed layout reads Ctrl and Alt chords from their own keyMaps', () => {
	const layout = {
		maps: [{}, {}, {}, {}],
		selects: [only(0), only(1, ['command']), only(2, ['control']), only(3, ['option', 'command'])]
	};
	const chords = (compiled) => {
		const { command, win, ctrl, alt } = compiled.levels;
		return { command, win, ctrl, alt };
	};
	const registry = { command: 1, win: 1, ctrl: 1, alt: 1 };
	for (const options of [undefined, null, {}, { composer: false }, { composer: 'yes' }])
		assert.deepEqual(chords(model(layout, options)), registry);
	assert.deepEqual(chords(model(layout, { composer: true })), {
		command: 1,
		win: 1,
		ctrl: 2,
		alt: 3
	});
	// Without a keyMap of their own, both keep the Command level.
	const plain = { ...layout, selects: layout.selects.slice(0, 2) };
	assert.deepEqual(chords(model(plain, { composer: true })), registry);
});

test('every Shift, CapsLock and AltGr combination has its keyMap', () => {
	const selects = [
		only(0),
		only(1, ['option']),
		only(2, ['caps']),
		only(3, ['caps', 'option']),
		only(4, ['shift']),
		only(5, ['shift', 'option']),
		only(6, ['shift', 'caps']),
		only(7, ['shift', 'caps', 'option']),
		only(8, ['command'])
	];
	const { levels } = model({ maps: selects.map(() => ({})), selects });
	assert.deepEqual(levels, {
		'': 0,
		o: 1,
		c: 2,
		co: 3,
		s: 4,
		so: 5,
		sc: 6,
		sco: 7,
		command: 8,
		win: 8,
		ctrl: 8,
		alt: 8
	});
});

// ================================
// ======= 2/ Key Resolution ======
// ================================

test('a key resolves to its text, its dead key or nothing', () => {
	const NOTHING = { kind: 'none', text: '', state: '', action: '' };
	const compiled = model({
		maps: [
			{
				0: 'a',
				1: '\u0010',
				2: '@dead',
				3: '@letter',
				4: '@control',
				5: '@silent',
				6: '@bare',
				7: '@hushed'
			}
		],
		actions: {
			dead: [{ state: 'none', next: 'acute' }],
			bare: [{ state: 'none', next: 'grave' }],
			hushed: [{ state: 'none', next: 'hush' }],
			letter: [{ state: 'none', output: 'e' }],
			control: [{ state: 'none', output: '\u0010' }],
			silent: [{ state: 'acute', output: 'x' }]
		},
		terminators: { acute: '´', hush: '' }
	});
	const at = (code) => ({ ...resolve(compiled, 0, code) });
	assert.deepEqual(at(0), { kind: 'text', text: 'a', state: '', action: '' });
	assert.deepEqual(at(1), NOTHING, 'a control output types nothing');
	assert.deepEqual(at(9), NOTHING, 'an unmapped key types nothing');
	assert.deepEqual(at(2), { kind: 'dead', text: '´', state: 'acute', action: 'dead' });
	assert.deepEqual(
		at(6),
		{ kind: 'dead', text: 'bare', state: 'grave', action: 'bare' },
		'without a terminator, a dead key is named by its action'
	);
	assert.deepEqual(at(7), { kind: 'dead', text: 'hushed', state: 'hush', action: 'hushed' });
	assert.deepEqual(at(3), { kind: 'text', text: 'e', state: '', action: 'letter' });
	assert.deepEqual(at(4), { kind: 'none', text: '', state: '', action: 'control' });
	assert.deepEqual(at(5), { kind: 'none', text: '', state: '', action: 'silent' });
});

/** `count` keyMaps, each inheriting the next one, the last one inheriting `last`. */
function chain(count, last) {
	return {
		map_set: 'set1',
		key_map_sets: Array.from({ length: count }, (_, position) => ({
			id: `set${position + 1}`,
			key_maps: [
				{
					index: position,
					keys: position === count - 1 ? mapKeys({ [A]: 'a' }) : [],
					base: position === count - 1 ? last : { set: `set${position + 2}`, index: position + 1 }
				}
			]
		}))
	};
}

test('a key missing from a keyMap comes from its base keyMaps, eight deep', () => {
	const deepest = compile(
		canonical({ ...chain(8), selects: [] }),
		{ ...KEYCODES, keys: [] },
		'iso'
	);
	assert.equal(resolve(deepest, 0, A).text, 'a', 'the eighth keyMap is still read');
	assert.equal(resolve(deepest, 0, E).kind, 'none', 'a chain that ends types nothing');
	assert.throws(() => model(chain(9)), {
		message: 'The .keylayout keyMap base chain is too deep.'
	});
	assert.throws(() => model(chain(1, { set: 'set1', index: 0 })), {
		message: 'The .keylayout keyMap base chain is too deep.'
	});
});

test('a broken layout is refused when it compiles', () => {
	assert.throws(() => model({ map_set: 'other' }), {
		message: "The .keylayout keyMapSet 'other' is not defined."
	});
	assert.throws(() => model(chain(1, { set: 'gone', index: 0 })), {
		message: "The .keylayout keyMapSet 'gone' is not defined."
	});
	assert.throws(() => model({ maps: [{ [E]: '@gone' }] }), {
		message: "A .keylayout key uses the undefined action 'gone'."
	});
	for (const layout of [null, undefined, { ...canonical({}), schema: 2 }])
		assert.throws(() => compile(layout, KEYCODES, 'iso'), {
			message: 'The emulation needs a canonical .keylayout (schema 1).'
		});
});

test('a keyMap index the layout does not define types nothing', () => {
	const compiled = model({ maps: [{ [A]: 'a' }], selects: [only(0), only(7, ['shift'])] });
	assert.equal(resolve(compiled, compiled.levels.s, A).kind, 'none');
});

test('the compiled model keeps the name and the convention key codes', () => {
	const compiled = model({ maps: [{ [A]: 'a' }] });
	assert.equal(compiled.name, 'Test');
	assert.deepEqual(
		[...compiled.macCodes],
		[
			['KeyA', A],
			['KeyD', D],
			['KeyE', E]
		]
	);
});

// ==================================
// ======= 3/ Dead-Key Machine ======
// ==================================

test('a key inside a dead key composes, chains or follows its terminator', () => {
	const compiled = model({
		maps: [
			{
				0: '@letter',
				1: 'b',
				2: '@dead',
				3: '@chain',
				4: '@control',
				5: '@both',
				6: '@other',
				[KEYPAD]: '@gone'
			}
		],
		actions: {
			letter: [
				{ state: 'none', output: 'e' },
				{ state: 'acute', output: 'é' }
			],
			dead: [{ state: 'none', next: 'acute' }],
			other: [{ state: 'none', next: 'mute' }],
			chain: [{ state: 'acute', next: 'double' }],
			control: [{ state: 'acute', output: '\u0010' }],
			both: [{ state: 'acute', output: '´', next: 'double' }]
		},
		terminators: { acute: '´', double: '˝', mute: '\u0010' }
	});
	const press = (state, code) => step(compiled, state, 0, code);
	assert.deepEqual(press('none', 0), ['e', 'none']);
	assert.deepEqual(press('none', 2), ['', 'acute']);
	assert.deepEqual(press('acute', 0), ['é', 'none']);
	assert.deepEqual(press('acute', 3), ['', 'double'], 'a chained dead key types nothing yet');
	assert.deepEqual(press('acute', 5), ['´', 'double'], 'it may type and chain');
	assert.deepEqual(press('acute', 4), ['', 'none'], 'a control output types nothing');
	assert.deepEqual(press('acute', 1), ['´b', 'none'], 'a plain output follows the terminator');
	assert.deepEqual(press('acute', 2), ['´', 'acute'], 'the same dead key starts again');
	assert.deepEqual(press('acute', 9), ['´', 'none'], 'an unmapped key leaves the terminator');
	assert.deepEqual(press('mute', 0), ['e', 'none'], 'an unprintable terminator is not typed');
	assert.deepEqual(press('unknown', 1), ['b', 'none'], 'a state without terminator adds nothing');
	for (const state of ['none', 'acute'])
		assert.throws(() => press(state, KEYPAD), {
			message: "A .keylayout key uses the undefined action 'gone'."
		});
});

test('a dead key with an output of its own types nothing at rest', () => {
	const compiled = model({
		maps: [{ [D]: '@dead' }],
		actions: { dead: [{ state: 'none', output: 'd', next: 'acute' }] },
		terminators: { acute: '´', none: 'never typed at rest' }
	});
	assert.deepEqual(step(compiled, 'none', 0, D), ['', 'acute']);
	assert.deepEqual(step(compiled, 'none', 0, E), ['', 'none']);
});

const TWO = { conventions: ['iso'], keys: KEYCODES.keys.slice(0, 2) };

/** The native compositions of a layout whose KeyA and KeyD use the first two actions. */
function compositions(actions) {
	const [first, second] = Object.keys(actions);
	const maps = [{ [A]: `@${first}`, [D]: `@${second}` }];
	const compiled = compile(canonical({ maps, actions }), TWO, 'iso');
	return Object.fromEntries(
		[...compiled.compositions].map(([state, texts]) => [state, Object.fromEntries(texts)])
	);
}

test('a character the OS types completes a dead key by the action typing it', () => {
	assert.deepEqual(
		compositions({
			letter: [
				{ state: 'none', output: 'e' },
				{ state: 'acute', output: 'é' },
				{ state: 'grave', next: 'double' }
			],
			dead: [
				{ state: 'none', next: 'acute' },
				{ state: 'acute', output: 'never by its own character' }
			],
			silent: [{ state: 'acute', output: 'no resting character' }],
			waiting: [
				{ state: 'none', output: 'w', next: 'acute' },
				{ state: 'acute', output: 'a dead key is no character' }
			],
			control: [
				{ state: 'none', output: '\u0010' },
				{ state: 'acute', output: 'not a character' }
			],
			unreached: [
				{ state: 'none', output: 'u' },
				{ state: 'acute', output: 'ú' }
			],
			shadowed: [
				{ state: 'none', output: 'e' },
				{ state: 'acute', output: 'the keypad rule' }
			]
		}),
		{
			acute: { e: { output: 'é', next: '' }, u: { output: 'ú', next: '' } },
			grave: { e: { output: '', next: 'double' } }
		}
	);
});

test('two actions typing one character must complete a dead key alike', () => {
	const rule = (when) => [
		{ state: 'none', output: 'e' },
		{ state: 'acute', ...when }
	];
	assert.deepEqual(compositions({ one: rule({ output: 'é' }), two: rule({ output: 'é' }) }), {
		acute: { e: { output: 'é', next: '' } }
	});
	for (const other of [{ output: 'è' }, { output: 'é', next: 'double' }])
		assert.throws(() => compositions({ one: rule({ output: 'é' }), two: rule(other) }), {
			message: "The layout has an ambiguous native composition of 'e' in state acute (action two)."
		});
});

// ===============================
// ======= 4/ Keycode Table ======
// ===============================

test('a key code follows the convention, and a malformed table is refused', () => {
	const table = {
		conventions: ['iso', 'ansi'],
		keys: [
			{ code: 'Backquote', mac: { iso: 10, ansi: 50 } },
			{ code: 'KeyA', mac: 0 }
		]
	};
	assert.deepEqual(
		[...macCodes(table, 'iso')],
		[
			['Backquote', 10],
			['KeyA', 0]
		]
	);
	assert.deepEqual(
		[...macCodes(table, 'ansi')],
		[
			['Backquote', 50],
			['KeyA', 0]
		]
	);
	assert.throws(() => macCodes(table, 'jis'), { message: "Unknown keycode convention 'jis'." });
	for (const broken of [
		null,
		undefined,
		{},
		{ ...table, keys: null },
		{ ...table, conventions: 'iso' }
	])
		assert.throws(() => macCodes(broken, 'iso'), {
			message: 'The emulation needs the shared macOS keycode table.'
		});
	for (const key of [
		null,
		undefined,
		{ mac: 0 },
		{ code: 5, mac: 0 },
		{ code: 'KeyA' },
		{ code: 'KeyA', mac: null },
		{ code: 'KeyA', mac: '0' },
		{ code: 'KeyA', mac: { ansi: 0 } }
	])
		assert.throws(() => macCodes({ ...table, keys: [key] }, 'iso'), {
			message: 'The macOS keycode table holds a malformed key.'
		});
});
